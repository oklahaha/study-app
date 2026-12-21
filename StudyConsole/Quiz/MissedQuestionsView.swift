import SwiftUI

/// Retrying uses current content and a fresh shuffle. It owns no practice save file.
@MainActor struct MissedQuestions {
    let store: QuizStore<ExamQuestion>
    let unavailable: Int

    init(attempt: MockAttempt, bank: ExamBank, questions: [ExamQuestion], onStudyAction: @escaping () -> Void) {
        let missed = Set(attempt.missedKeys)
        let items = attempt.bankCode == bank.code ? questions.filter { missed.contains($0.key) && $0.isUsable } : []
        let quiz = QuizStore(items: items, save: nil, cut: { _ in nil }, onStudyAction: onStudyAction)
        store = quiz
        unavailable = missed.count - quiz.items.count
    }
}

struct MissedQuestionsView: View {
    let bank: ExamBank
    @State private var drill: MissedQuestions
    @Environment(\.dismiss) private var dismiss

    init(attempt: MockAttempt, bank: ExamBank, questions: [ExamQuestion], app: AppStore) {
        self.bank = bank
        _drill = State(initialValue: MissedQuestions(attempt: attempt, bank: bank, questions: questions) {
            app.recordStudyAction()
        })
    }

    var body: some View {
        let store = drill.store
        NavigationStack {
            Group {
                if let question = store.current {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            let tally = store.runTally
                            ProgressView(value: Double(tally.answered), total: Double(store.run.count)) {
                                Text("\(tally.answered) of \(store.run.count) checked · \(tally.right) correct")
                                    .font(.headline.monospacedDigit())
                            }
                            Text("Untimed practice. Your mock score and regular quiz answers stay unchanged.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            if drill.unavailable > 0 {
                                Label("\(drill.unavailable) unavailable in this bank", systemImage: "info.circle")
                                    .font(.footnote)
                            }
                            ExamCardView(question: question, store: store, bank: bank)
                        }
                        .padding()
                    }
                    .id(question.key)
                    .safeAreaInset(edge: .bottom) { controls(store) }
                } else {
                    ContentUnavailableView("Questions unavailable", systemImage: "doc.questionmark",
                                           description: Text("The missed questions aren’t in this copy of the exam bank. Your original result is saved."))
                }
            }
            .navigationTitle("Retry missed questions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
    }

    private func controls(_ store: QuizStore<ExamQuestion>) -> some View {
        HStack {
            Button("Previous", systemImage: "chevron.backward") { store.go(to: store.pos - 1) }
                .labelStyle(.iconOnly)
                .disabled(store.pos == 0)
            Spacer()
            if !store.isRevealed {
                Button("Check") {
                    store.check()
                    if let key = store.current?.key { Haptics.verdict(correct: store.outcome(for: key) == .right) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!store.canCheck)
            } else if store.nextUnansweredIndex != nil {
                Button("Next unanswered") { store.goToNextUnanswered() }
                    .buttonStyle(.borderedProminent)
            } else {
                Button("Finish") { dismiss() }.buttonStyle(.borderedProminent)
            }
            Spacer()
            Button("Next", systemImage: "chevron.forward") { store.go(to: store.pos + 1) }
                .labelStyle(.iconOnly)
                .disabled(store.pos >= store.run.count - 1)
        }
        .buttonStyle(.bordered)
        .padding()
        .background(.bar)
    }
}
