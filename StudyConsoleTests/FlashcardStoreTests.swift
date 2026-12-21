import Foundation
import Testing
@testable import StudyConsole

@MainActor
final class TestClock {
    var now = Fixtures.now
}

@MainActor
struct FlashcardStoreTests {
    let file: SaveFile<FlashcardSave> = Fixtures.tempSave("flashcards")
    let clock = TestClock()
    let cal = Fixtures.calendar

    func cards(_ n: Int) -> [Card] { (1...n).map { Fixtures.card("c\($0)") } }

    func store(_ n: Int = 25, onStudyAction: @escaping () -> Void = {}) -> FlashcardStore {
        let clock = clock
        return FlashcardStore(cards: cards(n), save: file, now: { clock.now }, calendar: cal, onStudyAction: onStudyAction)
    }

    func at(day: Int, hour: Int, minute: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 1, day: day, hour: hour, minute: minute))!
    }

    @Test func freshQueueHonoursNewLimit() {
        #expect(store().queue.count == 20)
    }

    @Test func queueBreakdownRespectsCapsAndIncludesRequeuedCards() throws {
        try file.save(FlashcardSave(states: ["c1": CardState(phase: .review), "c2": CardState(phase: .review)],
                                    limits: Limits(newPerDay: 2, reviewPerDay: 1)))
        let s = store()
        #expect(s.queueCounts == UnitCounts(due: 1, learning: 0, fresh: 2, total: 3))
        s.reveal()
        s.grade(.again)
        #expect(s.queueCounts == UnitCounts(due: 0, learning: 1, fresh: 2, total: 3))
        s.undo()
        #expect(s.queueCounts == UnitCounts(due: 1, learning: 0, fresh: 2, total: 3))
    }

    @Test func futureReviewIsAvailableAtLocalMidnightEvenAfterTimeZoneChange() throws {
        try file.save(FlashcardSave(states: ["c1": CardState(phase: .review, due: at(day: 18, hour: 7, minute: 0))]))
        let s = store(1)
        #expect(s.nextDue == at(day: 18, hour: 0, minute: 0))
    }

    @Test func gradeGoodRequeuesAndLogs() {
        var actions = 0
        let s = store { actions += 1 }
        let id = s.queue[0]
        s.reveal()
        s.grade(.good)
        #expect(s.state(of: id).phase == .learning)
        #expect(s.state(of: id).step == 1)
        #expect(s.queue.firstIndex(of: id) == 3)
        #expect(s.log[SRS.dayKey(clock.now, calendar: cal)]?.newDone == 1)
        #expect(actions == 1)
        #expect(s.undoNote == "Back in 10m")
        #expect(!s.revealed)
    }

    @Test func gradeIgnoredUntilRevealed() {
        let s = store()
        let queue = s.queue
        s.grade(.good)
        #expect(s.queue == queue)
        #expect(s.states.isEmpty)
        #expect(!s.canUndo)
    }

    @Test func undoRestores() {
        let s = store()
        let (queue, states, log) = (s.queue, s.states, s.log)
        s.reveal()
        s.grade(.easy)
        #expect(s.undoNote == "Due again in 4d")
        s.undo()
        #expect(s.queue == queue)
        #expect(s.states == states)
        #expect(s.log == log)
        #expect(!s.revealed)
        #expect(!s.canUndo)
    }

    @Test func filterOrLimitsDropUndo() {
        let s = store()
        s.reveal()
        s.grade(.good)
        s.setLimits(Limits(newPerDay: 5, reviewPerDay: 200))
        #expect(!s.canUndo)
        #expect(s.queue.count == 4, "5 new a day, 1 already seen; the learning card isn't due for 10 minutes")

        s.reveal()
        s.grade(.good)
        s.setFilter(DeckFilter(courses: ["COM6001"]))
        #expect(!s.canUndo)

        s.setLimits(Limits(newPerDay: -3, reviewPerDay: 100_000))
        #expect(s.limits == Limits(newPerDay: 0, reviewPerDay: 9999))
    }

    /// Review Focus: the app left open past midnight.
    @Test func midnightRollover() {
        clock.now = at(day: 15, hour: 23, minute: 50)
        let s = store()
        for _ in 0..<20 {
            s.reveal()
            s.grade(.easy)
        }
        #expect(s.queue.isEmpty)

        clock.now = at(day: 16, hour: 0, minute: 5)
        s.refill()
        #expect(s.queue.count == 5)
        #expect(Set(s.queue).isDisjoint(with: s.states.keys))
        #expect(s.log[SRS.dayKey(clock.now, calendar: cal)] == nil)
        #expect(s.counts.fresh == 5)
    }

    /// The app can stay open overnight, so yesterday's leftovers must not hold back today's cards.
    @Test func aQueueDealtOnAnEarlierDayIsDealtAgain() {
        let s = store() // 25 new cards, 20 a day
        for _ in 0..<19 {
            s.reveal()
            s.grade(.easy)
        }
        #expect(s.queue.count == 1)

        clock.now = at(day: 16, hour: 9, minute: 0)
        s.refill()
        #expect(s.queue.count == 6, "a new day deals the 6 cards never seen, under a fresh limit")
    }

    /// The screen can stay open past midnight: the first grade after it deals today's queue, so coming back
    /// to the screen doesn't deal again and drop the Undo for that grade.
    @Test func aGradeAfterMidnightDealsTodaysQueueAndKeepsUndo() {
        clock.now = at(day: 15, hour: 23, minute: 50)
        let s = store()
        clock.now = at(day: 16, hour: 0, minute: 5)
        s.reveal()
        s.grade(.easy)
        s.refill() // coming back to the screen
        #expect(s.canUndo)
    }

    /// A copied file with a repeated id must not crash the deck, and only the kept copy counts.
    @Test func aRepeatedCardIdIsDealtOnce() throws {
        try file.save(FlashcardSave(filter: DeckFilter(units: ["COM6001::Lecture_2"])))
        let s = FlashcardStore(cards: cards(2) + [Fixtures.card("c1", unit: "Lecture_2")], save: file,
                               now: { Fixtures.now }, calendar: cal)
        #expect(s.queue.sorted() == ["c1", "c2"])
        #expect(s.counts.total == 2)
        #expect(s.filter.isEmpty, "a unit only the dropped copy had is pruned from the saved filter")
    }

    /// Review Focus: a partial data copy must not erase scheduling history.
    @Test func orphanStatesSurvive() throws {
        let due = cal.startOfDay(for: clock.now)
        var states: [String: CardState] = [:]
        for i in 1...25 { states["c\(i)"] = CardState(phase: .review, interval: 3, reps: 2, due: due) }
        try file.save(FlashcardSave(states: states, shuffleSeed: 9))

        let partial = store(20)
        #expect(partial.counts.total == 20)
        #expect(partial.counts.due == 20)
        partial.reveal()
        partial.grade(.good)

        let full = store(25)
        for i in 21...25 { #expect(full.state(of: "c\(i)") == states["c\(i)"]) }
        #expect(full.counts.due == 24)
    }

    @Test func reselectingTheSameFilterKeepsUndo() {
        let s = store()
        s.reveal()
        s.grade(.good)
        s.setFilter(DeckFilter())
        #expect(s.canUndo, "tapping the filter that is already on must not rebuild the queue")
    }

    @Test func nextDueIsTomorrowWhenNewCardsWaitForTheLimit() {
        let s = store()
        s.setLimits(Limits(newPerDay: 1, reviewPerDay: 200))
        s.reveal()
        s.grade(.easy) // the day's one new card, now due in 4 days
        #expect(s.queue.isEmpty)
        #expect(s.nextDue == cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: clock.now)))
    }

    @Test func studyCountMatchesQueue() {
        let s = store()
        #expect(s.studyCount(at: clock.now) == s.queue.count)
        s.reveal()
        s.grade(.again)
        #expect(s.nextDue == clock.now.addingTimeInterval(60))
        #expect(s.studyCount(at: clock.now.addingTimeInterval(60)) == 20,
                "19 new cards left today, plus the learning card once its step has elapsed")
    }

    @Test func nextDueHandlesMoreThanTenSameDayCandidatesAndExactSinglePass() throws {
        // 15 review cards due later today (e.g. after a timezone shift), today's review cap maxed out.
        var states: [String: CardState] = [:]
        for i in 1...15 {
            states["c\(i)"] = CardState(phase: .review, interval: 2, reps: 2,
                                        due: clock.now.addingTimeInterval(TimeInterval(i * 60)))
        }
        let todayKey = SRS.dayKey(clock.now, calendar: cal)
        try file.save(FlashcardSave(states: states, log: [todayKey: DayLog(newDone: 0, reviewsDone: 200)],
                                    limits: Limits(newPerDay: 0, reviewPerDay: 200), shuffleSeed: 1))
        let s = store(15)
        #expect(s.queue.isEmpty)
        let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: clock.now))!
        #expect(s.nextDue == tomorrow, "must still find tomorrow despite >10 earlier timestamps today")
    }

    @Test func undoRollsBackStudyActionAndUnitSummariesCountAccurately() {
        var actions = 0
        let s = FlashcardStore(cards: [Fixtures.card("a1", unit: "Lecture_1"), Fixtures.card("b1", unit: "Lecture_2")],
                               save: file, now: { [clock] in clock.now }, calendar: cal,
                               onStudyAction: { actions += 1 },
                               onUndoStudyAction: { _ in actions -= 1 })
        s.reveal()
        s.grade(.easy)
        #expect(actions == 1)
        s.undo()
        #expect(actions == 0)

        let summaries = s.unitSummaries(at: clock.now)
        #expect(summaries["COM6001::Lecture_1"] == UnitCounts(due: 0, learning: 0, fresh: 1, total: 1))
        #expect(summaries["COM6001::Lecture_2"] == UnitCounts(due: 0, learning: 0, fresh: 1, total: 1))
    }

    @Test func bookmarkedOnlyFiltersFlashcards() {
        let saved: Set<String> = ["c2", "c4"]
        let s = FlashcardStore(cards: cards(5), save: file, now: { [clock] in clock.now }, calendar: cal,
                               isBookmarked: { saved.contains($0) })
        #expect(s.bookmarkedCount == 2)
        s.setBookmarkedOnly(true)
        #expect(Set(s.queue) == saved)
    }

    @Test func aCardUnbookmarkedMidDeckLeavesABookmarkedOnlyQueue() {
        var saved: Set<String> = ["c2", "c4"]
        let s = FlashcardStore(cards: cards(5), save: file, now: { [clock] in clock.now }, calendar: cal,
                               isBookmarked: { saved.contains($0) })
        s.setBookmarkedOnly(true)
        let first = s.queue[0]
        saved.remove(first)
        s.reveal()
        s.refill() // a card turned over stays until graded
        #expect(s.queue.first == first)
        s.grade(.again) // Again would bring it back; unbookmarked, it goes
        #expect(!s.queue.contains(first))
        #expect(!s.queue.isEmpty)
    }

    @Test func undoAfterMidnightTakesBackTheActionOnTheDayItWasGraded() {
        var undoneAt: Date?
        clock.now = at(day: 15, hour: 23, minute: 59)
        let s = FlashcardStore(cards: cards(5), save: file, now: { [clock] in clock.now }, calendar: cal,
                               onUndoStudyAction: { undoneAt = $0 })
        s.reveal()
        s.grade(.again) // still learning, so the queue stays and Undo survives midnight
        clock.now = at(day: 16, hour: 0, minute: 1)
        s.undo()
        #expect(undoneAt == at(day: 15, hour: 23, minute: 59))
    }

    @MainActor @Test func reloadingFromItsOwnSnapshotDropsAStaleUndo() {
        // A restore replaces the activity log Undo would take a study action back from.
        let s = store()
        s.reveal()
        s.grade(.good)
        #expect(s.canUndo)
        s.restore(s.snapshot())
        #expect(!s.canUndo)
    }
}
