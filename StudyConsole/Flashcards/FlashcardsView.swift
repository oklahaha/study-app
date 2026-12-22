import SwiftUI

/// The flashcards, once their file has loaded.
struct FlashcardsScreen: View {
    @Environment(Library.self) private var library

    var body: some View {
        LoadedView(library.flashcards) { FlashcardsView(store: $0) }
    }
}

/// Anki-style study: the front, Show answer, then Again / Hard / Good / Easy, each labelled with
/// the interval it schedules, plus bookmarks, visible filter chips, and lecture note links.
struct FlashcardsView: View {
    let store: FlashcardStore
    @Environment(AppStore.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showFilter = false
    @State private var showLimits = false

    private var notes: [Note] {
        if case .ready(let list) = library.notes { return list }
        return []
    }

    var body: some View {
        Group {
            if let card = store.current {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        activeChips
                        cardView(card)
                    }
                    .padding()
                }
                .id(card.id) // each card starts scrolled to the top
                .safeAreaInset(edge: .bottom) { controls }
            } else {
                done
            }
        }
        .navigationTitle("Flashcards")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar) // the grade buttons take the bottom edge
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let card = store.current {
                    let saved = app.isBookmarked(.flashcards, key: card.id)
                    Button(saved ? "Remove bookmark" : "Bookmark",
                           systemImage: saved ? "bookmark.fill" : "bookmark") {
                        app.toggleBookmark(.flashcards, key: card.id)
                        Haptics.select()
                    }
                }
                Button("Decks", systemImage: store.hasActiveSlice ? "square.stack.3d.up.fill" : "square.stack.3d.up") {
                    showFilter = true
                }
                Button("Limits", systemImage: "slider.horizontal.3") { showLimits = true }
            }
        }
        .sheet(isPresented: $showFilter) {
            FlashcardDecksSheet(store: store)
        }
        .sheet(isPresented: $showLimits) { LimitsView(store: store) }
        .onAppear { store.refill() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.refill() }
        }
        // While nothing is left, check every 30 s for a learning step that has come due.
        .task(id: store.queue.isEmpty) {
            while store.queue.isEmpty && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                store.refill()
            }
        }
    }

    private var header: some View {
        let c = store.queueCounts
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return layout {
            Text("\(c.total) in queue").font(.headline.monospacedDigit())
            if !dynamicTypeSize.isAccessibilitySize { Spacer() }
            Text(c.queueSummary)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var activeChips: some View {
        if store.hasActiveSlice {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if store.bookmarkedOnly {
                        FilterChip("Bookmarked") { store.setBookmarkedOnly(false) }
                    }
                    if let desc = store.filterDescription {
                        FilterChip(desc) { store.setFilter(DeckFilter()) }
                    }
                }
            }
        }
    }

    private func cardView(_ card: Card) -> some View {
        let relatedNote = DSAILink.note(forCourse: card.course, unit: card.unit, in: notes)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(card.course) · \(store.unitLabel(for: card))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                if let relatedNote {
                    Button {
                        library.openStudyNote(slug: relatedNote.slug)
                    } label: {
                        Label("Notes", systemImage: "book")
                            .font(.footnote)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                RichText(card.front, style: .title3)
                if store.revealed {
                    Divider()
                    RichText(card.back)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else {
                    Spacer(minLength: 24)
                    Text("Tap card to reveal")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .onTapGesture {
                if !store.revealed {
                    Haptics.reveal()
                    store.reveal()
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, minHeight: 200, alignment: .topLeading)
        .background(.fill.quinary, in: .rect(cornerRadius: 16))
        .contentShape(.rect)
        .animation(.easeInOut(duration: 0.18), value: store.revealed)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            undoRow
            if store.revealed {
                let previews = store.previews
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8),
                                         count: dynamicTypeSize.isAccessibilitySize ? 2 : 4), spacing: 8) {
                    ForEach(Grade.allCases, id: \.self) { grade in
                        let button = Button {
                            Haptics.grade()
                            store.grade(grade)
                        } label: {
                            VStack(spacing: 2) {
                                Text(grade.label).font(.headline)
                                Text(previews[grade] ?? "").font(.caption.monospacedDigit())
                            }
                            .frame(maxWidth: .infinity)
                        }
                        // Good is the usual answer, so it's the filled one.
                        Group {
                            if grade == .good { button.buttonStyle(.borderedProminent) } else { button.buttonStyle(.bordered) }
                        }
                        .accessibilityLabel("\(grade.label), \(previews[grade] ?? "")")
                    }
                }
            } else {
                Button {
                    Haptics.reveal()
                    store.reveal()
                } label: {
                    Text("Show answer").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .padding()
        .background(.bar)
    }

    @ViewBuilder
    private var undoRow: some View {
        if let note = store.undoNote {
            HStack {
                Text(note).font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button { store.undo() } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                        .padding(.horizontal, 8)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
            }
        }
    }

    private var done: some View {
        ContentUnavailableView {
            Label(store.bookmarkedOnly && store.bookmarkedCount == 0 ? "No bookmarked cards" : "Done for now",
                  systemImage: store.bookmarkedOnly && store.bookmarkedCount == 0 ? "bookmark" : "checkmark.circle")
        } description: {
            VStack(spacing: 6) {
                if let desc = store.filterDescription {
                    Text("Filtered to \(desc)").font(.footnote).foregroundStyle(.secondary)
                }
                if store.bookmarkedOnly && store.bookmarkedCount == 0 {
                    Text("Bookmark cards with the toolbar button to drill them together.")
                } else {
                    TimelineView(.everyMinute) { _ in
                        if let next = store.nextDue {
                            Text("Next card due \(next.formatted(.relative(presentation: .named)))")
                        } else {
                            Text("Nothing is scheduled yet.")
                        }
                    }
                }
            }
        } actions: {
            if store.canUndo {
                Button("Undo last grade", systemImage: "arrow.uturn.backward") { store.undo() }
            }
            if store.bookmarkedOnly {
                Button("Show all cards") { store.setBookmarkedOnly(false) }
                    .buttonStyle(.borderedProminent)
            } else if !store.filter.isEmpty {
                Button("Show all decks") { store.setFilter(DeckFilter()) }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

extension UnitCounts {
    var queueSummary: String {
        var parts: [String] = []
        if due > 0 { parts.append("\(due.formatted()) due") }
        if fresh > 0 { parts.append("\(fresh.formatted()) new") }
        if learning > 0 { parts.append("\(learning.formatted()) in learning") }
        return parts.joined(separator: " · ")
    }
}

/// Deck picker for flashcards: precomputes per-unit counts in O(N) once and includes the Bookmarked filter.
private struct FlashcardDecksSheet: View {
    let store: FlashcardStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let summaries = store.unitSummaries(at: .now)
        NavigationStack {
            VStack(spacing: 0) {
                Toggle(isOn: Binding(get: { store.bookmarkedOnly }, set: { store.setBookmarkedOnly($0) })) {
                    Label("Bookmarked only (\(store.bookmarkedCount))", systemImage: "bookmark")
                }
                .padding(.horizontal)
                .padding(.vertical, 10)
                Divider()
                DeckFilterView(courses: store.courses, units: store.units, filter: store.filter,
                               count: { unit in
                                   let s = summaries[Deck.unitKey(unit.course, unit.unit)]
                                   if let due = s?.due, due > 0 { return "\(due) due" }
                                   if let learning = s?.learning, learning > 0 { return "\(learning) learning" }
                                   if let fresh = s?.fresh, fresh > 0 { return "\(fresh) new" }
                                   return "\(unit.count)"
                               },
                               onChange: { store.setFilter($0) })
            }
            .navigationTitle("Decks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

/// New cards and reviews a day, and the history reset.
private struct LimitsView: View {
    let store: FlashcardStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("New cards a day: \(store.limits.newPerDay)", value: Binding(
                        get: { store.limits.newPerDay },
                        set: { store.setLimits(Limits(newPerDay: $0, reviewPerDay: store.limits.reviewPerDay)) }),
                            in: 0...9999)
                    Stepper("Reviews a day: \(store.limits.reviewPerDay)", value: Binding(
                        get: { store.limits.reviewPerDay },
                        set: { store.setLimits(Limits(newPerDay: store.limits.newPerDay, reviewPerDay: $0)) }),
                            in: 0...9999, step: 10)
                } footer: {
                    let today = store.log[SRS.dayKey(.now)] ?? DayLog()
                    Text("Today: \(today.newDone) new, \(today.reviewsDone) reviews.")
                }
                Section {
                    Button("Reset review history", role: .destructive) { confirmReset = true }
                } footer: {
                    Text("Forgets every card's schedule and starts the deck over. Your streak stays.")
                }
            }
            .navigationTitle("Limits")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .presentationDetents([.medium, .large])
            .alert("Reset review history?", isPresented: $confirmReset) {
                Button("Reset", role: .destructive) { store.resetHistory() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Every card's schedule is erased and the deck starts over. You can't undo this.")
            }
        }
    }
}
