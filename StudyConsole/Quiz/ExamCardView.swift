import SwiftUI

/// One PMLE / AWS question: the stem, shuffled options, Check, and after checking the verdict,
/// the explanation, its references and any review note. Answers are kept in original labels.
struct ExamCardView: View {
    let question: ExamQuestion
    let store: QuizStore<ExamQuestion>
    let bank: ExamBank

    private var isMulti: Bool { question.answers.count > 1 }
    private var revealed: Bool { store.isRevealed }
    private var picked: [String] { revealed ? store.answer(for: question.key) ?? [] : store.pending }

    var body: some View {
        let shuffle = Presenter.shuffle(labels: question.optionLabels,
                                        key: Presenter.examKey(id: question.id, seed: store.optSeed))
        VStack(alignment: .leading, spacing: 16) {
            badges
            stem
            if isMulti && !revealed {
                Text("Choose \(question.answers.count)").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                ForEach(Array(shuffle.order.enumerated()), id: \.offset) { position, original in
                    let opt = question.options[original]
                    OptionButton(letter: optionLetter(position), isMulti: isMulti, isPicked: picked.contains(opt.label),
                                 isAnswer: question.answers.contains(opt.label), revealed: revealed,
                                 action: { store.select(opt.label) }) {
                        optionText(opt.text)
                    }
                }
            }
            if revealed {
                Verdict(right: QuizRun.isCorrect(picked, question.answers),
                        answer: question.answers.compactMap { shuffle.origToDisplay[$0] }.sorted().joined(separator: ", "))
                explanation(shuffle)
                CardActions(store: store)
            } else {
                CheckHint(store: store, needed: question.answers.count)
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
            Text("ID \(question.id)").foregroundStyle(.secondary)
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
                reviewNote(shuffle)
            }
        }
        .textSelection(.enabled)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quinary, in: .rect(cornerRadius: 12))
    }

    private func reviewNote(_ shuffle: Shuffle) -> some View {
        // Notes name the original letters, and a letter can't always be told from a word ("A cache…"),
        // so the note stays as written and says where its letters went.
        let moved = question.optionLabels.compactMap { label in
            shuffle.origToDisplay[label].flatMap { $0 == label ? nil : "\(label) is now \($0)" }
        }
        return VStack(alignment: .leading, spacing: 4) {
            Label {
                Text("Don't trust this answer yet")
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            .font(.subheadline.weight(.semibold))
            Text(question.reviewNote ?? "Auto-extracted with possible defects: \(question.flags.joined(separator: ", ")).")
                .font(.footnote)
            if question.reviewNote != nil && !moved.isEmpty {
                Text("Letters in this note are the original ones: \(moved.joined(separator: ", ")).")
                    .font(.footnote.italic())
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.12), in: .rect(cornerRadius: 10))
    }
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
