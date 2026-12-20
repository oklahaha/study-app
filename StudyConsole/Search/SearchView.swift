import SwiftUI

/// Global offline search across revision notes, flashcards, DSAI quiz, PMLE, and AWS AIF-C01.
struct SearchView: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var scope: SearchScope = .all
    @State private var results: [SearchHit] = []
    @State private var searching = false
    @State private var previewCard: Card?

    /// Which sources have loaded, as a string for the search task's id.
    private var loadedSources: String {
        func ready<T>(_ state: Loaded<T>) -> String { if case .ready = state { "1" } else { "0" } }
        return ready(library.notes) + ready(library.flashcards) + ready(library.dsaiQuiz) + ready(library.pmle) + ready(library.aif)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SearchScope.allCases) { item in
                            Button {
                                scope = item
                            } label: {
                                Text(item.rawValue)
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(scope == item ? AnyShapeStyle(Color(.accent)) : AnyShapeStyle(.fill.tertiary),
                                                in: .capsule)
                                    .foregroundStyle(scope == item ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }

                List {
                    ForEach(results) { hit in
                        Button {
                            open(hit)
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: hit.kind.systemImage)
                                    .foregroundStyle(Color(.accent))
                                    .frame(width: 22)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(hit.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(hit.title)
                                        .font(.subheadline)
                                        .lineLimit(2)
                                    if let snippet = hit.snippet, !snippet.isEmpty {
                                        Text(snippet)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .tint(.primary)
                    }
                }
                .overlay {
                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ContentUnavailableView("Search everything offline", systemImage: "magnifyingglass",
                                               description: Text("Find lectures, flashcards, DSAI questions, or exam questions by keyword or #ID."))
                    } else if !searching && results.isEmpty {
                        ContentUnavailableView.search(text: query)
                    }
                }
            }
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Topic, formula, or #ID")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            // Loading state is part of the id, so a query typed before the content loads runs again once it has.
            .task(id: "\(scope.rawValue)|\(query)|\(loadedSources)") {
                let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !q.isEmpty else {
                    results = []
                    searching = false
                    return
                }
                searching = true
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }

                let notes: [Note] = if case .ready(let v) = library.notes { v } else { [] }
                let cards: [Card] = if case .ready(let v) = library.flashcards { v.cards } else { [] }
                let mcqs: [Mcq] = if case .ready(let v) = library.dsaiQuiz { v.items } else { [] }
                let pmle: [ExamQuestion] = if case .ready(let v) = library.pmle { v.items } else { [] }
                let aif: [ExamQuestion] = if case .ready(let v) = library.aif { v.items } else { [] }

                let found = await SearchEngine.searchAsync(query: q, scope: scope, notes: notes,
                                                           cards: cards, mcqs: mcqs, pmle: pmle, aif: aif)
                guard !Task.isCancelled else { return }
                results = found
                searching = false
            }
            .sheet(item: $previewCard) { card in
                CardPreviewSheet(card: card) { slug in
                    previewCard = nil
                    dismiss()
                    library.openNote(slug: slug)
                }
            }
        }
    }

    private func open(_ hit: SearchHit) {
        switch hit.kind {
        case .note(let slug):
            dismiss()
            library.openNote(slug: slug)
        case .pmle(let key):
            dismiss()
            library.openExamQuestion(bank: .pmle, key: key)
        case .aif(let key):
            dismiss()
            library.openExamQuestion(bank: .aif, key: key)
        case .dsaiQuiz(let id):
            dismiss()
            library.openDSAIQuestion(key: id)
        case .flashcard(let id):
            if case .ready(let store) = library.flashcards, let card = store.card(for: id) {
                previewCard = card
            }
        }
    }
}

/// Inspects a single flashcard from Search or Analytics (leeches), with reveal, bookmark, and note link.
struct CardPreviewSheet: View {
    let card: Card
    let onOpenNote: (String) -> Void

    @Environment(AppStore.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var revealed = false

    private var notes: [Note] {
        if case .ready(let list) = library.notes { return list }
        return []
    }

    private var state: CardState? {
        if case .ready(let store) = library.flashcards { return store.state(of: card.id) }
        return nil
    }

    var body: some View {
        let saved = app.isBookmarked(.flashcards, key: card.id)
        let relatedNote = DSAILink.note(forCourse: card.course, unit: card.unit, in: notes)
        let unitLabel = Deck.unitLabel(course: card.course, unit: card.unit, decks: [card.deck])

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("\(card.course) · \(unitLabel)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let relatedNote {
                            Button {
                                onOpenNote(relatedNote.slug)
                            } label: {
                                Label("Notes", systemImage: "book").font(.footnote)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        RichText(card.front, style: .title3)
                        if revealed {
                            Divider()
                            RichText(card.back)
                        } else {
                            Button("Show answer") {
                                Haptics.reveal()
                                revealed = true
                            }
                            .buttonStyle(.borderedProminent)
                            .padding(.top, 8)
                        }
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .background(.fill.quinary, in: .rect(cornerRadius: 16))

                    if let state, state.phase != .new {
                        HStack(spacing: 16) {
                            stat("Phase", state.phase.rawValue.capitalized)
                            stat("Interval", "\(state.interval)d")
                            stat("Ease", String(format: "%.2f", state.ease))
                            stat("Lapses", "\(state.lapses)")
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.fill.quinary, in: .rect(cornerRadius: 12))
                    }
                }
                .padding()
            }
            .navigationTitle("Flashcard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(saved ? "Remove bookmark" : "Bookmark",
                           systemImage: saved ? "bookmark.fill" : "bookmark") {
                        app.toggleBookmark(.flashcards, key: card.id)
                        Haptics.select()
                    }
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit())
        }
    }
}
