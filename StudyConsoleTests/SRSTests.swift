import Foundation
import Testing
@testable import StudyConsole

/// A port of the web app's lib/srs.test.ts, same names and assertions.
/// Fuzz seed 0 throughout unless a test says otherwise: the tests assert exact intervals.
struct SRSTests {
    let now = Fixtures.now
    let cal = Fixtures.calendar

    func grade(_ s: CardState, _ g: Grade, at: Date? = nil) -> CardState {
        SRS.schedule(s, g, now: at ?? now, calendar: cal)
    }
    func run(_ grades: [Grade]) -> CardState { grades.reduce(CardState()) { grade($0, $1) } }
    /// Local midnight `n` days from today.
    func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: cal.startOfDay(for: now))! }
    func minutes(_ m: Int) -> Date { now.addingTimeInterval(TimeInterval(m * 60)) }
    func queue(_ deck: [Card], _ states: [String: CardState], newPerDay: Int, reviewPerDay: Int,
               newDone: Int = 0, seed: UInt32 = 0, at: Date? = nil) -> [String] {
        SRS.buildQueue(deck, states, QueueOptions(newPerDay: newPerDay, reviewPerDay: reviewPerDay, newDone: newDone,
                                                  reviewsDone: 0, shuffleSeed: seed), now: at ?? now, calendar: cal)
    }

    @Test("a new card walks the learning steps before reaching the day scale")
    func newCardWalksTheSteps() {
        let s0 = CardState()
        #expect(s0.phase == .new)

        let s1 = grade(s0, .good)
        #expect(s1.phase == .learning)
        #expect(s1.step == 1)
        #expect(s1.due == minutes(SRS.learningSteps[1]))

        let s2 = grade(s1, .good)
        #expect(s2.phase == .review)
        #expect(s2.interval == SRS.graduatingInterval)
        #expect(s2.due == day(SRS.graduatingInterval)) // the start of the target day, not 24h from now
    }

    @Test("Easy on a new card skips the learning steps entirely")
    func easyOnNewCard() {
        let s = grade(CardState(), .easy)
        #expect(s.phase == .review)
        #expect(s.interval == SRS.easyInterval)
    }

    @Test("Again restarts the learning steps; Hard repeats the current one")
    func againAndHardInLearning() {
        let atStep1 = run([.good])
        #expect(atStep1.step == 1)

        let again = grade(atStep1, .again)
        #expect(again.phase == .learning)
        #expect(again.step == 0)
        #expect(again.due == minutes(SRS.learningSteps[0]))

        let hard = grade(atStep1, .hard)
        #expect(hard.step == 1, "Hard holds the step rather than advancing")
        #expect(hard.due == minutes(SRS.learningSteps[1]))
    }

    @Test("review intervals compound by the ease factor")
    func intervalsCompound() {
        let graduated = run([.good, .good])
        #expect(graduated.interval == 1)
        #expect(graduated.ease == 2.5)

        let r1 = grade(graduated, .good)
        #expect(r1.interval == 3)
        #expect(r1.ease == 2.5, "Good leaves ease alone")
        let r2 = grade(r1, .good)
        #expect(r2.interval == 8)
        let r3 = grade(r2, .good)
        #expect(r3.interval == 20)
    }

    @Test("Hard and Easy bend the interval and the ease in opposite directions")
    func hardAndEasyBend() {
        let base = CardState(phase: .review, interval: 10, reps: 3)
        let hard = grade(base, .hard)
        #expect(hard.interval == 12)
        #expect(hard.ease == 2.35)
        let easy = grade(base, .easy)
        #expect(easy.interval == 33)
        #expect(easy.ease == 2.65)
    }

    @Test("a Hard answer on a 1-day interval still moves forward")
    func hardOnOneDayMovesForward() {
        #expect(grade(CardState(phase: .review, interval: 1), .hard).interval == 2)
    }

    @Test("Again on a review lapses it into relearning and resets the interval")
    func againOnReviewLapses() {
        let base = CardState(phase: .review, ease: 2.5, interval: 40, reps: 8)
        let lapsed = grade(base, .again)
        #expect(lapsed.phase == .relearning)
        #expect(lapsed.lapses == 1)
        #expect(lapsed.ease == 2.3, "a lapse costs 0.20 of ease")
        #expect(lapsed.interval == 1, "the old 40-day spacing is not restored on graduation")
        #expect(lapsed.due == minutes(SRS.relearnSteps[0]))

        let back = grade(lapsed, .good)
        #expect(back.phase == .review)
        #expect(back.interval == 1)
    }

    @Test("a saved state is coerced into the web's ranges, so no stored number can overflow the arithmetic")
    func sanitizedMatchesTheWebRanges() {
        let s = CardState(phase: .review, step: 99, ease: 1e300, reps: .max, lapses: .max).sanitized()
        #expect(s.step == 16)
        #expect(s.ease == 5)
        #expect(s.reps == 1_000_000)
        #expect(s.lapses == 1_000_000)
    }

    @Test("ease never falls below the floor")
    func easeFloor() {
        var s = CardState(phase: .review, ease: SRS.minEase, interval: 5)
        for _ in 0..<5 { s = grade(s, .hard) }
        #expect(s.ease == SRS.minEase)
    }

    @Test("previewIntervals says exactly what each button will do")
    func previewMatchesSchedule() {
        let s = run([.good, .good])
        let preview = SRS.previewIntervals(s, now: now, calendar: cal)
        for g in Grade.allCases {
            #expect(preview[g] == SRS.formatInterval(grade(s, g), now: now), "grade \(g)")
        }
        #expect(preview[.again] == "10m", "Again drops it to the relearning step")
        #expect(preview[.hard] == "2d")
    }

    @Test("formatInterval switches units as the spacing grows")
    func formatIntervalUnits() {
        #expect(SRS.formatInterval(CardState(phase: .review, interval: 6), now: now) == "6d")
        #expect(SRS.formatInterval(CardState(phase: .review, interval: 45), now: now) == "1.5mo")
        #expect(SRS.formatInterval(CardState(phase: .review, interval: 730), now: now) == "2.0y")
        #expect(SRS.formatInterval(CardState(phase: .learning, due: now.addingTimeInterval(30)), now: now) == "<1m")
    }

    @Test("isDue is day-granular for reviews and minute-precise for learning")
    func isDueGranularity() {
        let laterToday = CardState(phase: .review, interval: 1, due: now.addingTimeInterval(6 * 3600))
        #expect(SRS.isDue(laterToday, now: now, calendar: cal), "a review landing today is due today")

        let tomorrow = CardState(phase: .review, interval: 1, due: day(1))
        #expect(!SRS.isDue(tomorrow, now: now, calendar: cal))
        #expect(SRS.isDue(tomorrow, now: cal.date(byAdding: .day, value: 1, to: now)!, calendar: cal))

        let step = CardState(phase: .learning, due: minutes(10))
        #expect(!SRS.isDue(step, now: now, calendar: cal), "a learning step must actually elapse")
        #expect(SRS.isDue(step, now: minutes(10), calendar: cal))
    }

    @Test("buildQueue respects the daily limits and counts what is already done")
    func queueLimits() {
        let deck = (0..<50).map { Fixtures.card("c\($0)") }
        #expect(queue(deck, [:], newPerDay: 5, reviewPerDay: 200).count == 5)
        #expect(queue(deck, [:], newPerDay: 5, reviewPerDay: 200, newDone: 3).count == 2,
                "re-opening mid-day resumes rather than restarting")
        #expect(queue(deck, [:], newPerDay: 5, reviewPerDay: 200, newDone: 9).count == 0,
                "an over-run limit clamps to zero rather than going negative")
    }

    @Test("buildQueue puts elapsed learning steps first and never repeats a card")
    func queueLearningFirst() {
        let deck = ["new1", "due1", "learn1", "later"].map { Fixtures.card($0) }
        let states: [String: CardState] = [
            "due1": CardState(phase: .review, interval: 3, due: day(0)),
            "learn1": CardState(phase: .learning, step: 1, due: minutes(-1)),
            "later": CardState(phase: .review, interval: 9, due: day(5)),
        ]
        let q = queue(deck, states, newPerDay: 20, reviewPerDay: 200)
        #expect(q.first == "learn1", "time-sensitive steps lead")
        #expect(!q.contains("later"), "a card due next week is not in today's queue")
        #expect(Set(q).count == q.count, "no card appears twice")
        #expect(q.sorted() == ["due1", "learn1", "new1"])
    }

    @Test("buildQueue mixes new cards through the reviews instead of queueing them last")
    func queueMixesNewCards() {
        let deck = (0..<6).map { Fixtures.card("r\($0)") } + (0..<3).map { Fixtures.card("n\($0)") }
        var states: [String: CardState] = [:]
        for i in 0..<6 { states["r\(i)"] = CardState(phase: .review, interval: 4, due: day(0)) }
        let q = queue(deck, states, newPerDay: 20, reviewPerDay: 200)
        #expect(q.count == 9)
        let firstNew = q.firstIndex { $0.hasPrefix("n") } ?? q.count
        #expect(firstNew < 6, "a new card should appear early, got index \(firstNew)")
    }

    @Test("countCards splits the deck the way the deck panel reports it")
    func countsSplitTheDeck() {
        let deck = ["a", "b", "c", "d"].map { Fixtures.card($0) }
        let states: [String: CardState] = [
            "b": CardState(phase: .review, interval: 30, due: day(0)),
            "c": CardState(phase: .relearning, due: minutes(1)),
            "d": CardState(phase: .review, interval: 5, due: day(9)),
        ]
        let counts = SRS.counts(deck, states, now: now, calendar: cal)
        #expect(counts.total == 4)
        #expect(counts.fresh == 1)
        #expect(counts.learning == 1)
        #expect(counts.due == 1, "only b lands today")
        #expect(counts.mature == 1, "30 days is mature, 5 is not")
    }

    @Test("requeue puts a learning card back a few cards later, never next")
    func requeueGap() {
        #expect(SRS.requeue(["a", "b", "c", "d", "e"], "a", gap: 3) == ["b", "c", "d", "a", "e"])
        #expect(SRS.requeue(["a", "b"], "a", gap: 3) == ["b", "a"])
        #expect(SRS.requeue(["a"], "a", gap: 3) == ["a"])
    }

    @Test("dayKey buckets on local midnight")
    func dayKeyMidnight() {
        let late = cal.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 23, minute: 59, second: 59))!
        let early = cal.date(from: DateComponents(year: 2026, month: 1, day: 16, hour: 0, minute: 0, second: 1))!
        #expect(SRS.dayKey(late, calendar: cal) == "2026-01-15")
        #expect(SRS.dayKey(early, calendar: cal) == "2026-01-16")
    }

    @Test("the graduating interval is never fuzzed — the Easy button promises exactly 4 days")
    func graduationNeverFuzzed() {
        for seed: UInt32 in [1, 99, 12345, 0xbeef] {
            #expect(SRS.schedule(CardState(), .easy, now: now, fuzzSeed: seed, calendar: cal).interval == SRS.easyInterval)
            #expect(run([.good]).step == 1)
            #expect(SRS.schedule(run([.good]), .good, now: now, fuzzSeed: seed, calendar: cal).interval
                    == SRS.graduatingInterval)
        }
    }

    @Test("fuzz is deterministic per card and keeps intervals sane")
    func fuzzDeterministic() {
        let base = CardState(phase: .review, ease: 2.5, interval: 30)
        let a1 = SRS.schedule(base, .good, now: now, fuzzSeed: 12345, calendar: cal)
        let a2 = SRS.schedule(base, .good, now: now, fuzzSeed: 12345, calendar: cal)
        #expect(a1.interval == a2.interval, "the same card fuzzes the same way every time")
        let unfuzzed = grade(base, .good).interval
        #expect(abs(a1.interval - unfuzzed) <= max(1, Int((Double(unfuzzed) * 0.05).rounded())))
    }

    @Test("buildQueue shuffle reorders new cards and reviews, deterministically per seed")
    func shuffleDeterministic() {
        let deck = (0..<30).map { Fixtures.card("n\($0)") } + (0..<30).map { Fixtures.card("r\($0)") }
        var states: [String: CardState] = [:]
        for i in 0..<30 { states["r\(i)"] = CardState(phase: .review, interval: 3, due: day(-i)) }
        let plain = queue(deck, states, newPerDay: 30, reviewPerDay: 200)
        let a = queue(deck, states, newPerDay: 30, reviewPerDay: 200, seed: 7)
        let b = queue(deck, states, newPerDay: 30, reviewPerDay: 200, seed: 7)
        let c = queue(deck, states, newPerDay: 30, reviewPerDay: 200, seed: 8)
        #expect(a.sorted() == plain.sorted(), "same cards, different order")
        #expect(a != plain)
        #expect(a == b, "a seed is reproducible")
        #expect(a != c, "a new seed is a new order")
    }

    @Test("buildQueue shuffle keeps learning first and the review cap on the most overdue")
    func shuffleKeepsLearningFirst() {
        let deck = [Fixtures.card("learn1")] + (0..<10).map { Fixtures.card("r\($0)") }
        var states: [String: CardState] = ["learn1": CardState(phase: .learning, step: 1, due: minutes(-1))]
        for i in 0..<10 { states["r\(i)"] = CardState(phase: .review, interval: 3, due: day(-(10 - i))) }
        let q = queue(deck, states, newPerDay: 0, reviewPerDay: 4, seed: 3)
        #expect(q.first == "learn1")
        #expect(q.dropFirst().sorted() == ["r0", "r1", "r2", "r3"])
    }

    @Test("buildQueue shuffle picks the same new cards across a day boundary")
    func shuffleStableAcrossDays() {
        let deck = (0..<40).map { Fixtures.card("n\($0)") }
        let day1 = queue(deck, [:], newPerDay: 10, reviewPerDay: 0, seed: 5)
        let day2 = queue(deck, [:], newPerDay: 10, reviewPerDay: 0, seed: 5,
                         at: cal.date(byAdding: .day, value: 1, to: now)!)
        #expect(day1 == day2, "an unstudied card is not swapped out just because a day passed")
    }

    // Beyond the web tests.

    @Test func reviewFuzzMatchesTheWeb() {
        let s = CardState(phase: .review, ease: 2.5, interval: 50, reps: 5)
        #expect(SRS.schedule(s, .good, now: now, fuzzSeed: Hash.seedFrom("3005ce1d4521"), calendar: cal).interval == 124)
        #expect(grade(s, .good).interval == 125)
    }

    @Test func sanitizedClampsIntoRange() {
        let s = CardState(phase: .review, step: -2, ease: 0.5, interval: 9999, reps: -1, lapses: -3).sanitized()
        #expect(s == CardState(phase: .review, step: 0, ease: SRS.minEase, interval: SRS.maxInterval, reps: 0, lapses: 0))
    }
}
