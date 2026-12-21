import Foundation
import Testing
@testable import StudyConsole

struct ReminderTests {
    let cal = Fixtures.calendar

    func at(dayOffset: Int, hour: Int, minute: Int = 0) -> Date {
        let day = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: Fixtures.now))!
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    @Test func plansFourteenDaysStartingToday() {
        let plan = Reminder.plan(from: at(dayOffset: 0, hour: 10), hour: 19, minute: 0, calendar: cal) { _ in 3 }
        #expect(plan.count == 14)
        #expect(plan.first == ReminderPlanItem(fireDate: at(dayOffset: 0, hour: 19), count: 3))
        #expect(plan.last?.fireDate == at(dayOffset: 13, hour: 19))
    }

    @Test func startsTomorrowOnceTodaysTimeHasPassed() {
        let plan = Reminder.plan(from: at(dayOffset: 0, hour: 20), hour: 19, minute: 0, calendar: cal) { _ in 3 }
        #expect(plan.first?.fireDate == at(dayOffset: 1, hour: 19))
    }

    @Test func skipsDaysWithNothingToStudy() {
        let plan = Reminder.plan(from: at(dayOffset: 0, hour: 10), hour: 19, minute: 0, calendar: cal) {
            $0 < at(dayOffset: 5, hour: 0) ? 0 : 2
        }
        #expect(plan.count == 9)
        #expect(plan.first?.fireDate == at(dayOffset: 5, hour: 19))
    }

    @MainActor @Test func reminderPlanWaitsForTheDeckAndClearsWhenOff() {
        let on = AppSave(reminderOn: true)
        #expect(Library.reminderPlan(on, .loading, now: Fixtures.now) == nil, "a deck still loading leaves pending reminders alone")
        #expect(Library.reminderPlan(AppSave(reminderOn: false), .loading, now: Fixtures.now) == [])
        let store = FlashcardStore(cards: [Fixtures.card("c1")], save: Fixtures.tempSave("cards"), now: { Fixtures.now })
        #expect(Library.reminderPlan(on, .ready(store), now: Fixtures.now)?.isEmpty == false)
    }

    @Test func invalidSavedReminderTimeIsClampedOnLoad() throws {
        let saved = AppSave(reminderOn: true, reminderHour: 24, reminderMinute: -1)
        let loaded = try JSONDecoder().decode(AppSave.self, from: JSONEncoder().encode(saved))
        #expect(loaded.reminderHour == 23)
        #expect(loaded.reminderMinute == 0)
    }

    @Test func bodyCountsFlashcards() {
        #expect(Reminder.body(1) == "1 flashcard to study")
        #expect(Reminder.body(12) == "12 flashcards to study")
    }
}
