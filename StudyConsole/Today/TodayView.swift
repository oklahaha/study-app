import SwiftUI

/// The first tab: the streak, what's due in the flashcards, and a way back into each quiz.
struct TodayView: View {
    @Environment(AppStore.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSettings = false
    @State private var now = Date.now // refreshed on appear, on return to the app, and every 30 s

    var body: some View {
        List {
            Section {
                LabeledContent {
                    Text(app.todayActions == 1 ? "1 today" : "\(app.todayActions) today")
                } label: {
                    Label {
                        Text(app.streak == 0 ? "No streak yet" : "\(app.streak)-day streak")
                    } icon: {
                        Image(systemName: app.streak == 0 ? "flame" : "flame.fill")
                            .foregroundStyle(app.streak == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.orange))
                    }
                }
                .accessibilityElement(children: .combine)
            }

            Section("Flashcards") {
                switch library.flashcards {
                case .loading:
                    ProgressView()
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle")
                case .ready(let store):
                    let count = store.studyCount(at: now) // builds a whole queue, so once per render
                    HStack {
                        Label("\(count) to study now", systemImage: "rectangle.stack")
                        Spacer()
                        Button("Start") {
                            app.dsaiPath = [.flashcards]
                            app.selectedTab = .dsai
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(count == 0 && store.queue.isEmpty) // a learning card in the live queue still plays
                    }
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
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { showSettings = true }
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = .now }
        }
        // On each visit and then every 30 s: learning steps come due by the minute.
        .task {
            while !Task.isCancelled {
                now = .now
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    @ViewBuilder
    private func quizRow<Item>(_ title: String, _ state: Loaded<QuizStore<Item>>, open: @escaping () -> Void) -> some View {
        switch state {
        case .loading:
            LabeledContent(title) { ProgressView() }
        case .failed(let message):
            LabeledContent(title, value: message)
        case .ready(let store):
            Button(action: open) {
                LabeledContent {
                    Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
                } label: {
                    Text(title)
                    Text(store.summary)
                }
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
