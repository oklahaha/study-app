import Foundation
import SwiftUI
import Testing
@testable import StudyConsole

struct StreakTests {
    let cal = Fixtures.calendar
    let now = Fixtures.now

    func log(daysAgo: [Int]) -> ActivityLog {
        var log = ActivityLog()
        for d in daysAgo { log.record(cal.date(byAdding: .day, value: -d, to: now)!, calendar: cal) }
        return log
    }

    @Test func countsConsecutiveDaysUpToTodayOrYesterday() {
        #expect(Streak.current(ActivityLog(), now: now, calendar: cal) == 0)
        #expect(Streak.current(log(daysAgo: [0]), now: now, calendar: cal) == 1)
        #expect(Streak.current(log(daysAgo: [1, 2]), now: now, calendar: cal) == 2, "not studied yet today doesn't break it")
        #expect(Streak.current(log(daysAgo: [0, 1, 3]), now: now, calendar: cal) == 2)
        #expect(Streak.current(log(daysAgo: [2]), now: now, calendar: cal) == 0)
    }

    @Test func recordCountsActionsPerDay() {
        var log = ActivityLog()
        log.record(now, calendar: cal)
        log.record(now.addingTimeInterval(60), calendar: cal)
        #expect(log.days[SRS.dayKey(now, calendar: cal)] == 2)
    }

    @MainActor @Test func appStoreKeepsTheStreakAndReminder() {
        let file: SaveFile<AppSave> = Fixtures.tempSave("app")
        let clock = TestClock()
        let store = AppStore(save: file, now: { clock.now }, calendar: cal)
        #expect(store.streak == 0)
        store.recordStudyAction()
        #expect(store.todayActions == 1)
        store.setReminder(on: true, hour: 7, minute: 30)

        let reopened = AppStore(save: file, now: { clock.now }, calendar: cal)
        #expect(reopened.streak == 1)
        #expect(reopened.settings.reminderOn)
        #expect(reopened.settings.reminderHour == 7)
        #expect(reopened.settings.reminderMinute == 30)
    }
}

@MainActor
struct AppearanceTests {
    @Test func appearanceIsSavedAndASaveWithoutItFollowsTheSystem() throws {
        let file: SaveFile<AppSave> = Fixtures.tempSave("app")
        // A save written before the setting existed still loads, keeping its streak.
        try file.save(AppSave(reminderOn: true))
        let store = AppStore(save: file)
        #expect(store.settings.reminderOn)
        #expect(store.settings.colorScheme == nil)

        store.setAppearance(.dark)
        #expect(AppStore(save: file).settings.colorScheme == .dark)
        store.setAppearance(nil)
        #expect(AppStore(save: file).settings.colorScheme == nil)
        #expect(AppSave(appearance: "sepia").colorScheme == nil)
    }
}
