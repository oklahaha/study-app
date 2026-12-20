import SwiftUI
import UserNotifications

@main
struct StudyConsoleApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(delegate.app)
                .environment(delegate.library)
        }
    }
}

/// Owns the app's state, so a tapped notification can reach it even when it launches the app.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    let app = AppStore(save: SaveFile(name: "app"))
    lazy var library = Library(app: app)

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// A tapped reminder opens Today.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        app.selectedTab = .today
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
        .task {
            await library.loadStudyContent()
            await library.loadNotes()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { library.rescheduleReminders() }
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
