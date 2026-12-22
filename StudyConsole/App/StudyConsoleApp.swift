import SwiftUI
import UserNotifications

@main
struct StudyConsoleApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var retried = false

    var body: some Scene {
        WindowGroup {
            if (delegate.recovered || retried) && !delegate.library.restoreInterrupted {
                RootView()
                    .environment(delegate.app)
                    .environment(delegate.library)
            } else {
                // No store is made, so nothing is saved, until the interrupted restore is undone.
                ContentUnavailableView {
                    Label("Restore interrupted", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("A restore was cut short and your earlier progress couldn't be put back yet. Nothing has been changed since.")
                } actions: {
                    Button("Try again") {
                        retried = delegate.retryRecovery()
                        if retried { delegate.library.restoreInterrupted = false }
                    }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }
}

/// Owns the app's state, so a tapped notification can reach it even when it launches the app.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// Runs before any save loads; while false, `app` and `library` must not be touched.
    private(set) var recovered = RestoreJournal.recover()
    lazy var app = AppStore(save: SaveFile(name: "app"))
    private let timers = MockTimerScheduler()
    lazy var library = Library(app: app, mockHistory: MockHistoryStore(onTimersChanged: timers.refresh))

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// Open only the original mock. A stale alert must never start a different exam.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard recovered, !library.restoreInterrupted else { return }
        if let id = response.notification.request.content.userInfo["mockID"] as? String,
           let draft = library.mockHistory.history.drafts?.values.first(where: { $0.id.uuidString == id }) {
            app.examsPath = [draft.bankCode == ExamBank.pmle.code ? .mockPMLE : .mockAIF]
            app.selectedTab = .exams
            return
        }
        app.selectedTab = .today
    }

    func retryRecovery() -> Bool {
        recovered = RestoreJournal.recover()
        return recovered
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.selectedTab) {
            Tab("Today", systemImage: "sun.max", value: AppTab.today) {
                NavigationStack { TodayView() }
            }
            Tab("Exams", systemImage: "checklist", value: AppTab.exams) {
                NavigationStack(path: $app.examsPath) {
                    ExamsView()
                        .navigationDestination(for: ExamRoute.self) { ExamQuizScreen(route: $0) }
                }
            }
            Tab("DSAI", systemImage: "graduationcap", value: AppTab.dsai) {
                NavigationStack(path: $app.dsaiPath) {
                    DSAIView()
                        .navigationDestination(for: DSAIRoute.self) { route in
                            switch route {
                            case .quiz: DSAIQuizScreen()
                            case .flashcards: FlashcardsScreen()
                            case .notes: NotesScreen(slug: nil)
                            case .note(let slug): NotesScreen(slug: slug)
                            }
                        }
                }
            }
        }
        .preferredColorScheme(app.settings.colorScheme)
        .onChange(of: app.settings.textSize, initial: true) { applyTextSize() }
        .task {
            await library.loadStudyContent()
            await library.loadNotes()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                library.mockHistory.refreshTimers()
            } else if phase == .background {
                library.rescheduleReminders()
                app.flushReadingPosition()
            }
        }
    }

    /// Set on the window scene because sheets don't inherit SwiftUI's `.dynamicTypeSize` from this view.
    private func applyTextSize() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            if let size = app.settings.dynamicTypeSize {
                scene.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(size)
            } else {
                scene.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
            }
        }
    }
}

/// A mode's screen once its file has loaded: a spinner until then, or an error naming the file.
struct LoadedView<T, Content: View>: View {
    let state: Loaded<T>
    @ViewBuilder let content: (T) -> Content

    init(_ state: Loaded<T>, @ViewBuilder content: @escaping (T) -> Content) {
        self.state = state
        self.content = content
    }

    var body: some View {
        switch state {
        case .loading:
            ProgressView()
        case .ready(let value):
            content(value)
        case .failed(let message):
            ContentUnavailableView("Couldn't load this", systemImage: "exclamationmark.triangle", description: Text(message))
        }
    }
}
