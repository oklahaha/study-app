import Foundation

// SM-2 spaced repetition as Anki implements it: a line-by-line port of the web app's lib/srs.ts.
// Pure, with `now` and the calendar passed in.

nonisolated enum Grade: Int, CaseIterable, Codable, Sendable {
    case again = 1, hard, good, easy

    var label: String {
        switch self {
        case .again: "Again"
        case .hard: "Hard"
        case .good: "Good"
        case .easy: "Easy"
        }
    }
}

/// "new" was never seen; "learning" climbs the minute steps; "review" is on the day scale;
/// "relearning" climbs back after a lapse.
nonisolated enum Phase: String, Codable, Sendable {
    case new, learning, review, relearning
}

nonisolated struct CardState: Codable, Equatable, Sendable {
    var phase: Phase = .new
    var step = 0
    var ease = SRS.startingEase
    var interval = 0 // days, once in review
    var reps = 0
    var lapses = 0
    var due = Date(timeIntervalSince1970: 0)

    /// Stored values coerced into the ranges the web's load() uses, so no saved number can overflow.
    func sanitized() -> CardState {
        var s = self
        s.step = min(16, max(0, step))
        s.ease = min(5, max(SRS.minEase, ease))
        s.interval = min(SRS.maxInterval, max(0, interval))
        s.reps = min(1_000_000, max(0, reps))
        s.lapses = min(1_000_000, max(0, lapses))
        return s
    }
}

nonisolated struct DayLog: Codable, Equatable, Sendable {
    var newDone = 0
    var reviewsDone = 0
}

nonisolated struct Limits: Codable, Equatable, Sendable {
    var newPerDay = 20
    var reviewPerDay = 200
}

nonisolated struct QueueOptions: Sendable {
    var newPerDay: Int
    var reviewPerDay: Int
    var newDone: Int
    var reviewsDone: Int
    /// Non-zero shuffles new cards (keyed by id and seed, so the same cards come day after day)
    /// and the order today's reviews are dealt in. Learning steps stay in due order.
    var shuffleSeed: UInt32 = 0
}

nonisolated struct Counts: Equatable, Sendable {
    var total = 0
    var fresh = 0
    var learning = 0
    var due = 0
    var mature = 0
}

