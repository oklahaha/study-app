import SwiftUI

/// The DSAI tab: flashcards, the quiz and the revision notes.
struct DSAIView: View {
    @Environment(Library.self) private var library

    var body: some View {
        List {
            NavigationLink(value: DSAIRoute.flashcards) {
                row("Flashcards", systemImage: "rectangle.stack", detail: detail(library.flashcards) { "\($0.cards.count) cards" })
            }
            NavigationLink(value: DSAIRoute.quiz) {
                row("Quiz", systemImage: "checklist", detail: detail(library.dsaiQuiz) { "\($0.items.count) questions" })
            }
            if case .ready(let notes) = library.notes {
                NavigationLink(value: DSAIRoute.notes) {
                    row("Notes", systemImage: "book", detail: "\(notes.count) lectures")
                }
            }
        }
        .navigationTitle("DSAI")
    }

    private func row(_ title: String, systemImage: String, detail: String) -> some View {
        LabeledContent {
            Text(detail)
        } label: {
            Label(title, systemImage: systemImage)
        }
    }

    private func detail<T>(_ state: Loaded<T>, _ ready: (T) -> String) -> String {
        switch state {
        case .loading: "Loading…"
        case .failed: "Couldn't load"
        case .ready(let value): ready(value)
        }
    }
}
