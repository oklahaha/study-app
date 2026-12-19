import SwiftUI

/// One PMLE / AWS question: the stem, shuffled options, Check, and after checking the verdict,
/// the explanation, its references and any review note. Answers are kept in original labels.
struct ExamCardView: View {
    let question: ExamQuestion
    let store: QuizStore<ExamQuestion>
    let bank: ExamBank

    private var shuffle: Shuffle {
        Presenter.shuffle(labels: question.optionLabels, key: Presenter.examKey(id: question.id, seed: store.optSeed))
    }
    private var isMulti: Bool { question.answers.count > 1 }
    private var revealed: Bool { store.isRevealed }
    private var picked: [String] { revealed ? store.answer(for: question.key) ?? [] : store.pending }

    var body: some View {
        let shuffle = shuffle
        VStack(alignment: .leading, spacing: 16) {
            badges
            stem
            if isMulti && !revealed {
                Text("Choose \(question.answers.count)").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                ForEach(Array(shuffle.order.enumerated()), id: \.offset) { position, original in
                    option(question.options[original], display: letter(position))
                }
            }
            if revealed {
                verdict(shuffle)
                explanation(shuffle)
                actions
            } else {
                checkRow
            }
        }
    }

    // MARK: - Parts

    private var badges: some View {
        HStack(spacing: 8) {
            if let domain = bank.domains.first(where: { $0.id == question.domain }) {
                Text("§\(domain.id) \(domain.name)")
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.fill.tertiary, in: .capsule)
            }
            if question.needsReview {
                Label { Text("Needs review") } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.orange.opacity(0.15), in: .capsule)
            }
            Spacer()
            Text("ID \(question.id)").foregroundStyle(.tertiary)
        }
        .font(.footnote)
    }

    private var stem: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(Format.splitCodeBlocks(question.question).enumerated()), id: \.offset) { _, segment in
                switch segment {
                case .text(let text):
                    Text(text).font(.body)
                case .code(let code):
                    ScrollView(.horizontal) {
                        Text(code).font(.callout.monospaced()).padding(12)
                    }
                    .background(.fill.quaternary, in: .rect(cornerRadius: 8))
                    .accessibilityLabel("Code listing")
                    .accessibilityValue(code)
                }
            }
        }
        .textSelection(.enabled)
    }

    private func option(_ opt: ExamOption, display: String) -> some View {
        let isPicked = picked.contains(opt.label)
        let isAnswer = question.answers.contains(opt.label)
        let tone: Color? = revealed ? (isAnswer ? .green : isPicked ? .red : nil) : nil
        return Button {
            store.select(opt.label)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: symbol(isPicked: isPicked, isAnswer: isAnswer))
                    .foregroundStyle(tone ?? (isPicked ? .accentColor : .secondary))
                Text(display).font(.body.weight(.semibold).monospaced())
                optionText(opt.text)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((tone ?? (isPicked ? .accentColor : .clear)).opacity(0.12), in: .rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(tone ?? (isPicked ? .accentColor : Color(.separator)), lineWidth: isPicked || tone != nil ? 2 : 1)
            }
            .opacity(revealed && tone == nil ? 0.6 : 1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityValue(revealed ? (isAnswer ? "correct answer" : isPicked ? "your answer" : "") : "")
    }

    private func symbol(isPicked: Bool, isAnswer: Bool) -> String {
        if revealed && isAnswer { return "checkmark.circle.fill" }
        if revealed && isPicked { return "xmark.circle.fill" }
        if isMulti { return isPicked ? "checkmark.square.fill" : "square" }
        return isPicked ? "largecircle.fill.circle" : "circle"
    }

    /// A numbered procedure shows one step per line; anything else as written.
    @ViewBuilder
    private func optionText(_ text: String) -> some View {
        if let numbered = Format.parseNumberedSteps(text) {
            VStack(alignment: .leading, spacing: 4) {
                if !numbered.lead.isEmpty { Text(numbered.lead) }
                ForEach(Array(numbered.steps.enumerated()), id: \.offset) { i, step in
                    Text("\(i + 1). \(step)")
                }
            }
        } else {
            Text(text)
        }
    }

    private var checkRow: some View {
        HStack(spacing: 12) {
            Button("Check") { store.check() }
                .buttonStyle(.borderedProminent)
                .disabled(!store.canCheck)
            if !store.canCheck {
                Text(isMulti
                     ? (picked.count < question.answers.count ? "Pick \(question.answers.count - picked.count) more to check"
                                                                : "Pick only \(question.answers.count) to check")
                     : "Pick an answer to check it")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func verdict(_ shuffle: Shuffle) -> some View {
        let right = QuizRun.isCorrect(picked, question.answers)
        let shown = question.answers.compactMap { shuffle.origToDisplay[$0] }.sorted().joined(separator: ", ")
        return Label {
            Text(right ? "Correct" : "Incorrect. The answer is \(shown)")
        } icon: {
            Image(systemName: right ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(right ? .green : .red)
        }
        .font(.headline)
    }

    private func explanation(_ shuffle: Shuffle) -> some View {
        let parts = Format.splitExplanation(Presenter.remapExplanation(question.explanation, shuffle.origToDisplay))
        let references = Format.parseReferences(question.reference)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Explanation").font(.headline)
            if parts.paragraphs.isEmpty {
                Text("No explanation available for this question.").foregroundStyle(.secondary)
            }
            ForEach(Array(parts.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                Text(paragraph)
            }
            if !parts.furtherReading.isEmpty {
                Text("Further reading").font(.subheadline.weight(.semibold))
                ForEach(Array(parts.furtherReading.enumerated()), id: \.offset) { _, title in
                    Text(parts.furtherReading.count > 1 ? "• \(title)" : title)
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            ForEach(references, id: \.self) { url in
                Link(url.absoluteString, destination: url).font(.footnote)
            }
            if question.needsReview {
                reviewNote
            }
        }
        .textSelection(.enabled)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quinary, in: .rect(cornerRadius: 12))
    }

    private var reviewNote: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text("Don't trust this answer yet")
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            .font(.subheadline.weight(.semibold))
            Text(question.reviewNote ?? "Auto-extracted with possible defects: \(question.flags.joined(separator: ", ")).")
                .font(.footnote)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 10))
    }

    private var actions: some View {
        HStack {
            Button("Try again") { store.tryAgain() }
                .buttonStyle(.bordered)
            Spacer()
            if store.pos < store.run.count - 1 {
                Button {
                    store.go(to: store.pos + 1)
                } label: {
                    Label("Next", systemImage: "arrow.right").labelStyle(TrailingIconLabelStyle())
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func letter(_ position: Int) -> String { String(UnicodeScalar(UInt8(65 + position))) }
}

#Preview("Choose two, needs review") {
    let questions = [
        ExamQuestion(id: 7, question: "Using this code:\n\n```python\nmodel.add(Dense(\n    256))\n```\n\nWhich two steps reduce training cost?",
                     options: [ExamOption(label: "A", text: "1. Create a dataset 2. Train with AutoML 3. Deploy"),
                               ExamOption(label: "B", text: "Use preemptible VMs."),
                               ExamOption(label: "C", text: "Use a larger machine."),
                               ExamOption(label: "D", text: "Reduce the batch size.")],
                     answers: ["A", "B"], domain: 3,
                     explanation: "Option A is right because it is managed. Option B is right too. References: [Vertex AI | Google Cloud] [TFX guide]",
                     reference: "https://cloud.google.com/vertex-ai", needsReview: true, flags: ["ocr"], source: nil,
                     reviewNote: "The dump's answer conflicts with the docs."),
    ]
    let store = QuizStore(items: questions, save: SaveFile(name: "preview-exam", directory: .temporaryDirectory),
                          cut: { _ in nil })
    ScrollView {
        ExamCardView(question: questions[0], store: store, bank: .pmle).padding()
    }
}