nonisolated enum SRS {
    static let learningSteps = [1, 10] // minutes
    static let relearnSteps = [10] // minutes
    static let graduatingInterval = 1 // days
    static let easyInterval = 4 // days, Easy on a new card
    static let startingEase = 2.5
    static let minEase = 1.3
    static let hardMult = 1.2
    static let easyBonus = 1.3
    static let lapseMult = 0.0
    static let maxInterval = 3650
    static let matureInterval = 21
    static let learnAheadGap = 3

    private static func easeDelta(_ g: Grade) -> Double {
        switch g {
        case .again: -0.2
        case .hard: -0.15
        case .good: 0
        case .easy: 0.15
        }
    }

    /// The card's next state. `fuzzSeed` comes from the card id (`Hash.seedFrom`); 0 disables fuzz.
    static func schedule(_ state: CardState, _ grade: Grade, now: Date, fuzzSeed: UInt32 = 0,
                         calendar: Calendar = .current) -> CardState {
        var next = state
        next.reps = state.reps + 1
        let seed = fuzzSeed == 0 ? 0 : fuzzSeed ^ (UInt32(truncatingIfNeeded: state.reps + 1) &* 2654435761)

        if state.phase == .review {
            if grade == .again {
                // Lapse: ease drops, back to the relearning steps, interval reset to the floor.
                next.phase = .relearning
                next.step = 0
                next.ease = clampEase(state.ease + easeDelta(.again))
                next.interval = clampInterval(max(1, Double(state.interval) * lapseMult))
                next.lapses = state.lapses + 1
                next.due = now.addingTimeInterval(minutes(relearnSteps[0]))
                return next
            }
            next.ease = clampEase(state.ease + easeDelta(grade))
            let i = Double(state.interval)
            let base = switch grade {
            case .hard: i * hardMult
            case .good: i * state.ease
            default: i * state.ease * easyBonus
            }
            // Always move forward by at least a day, or a 1-day interval graded Hard would never grow.
            let interval = clampInterval(Double(applyFuzz(max(state.interval + 1, Int(base.rounded())), seed: seed)))
            next.interval = interval
            next.due = dueInDays(now, interval, calendar)
            return next
        }

        let relearning = state.phase == .relearning
        let steps = relearning ? relearnSteps : learningSteps
        let phase: Phase = relearning ? .relearning : .learning

        switch grade {
        case .again:
            next.phase = phase
            next.step = 0
            next.due = now.addingTimeInterval(minutes(steps[0]))
        case .easy:
            // On a relearning card Easy restores the post-lapse interval, not the old one.
            return graduate(next, now, relearning ? max(1, state.interval) : easyInterval, calendar)
        case .hard:
            let step = min(state.step, steps.count - 1)
            next.phase = phase
            next.step = step
            next.due = now.addingTimeInterval(minutes(steps[step]))
        case .good:
            let step = state.step + 1
            if step >= steps.count {
                return graduate(next, now, relearning ? max(1, state.interval) : graduatingInterval, calendar)
            }
            next.phase = phase
            next.step = step
            next.due = now.addingTimeInterval(minutes(steps[step]))
        }
        return next
    }

    /// Anki's vocabulary: "<1m", "10m", "3d", "2.1mo", "1.5y".
    static func formatInterval(_ state: CardState, now: Date) -> String {
        if state.phase == .review {
            let d = state.interval
            if d < 30 { return "\(d)d" }
            if d < 365 { return String(format: "%.1fmo", Double(d) / 30) }
            return String(format: "%.1fy", Double(d) / 365)
        }
        // Compare before rounding: 30 seconds reads "<1m", not a minute it has not earned.
        let mins = max(0, state.due.timeIntervalSince(now) / 60)
        if mins < 1 { return "<1m" }
        let m = Int(mins.rounded())
        if m < 60 { return "\(m)m" }
        return "\(Int((Double(m) / 60).rounded()))h"
    }

    /// The scheduler run once per button, so a label can never disagree with the tap.
    static func previewIntervals(_ state: CardState, now: Date, fuzzSeed: UInt32 = 0,
                                 calendar: Calendar = .current) -> [Grade: String] {
        Dictionary(uniqueKeysWithValues: Grade.allCases.map {
            ($0, formatInterval(schedule(state, $0, now: now, fuzzSeed: fuzzSeed, calendar: calendar), now: now))
        })
    }

    /// Reviews are day-granular (due today means due); learning steps must actually elapse.
    static func isDue(_ state: CardState, now: Date, calendar: Calendar = .current) -> Bool {
        switch state.phase {
        case .new: true
        case .review: state.due < dueInDays(now, 1, calendar)
        case .learning, .relearning: state.due <= now
        }
    }

    static func isMature(_ state: CardState) -> Bool {
        state.phase == .review && state.interval >= matureInterval
    }

    static func counts(_ deck: [Card], _ states: [String: CardState], now: Date,
                       calendar: Calendar = .current) -> Counts {
        var c = Counts(total: deck.count)
        for card in deck {
            guard let s = states[card.id], s.phase != .new else {
                c.fresh += 1
                continue
            }
            if s.phase == .review {
                if isDue(s, now: now, calendar: calendar) { c.due += 1 }
                if isMature(s) { c.mature += 1 }
            } else {
                c.learning += 1
            }
        }
        return c
    }

    /// Elapsed learning steps first, then today's reviews with new cards mixed evenly through them.
    /// Daily limits count what was already done today, so reopening mid-day resumes.
    static func buildQueue(_ deck: [Card], _ states: [String: CardState], _ o: QueueOptions, now: Date,
                           calendar: Calendar = .current) -> [String] {
        var learning: [String] = []
        var reviews: [String] = []
        var fresh: [String] = []
        for card in deck {
            guard let s = states[card.id], s.phase != .new else {
                fresh.append(card.id)
                continue
            }
            if isDue(s, now: now, calendar: calendar) {
                if s.phase == .review { reviews.append(card.id) } else { learning.append(card.id) }
            }
        }
        // Swift's sort is stable, like JS's.
        learning.sort { states[$0]!.due < states[$1]!.due }
        reviews.sort { states[$0]!.due < states[$1]!.due }

        let seed = o.shuffleSeed
        func bySeed(_ ids: inout [String]) {
            let key = Dictionary(uniqueKeysWithValues: ids.map { ($0, Hash.seedFrom($0, salt: seed)) })
            ids.sort { key[$0]! != key[$1]! ? key[$0]! < key[$1]! : $0 < $1 }
        }
        if seed != 0 { bySeed(&fresh) }

        // The cap takes the most overdue reviews; only the order they are dealt in is shuffled.
        var dueReviews = Array(reviews.prefix(max(0, o.reviewPerDay - o.reviewsDone)))
        if seed != 0 { bySeed(&dueReviews) }
        let newCards = Array(fresh.prefix(max(0, o.newPerDay - o.newDone)))

        if newCards.isEmpty { return learning + dueReviews }
        if dueReviews.isEmpty { return learning + newCards }

        var mixed: [String] = []
        let stride = Double(dueReviews.count) / Double(newCards.count)
        var taken = 0
        for (i, id) in dueReviews.enumerated() {
            mixed.append(id)
            while taken < newCards.count && Double(taken + 1) * stride <= Double(i + 1) {
                mixed.append(newCards[taken])
                taken += 1
            }
        }
        mixed += newCards[taken...]
        return learning + mixed
    }

    /// A card still in learning comes back a few cards later, never next.
    static func requeue(_ queue: [String], _ id: String, gap: Int = learnAheadGap) -> [String] {
        var rest = queue.filter { $0 != id }
        rest.insert(id, at: min(gap, rest.count))
        return rest
    }

    /// The local-midnight day bucket for the daily counters: "2026-01-15".
    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    // MARK: - Helpers

    private static func minutes(_ m: Int) -> TimeInterval { TimeInterval(m * 60) }

    private static func clampEase(_ e: Double) -> Double { max(minEase, (e * 100).rounded() / 100) }

    private static func clampInterval(_ i: Double) -> Int { min(maxInterval, max(1, Int(i.rounded()))) }

    /// Reviews land on local midnight `days` days from today.
    private static func dueInDays(_ now: Date, _ days: Int, _ calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: now))!
    }

    /// Leaving the learning steps. Never fuzzed: Easy promises exactly 4 days.
    private static func graduate(_ state: CardState, _ now: Date, _ days: Int, _ calendar: Calendar) -> CardState {
        var s = state
        s.phase = .review
        s.step = 0
        s.interval = clampInterval(Double(days))
        s.due = dueInDays(now, s.interval, calendar)
        return s
    }

    private static func fuzzRange(_ interval: Int) -> Int {
        if interval < 3 { return 0 }
        if interval < 7 { return 1 }
        if interval < 21 { return max(1, Int((Double(interval) * 0.15).rounded())) }
        return max(1, Int((Double(interval) * 0.05).rounded()))
    }

    /// Seeded off the card id, so the same card always fuzzes the same way.
    private static func applyFuzz(_ interval: Int, seed: UInt32) -> Int {
        let r = fuzzRange(interval)
        if r == 0 || seed == 0 { return interval }
        let s = seed &* 1664525 &+ 1013904223
        return max(1, interval + Int(s % UInt32(2 * r + 1)) - r)
    }
}
