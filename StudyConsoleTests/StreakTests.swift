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

    @Test func longestStreakUndoAndLastDays() {
        var activity = log(daysAgo: [0, 1, 5, 6, 7, 8])
        #expect(Streak.current(activity, now: now, calendar: cal) == 2)
        #expect(Streak.longest(activity, calendar: cal) == 4)

        activity.undo(now, calendar: cal)
        #expect(activity.days[SRS.dayKey(now, calendar: cal)] == nil)
        #expect(Streak.current(activity, now: now, calendar: cal) == 1)

        let week = Streak.lastDays(activity, count: 7, now: now, calendar: cal)
        #expect(week.count == 7)
        #expect(week.last?.key == SRS.dayKey(now, calendar: cal))
    }

    @MainActor @Test func bookmarksAndReadingStatePersistAndDecodeLegacySaves() throws {
        let file: SaveFile<AppSave> = Fixtures.tempSave("app-legacy")
        let legacyJSON = #"{"version":1,"reminderOn":true,"reminderHour":18,"reminderMinute":30,"activity":{"days":{}}}"#
        try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(legacyJSON.utf8).write(to: file.url)

        let store = AppStore(save: file)
        #expect(store.settings.reminderOn)
        #expect(store.settings.noteFontScale == 1.0)

        store.toggleBookmark(.pmle, key: "42")
        store.recordNoteOpened("COM6001-w3")
        store.saveNoteScroll("COM6001-w3", offset: 340)
        store.setNoteFontScale(1.15)

        let reopened = AppStore(save: file)
        #expect(reopened.isBookmarked(.pmle, key: "42"))
        #expect(reopened.isNoteRead("COM6001-w3"))
        #expect(reopened.settings.lastOpenedNote == "COM6001-w3")
        #expect(reopened.noteScrollOffset(for: "COM6001-w3") == 340)
        #expect(reopened.settings.noteFontScale == 1.15)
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

    @Test func textSizeIsSavedAndASaveWithoutItFollowsTheSystem() throws {
        let file: SaveFile<AppSave> = Fixtures.tempSave("app")
        try file.save(AppSave())
        let store = AppStore(save: file)
        #expect(store.settings.dynamicTypeSize == nil)

        store.setTextSize(.accessibility2)
        #expect(AppStore(save: file).settings.dynamicTypeSize == .accessibility2)
        store.setTextSize(nil)
        #expect(AppStore(save: file).settings.dynamicTypeSize == nil)

        // An out-of-range value from a damaged or edited backup is pulled into range.
        for (stored, expected) in [(99, DynamicTypeSize.accessibility5), (-1, .xSmall)] {
            var save = AppSave()
            save.textSize = stored
            let decoded = try JSONDecoder().decode(AppSave.self, from: JSONEncoder().encode(save))
            #expect(decoded.dynamicTypeSize == expected)
        }
    }
}
