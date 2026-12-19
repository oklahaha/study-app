import SwiftUI

/// The first tab: the streak, what's due in the flashcards, and a way back into each quiz.
struct TodayView: View {
    @Environment(AppStore.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSettings = false
    @State private var now = Date.now // refreshed on appear and on return to the app

    var body: some View {
        List {
            Section {
                LabeledContent {
                    Text(app.todayActions == 1 ? "1 today" : "\(app.todayActions) today")
                } label: {
                    Label(app.streak == 0 ? "No streak yet" : "\(app.streak)-day streak", systemImage: "flame")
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
                    HStack {
                        Label("\(store.studyCount(at: now)) to study now", systemImage: "rectangle.stack")
                        Spacer()
                        Button("Start") {
                            app.dsaiPath = [.flashcards]
                            app.selectedTab = .dsai
                        }
                        .buttonStyle(.borderedProminent)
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
        .onAppear { now = .now }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = .now }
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
                    Text(Self.summary(store.bankTally, total: store.items.count))
                }
            }
            .tint(.primary)
        }
    }

    static func summary(_ t: (answered: Int, right: Int, wrong: Int), total: Int) -> String {
        guard t.answered > 0 else { return "Not started · \(total) questions" }
        let accuracy = Int((Double(t.right) / Double(t.answered) * 100).rounded())
        return "\(t.answered)/\(total) · \(accuracy)% · \(t.wrong) wrong"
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
