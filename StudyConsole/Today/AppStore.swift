import Foundation
import Observation

enum AppTab: Hashable { case today, exams, dsai }

/// App-wide settings and the streak's activity log. A mode's reset never touches these.
nonisolated struct AppSave: Codable, Equatable, Sendable {
    var version = 1
    var reminderOn = false
    var reminderHour = 19
    var reminderMinute = 0
    var activity = ActivityLog()
}

@MainActor @Observable final class AppStore {
    var selectedTab: AppTab = .today
    var examsPath: [ExamRoute] = []
    var dsaiPath: [DSAIRoute] = []
    private(set) var settings: AppSave

    private let file: SaveFile<AppSave>
    private let now: () -> Date
    private let calendar: Calendar

    init(save: SaveFile<AppSave>, now: @escaping () -> Date = { .now }, calendar: Calendar = .current) {
        file = save
        self.now = now
        self.calendar = calendar
        settings = save.load() ?? AppSave()
    }

    var streak: Int { Streak.current(settings.activity, now: now(), calendar: calendar) }

    var todayActions: Int { settings.activity.days[SRS.dayKey(now(), calendar: calendar)] ?? 0 }

    func recordStudyAction() {
        settings.activity.record(now(), calendar: calendar)
        persist()
    }

    func setReminder(on: Bool, hour: Int, minute: Int) {
        settings.reminderOn = on
        settings.reminderHour = min(23, max(0, hour))
        settings.reminderMinute = min(59, max(0, minute))
        persist()
    }

    private func persist() {
        // shortcut: a failed write is dropped silently; surface it if settings ever go missing.
        try? file.save(settings)
    }
}
