import SwiftUI

/// One DSAI question: rich text with formulas, a hint before checking, a link to its lecture notes,
/// and each option's own explanation under it after checking.
struct McqCardView: View {
    let question: Mcq
    let store: QuizStore<Mcq>
    let unitLabel: String
    let relatedNote: Note?
    let onOpenNote: (String) -> Void
    @State private var showHint = false

    private var isMulti: Bool { question.answers.count > 1 }
    private var revealed: Bool { store.isRevealed }
    private var picked: [String] { revealed ? store.answer(for: question.key) ?? [] : store.pending }

    var body: some View {
        let shuffle = Presenter.shuffle(labels: question.optionLabels,
                                        key: Presenter.mcqKey(id: question.id, seed: store.optSeed))
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("\(question.course) · \(unitLabel)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                if let relatedNote {
                    Button {
                        onOpenNote(relatedNote.slug)
                    } label: {
                        Label("Notes", systemImage: "book")
                            .font(.footnote)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            RichText(question.question)
            if isMulti && !revealed {
                Text("Choose \(question.answers.count)").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                ForEach(Array(shuffle.order.enumerated()), id: \.offset) { position, original in
                    let opt = question.options[original]
                    OptionButton(letter: optionLetter(position), isMulti: isMulti, isPicked: picked.contains(opt.label),
                                 isAnswer: question.answers.contains(opt.label), revealed: revealed,
                                 action: {
                                     if !revealed { Haptics.select() }
                                     store.select(opt.label)
                                 }) {
                        RichText(opt.text)
                        if revealed && !opt.explanation.isEmpty {
                            RichText(opt.explanation, style: .subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if revealed {
                Verdict(right: QuizRun.isCorrect(picked, question.answers),
                        answer: question.answers.compactMap { shuffle.origToDisplay[$0] }.sorted().joined(separator: ", "))
                CardActions(store: store)
            } else {
                if !question.hint.isEmpty {
                    if showHint {
                        Label { RichText(question.hint, style: .callout) } icon: { Image(systemName: "lightbulb") }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.fill.quinary, in: .rect(cornerRadius: 10))
                    } else {
                        Button("Hint", systemImage: "lightbulb") { showHint = true }
                            .buttonStyle(.bordered)
                    }
                }
                CheckHint(store: store, needed: question.answers.count)
            }
        }
    }
}

/// The DSAI quiz, once its file has loaded.
struct DSAIQuizScreen: View {
    @Environment(Library.self) private var library

    var body: some View {
        LoadedView(library.dsaiQuiz) { store in
            DSAIQuizContent(store: store)
        }
    }
}

private struct DSAIQuizContent: View {
    let store: QuizStore<Mcq>
    @Environment(Library.self) private var library

    private let courses: [String]
    private let units: [DeckUnit]
    private let unitLabels: [String: String]

    init(store: QuizStore<Mcq>) {
        self.store = store
        courses = Deck.courses(store.items)
        let derived = Deck.units(store.items)
        units = derived
        unitLabels = Dictionary(uniqueKeysWithValues: derived.map { (Deck.unitKey($0.course, $0.unit), $0.label) })
    }

    var body: some View {
        let notes: [Note] = if case .ready(let list) = library.notes { list } else { [] }
        QuizView(store: store, title: "DSAI quiz", bookmarkKind: .dsaiQuiz,
                 filterDescription: Deck.describe(store.filter.deck, unitLabels: unitLabels)) {
            DeckFilterView(courses: courses, units: units,
                           filter: store.filter.deck, count: { "\($0.count)" },
                           onChange: { store.setFilter(QuizFilter(deck: $0)) })
        } card: { question in
            let label = unitLabels[Deck.unitKey(question.course, question.unit)]
                ?? Deck.unitLabel(course: question.course, unit: question.unit, decks: [question.deck])
            let note = DSAILink.note(forCourse: question.course, unit: question.unit, in: notes)
            McqCardView(question: question, store: store, unitLabel: label, relatedNote: note) { slug in
                library.openStudyNote(slug: slug)
            }
        }
    }
}
