import SwiftUI

/// The flashcards, once their file has loaded.
struct FlashcardsScreen: View {
    @Environment(Library.self) private var library

    var body: some View {
        LoadedView(library.flashcards) { FlashcardsView(store: $0) }
    }
}

/// Anki-style study: the front, Show answer, then Again / Hard / Good / Easy, each labelled with
/// the interval it schedules.
struct FlashcardsView: View {
    let store: FlashcardStore
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showFilter = false
    @State private var showLimits = false

    var body: some View {
        Group {
            if let card = store.current {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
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
                Button("Decks", systemImage: "square.stack.3d.up") { showFilter = true }
                Button("Limits", systemImage: "slider.horizontal.3") { showLimits = true }
            }
        }
        .sheet(isPresented: $showFilter) {
            NavigationStack {
                DeckFilterView(courses: Deck.courses(store.cards), units: Deck.units(store.cards), filter: store.filter,
                               count: dueLabel, onChange: { store.setFilter($0) })
                    .navigationTitle("Decks")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showFilter = false } }
                    }
            }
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
                store.refill()
            }
        }
    }

    private var header: some View {
        let c = store.counts
        return HStack(alignment: .firstTextBaseline) {
            Text("\(store.queue.count) in queue").font(.headline.monospacedDigit())
            Spacer()
            Text("Due \(c.due) · New \(c.fresh) · Learning \(c.learning)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func cardView(_ card: Card) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(card.course) · \(Deck.unitLabel(course: card.course, unit: card.unit, decks: [card.deck]))")
                .font(.footnote)
                .foregroundStyle(.secondary)
            RichText(card.front, style: .title3)
            if store.revealed {
                Divider()
                RichText(card.back)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, minHeight: 180, alignment: .topLeading)
        .background(.fill.quinary, in: .rect(cornerRadius: 16))
        .contentShape(.rect)
        .onTapGesture { store.reveal() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(store.revealed ? [] : .isButton)
        .accessibilityHint(store.revealed ? "" : "Shows the answer")
    }

    private var controls: some View {
        VStack(spacing: 10) {
            undoRow
            if store.revealed {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8),
                                         count: dynamicTypeSize.isAccessibilitySize ? 2 : 4), spacing: 8) {
                    ForEach(Grade.allCases, id: \.self) { grade in
                        let button = Button { store.grade(grade) } label: {
                            VStack(spacing: 2) {
                                Text(grade.label).font(.headline)
                                Text(store.previews[grade] ?? "").font(.caption.monospacedDigit())
                            }
                            .frame(maxWidth: .infinity)
                        }
                        // Good is the usual answer, so it's the filled one.
                        Group {
                            if grade == .good { button.buttonStyle(.borderedProminent) } else { button.buttonStyle(.bordered) }
                        }
                        .accessibilityLabel("\(grade.label), \(store.previews[grade] ?? "")")
                    }
                }
            } else {
                Button { store.reveal() } label: {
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
            Label("Done for now", systemImage: "checkmark.circle")
        } description: {
            TimelineView(.everyMinute) { _ in
                if let next = store.nextDue {
                    Text("Next card due \(next.formatted(.relative(presentation: .named)))")
                } else {
                    Text("Nothing is scheduled yet.")
                }
            }
        } actions: {
            if store.canUndo {
                Button("Undo last grade", systemImage: "arrow.uturn.backward") { store.undo() }
            }
        }
    }

    private func dueLabel(_ unit: DeckUnit) -> String? {
        let cards = store.cards.filter { $0.course == unit.course && $0.unit == unit.unit }
        let due = SRS.counts(cards, store.states, now: .now).due
        return due > 0 ? "\(due) due" : nil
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
            .confirmationDialog("Forget every card's review history and start over?", isPresented: $confirmReset,
                                titleVisibility: .visible) {
                Button("Reset", role: .destructive) { store.resetHistory() }
            }
        }
    }
}
