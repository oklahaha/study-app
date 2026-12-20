import SwiftUI

/// The DSAI tab: flashcards, the quiz and the revision notes.
struct DSAIView: View {
    @Environment(Library.self) private var library
    @State private var showSearch = false

    var body: some View {
        List {
            NavigationLink(value: DSAIRoute.flashcards) {
                row("Flashcards", systemImage: "rectangle.stack", detail: detail(library.flashcards) { "\($0.cards.count.formatted()) cards" })
            }
            NavigationLink(value: DSAIRoute.quiz) {
                row("Quiz", systemImage: "checklist", detail: detail(library.dsaiQuiz) { "\($0.items.count.formatted()) questions" })
            }
            NavigationLink(value: DSAIRoute.notes) {
                row("Notes", systemImage: "book", detail: detail(library.notes) { "\($0.count) lectures" })
            }
        }
        .navigationTitle("DSAI")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Search", systemImage: "magnifyingglass") { showSearch = true }
            }
        }
        .sheet(isPresented: $showSearch) { SearchView() }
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
