import SwiftUI

/// The first tab: streak with 7-day strip, what's due in flashcards, continue reading, and each quiz.
struct TodayView: View {
    @Environment(AppStore.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showSettings = false
    @State private var showSearch = false
    @State private var showAnalytics = false
    @State private var now = Date.now // refreshed on appear, on return to the app, and every 30 s

    var body: some View {
        let streak = app.streak(at: now)
        let todayCount = app.todayActions(at: now)
        let lastWeek = Streak.lastDays(app.settings.activity, count: 7, now: now)

        List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    LabeledContent {
                        Text(todayCount == 1 ? "1 today" : "\(todayCount) today")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } label: {
                        Label {
                            Text(streak == 0 ? "No streak yet" : "\(streak)-day streak")
                                .font(.headline)
                        } icon: {
                            Image(systemName: streak == 0 ? "flame" : "flame.fill")
                                .foregroundStyle(streak == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.orange))
                        }
                    }
                    .accessibilityElement(children: .combine)

                    HStack(spacing: 0) {
                        ForEach(lastWeek) { day in
                            VStack(spacing: 4) {
                                Text(day.date.formatted(.dateTime.weekday(.narrow)))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Circle()
                                    .fill(day.count > 0 ? Color(.accent) : Color.secondary.opacity(0.2))
                                    .frame(width: 10, height: 10)
                            }
                            .frame(maxWidth: .infinity)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(day.date.formatted(.dateTime.weekday(.wide)))
                            .accessibilityValue(day.count == 0 ? "no activity" : "\(day.count) action\(day.count == 1 ? "" : "s")")
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            if library.mockHistory.history.drafts?.isEmpty == false {
                Section("Unfinished exams") {
                    mockRow(.pmle, route: .mockPMLE)
                    mockRow(.aif, route: .mockAIF)
                }
            }

            Section("Flashcards") {
                switch library.flashcards {
                case .loading:
                    ProgressView()
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle")
                case .ready(let store):
                    flashcardsCard(store)
                }
            }

            if let lastNote = lastOpenedNote {
                Section("Continue reading") {
                    Button {
                        library.openNote(slug: lastNote.slug)
                    } label: {
                        LabeledContent {
                            Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
                        } label: {
                            Label(lastNote.title, systemImage: "book")
                            Text("\(lastNote.course) · \(lastNote.unitLabel)")
                        }
                    }
                    .tint(.primary)
                }
            }

            Section("Continue") {
                quizRow(ExamBank.pmle.title, library.pmle) {
                    app.examsPath = [.pmle]
                    app.selectedTab = .exams
                }
                quizRow(ExamBank.aif.title, library.aif) {
                    app.examsPath = [.aif]
                    app.selectedTab = .exams
                }
                quizRow("DSAI quiz", library.dsaiQuiz) {
                    app.dsaiPath = [.quiz]
                    app.selectedTab = .dsai
                }
            }
        }
        .navigationTitle("Today")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Search", systemImage: "magnifyingglass") { showSearch = true }
                Button("Stats", systemImage: "chart.bar") { showAnalytics = true }
                Button("Settings", systemImage: "gearshape") { showSettings = true }
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showSearch) { SearchView() }
        .sheet(isPresented: $showAnalytics) { AnalyticsView() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                now = .now
                refillFlashcardsIfReady()
            }
        }
        // On each visit and then every 30 s: learning steps come due by the minute.
        .task {
            while !Task.isCancelled {
                now = .now
                refillFlashcardsIfReady()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    @ViewBuilder private func mockRow(_ bank: ExamBank, route: ExamRoute) -> some View {
        if let draft = library.mockHistory.draft(forCode: bank.code) {
            Button {
                app.examsPath = [route]
                app.selectedTab = .exams
            } label: {
                LabeledContent {
                    MockDraftStatus(draft: draft)
                } label: {
                    Label("\(bank.code) mock", systemImage: "timer")
                }
            }
        }
    }

    private var lastOpenedNote: Note? {
        guard let slug = app.settings.lastOpenedNote,
              case .ready(let notes) = library.notes else { return nil }
        return notes.first { $0.slug == slug }
    }

    private func refillFlashcardsIfReady() {
        if case .ready(let store) = library.flashcards {
            store.refill()
        }
    }

    private func flashcardsCard(_ store: FlashcardStore) -> some View {
        let c = store.queueCounts
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 3) {
                if c.total > 0 {
                    Label("\(c.total) to study now", systemImage: "rectangle.stack")
                        .font(.body)
                    Text(c.queueSummary)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Label("All caught up", systemImage: "checkmark.circle")
                        .font(.body)
                    if let next = store.nextDue(at: now) {
                        Text("Next due \(next.formatted(.relative(presentation: .named)))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Nothing scheduled in this filter")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer() }
            if c.total > 0 {
                Button("Start") {
                    app.dsaiPath = [.flashcards]
                    app.selectedTab = .dsai
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("Open") {
                    app.dsaiPath = [.flashcards]
                    app.selectedTab = .dsai
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func quizRow<Item>(_ title: String, _ state: Loaded<QuizStore<Item>>, open: @escaping () -> Void) -> some View {
        switch state {
        case .loading:
            LabeledContent(title) { ProgressView() }
        case .failed(let message):
            LabeledContent(title, value: message)
        case .ready(let store):
            let tally = store.bankTally
            Button(action: open) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title)
                            Text(store.summary)
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
                    }
                    if !store.items.isEmpty {
                        ProgressView(value: Double(tally.answered), total: Double(store.items.count))
                            .tint(Color(.accent))
                    }
                }
                .padding(.vertical, 2)
            }
            .tint(.primary)
        }
    }
}

#Preview {
    let app = AppStore(save: SaveFile(name: "preview-app", directory: .temporaryDirectory))
    let library = Library(app: app)
    NavigationStack { TodayView() }
        .environment(app)
        .environment(library)
        .task { await library.loadStudyContent() }
}
