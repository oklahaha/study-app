import SwiftUI

/// One DSAI question: rich text with formulas, a hint before checking, and each option's own
/// explanation under it after checking.
struct McqCardView: View {
    let question: Mcq
    let store: QuizStore<Mcq>
    @State private var showHint = false

    private var isMulti: Bool { question.answers.count > 1 }
    private var revealed: Bool { store.isRevealed }
    private var picked: [String] { revealed ? store.answer(for: question.key) ?? [] : store.pending }

    var body: some View {
        let shuffle = Presenter.shuffle(labels: question.optionLabels,
                                        key: Presenter.mcqKey(id: question.id, seed: store.optSeed))
        VStack(alignment: .leading, spacing: 16) {
            Text("\(question.course) · \(Deck.unitLabel(course: question.course, unit: question.unit, decks: [question.deck]))")
                .font(.footnote)
                .foregroundStyle(.secondary)
            RichText(question.question)
            if isMulti && !revealed {
                Text("Choose \(question.answers.count)").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                ForEach(Array(shuffle.order.enumerated()), id: \.offset) { position, original in
                    let opt = question.options[original]
                    OptionButton(letter: optionLetter(position), isMulti: isMulti, isPicked: picked.contains(opt.label),
                                 isAnswer: question.answers.contains(opt.label), revealed: revealed,
                                 action: { store.select(opt.label) }) {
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
            QuizView(store: store, title: "DSAI quiz") {
                DeckFilterView(courses: Deck.courses(store.items), units: Deck.units(store.items),
                               filter: store.filter.deck, count: { "\($0.count)" },
                               onChange: { store.setFilter(QuizFilter(deck: $0)) })
            } card: { question in
                McqCardView(question: question, store: store)
            }
        }
    }
}
