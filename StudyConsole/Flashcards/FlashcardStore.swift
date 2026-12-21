import Foundation
import Observation

/// The flashcards' saved state. Card states are kept for ids missing from the current deck.
nonisolated struct FlashcardSave: Codable, Equatable, Sendable {
    var version = 1
    var states: [String: CardState] = [:]
    var log: [String: DayLog] = [:] // "yyyy-MM-dd" -> what was done that day
    var limits = Limits()
    var filter = DeckFilter()
    var shuffleSeed: UInt32 = 0
    var bookmarkedOnly = false

    init(version: Int = 1, states: [String: CardState] = [:], log: [String: DayLog] = [:],
         limits: Limits = Limits(), filter: DeckFilter = DeckFilter(), shuffleSeed: UInt32 = 0,
         bookmarkedOnly: Bool = false) {
        self.version = version
        self.states = states
        self.log = log
        self.limits = limits
        self.filter = filter
        self.shuffleSeed = shuffleSeed
        self.bookmarkedOnly = bookmarkedOnly
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        states = try c.decodeIfPresent([String: CardState].self, forKey: .states) ?? [:]
        log = try c.decodeIfPresent([String: DayLog].self, forKey: .log) ?? [:]
        limits = try c.decodeIfPresent(Limits.self, forKey: .limits) ?? Limits()
        filter = try c.decodeIfPresent(DeckFilter.self, forKey: .filter) ?? DeckFilter()
        shuffleSeed = try c.decodeIfPresent(UInt32.self, forKey: .shuffleSeed) ?? 0
        bookmarkedOnly = try c.decodeIfPresent(Bool.self, forKey: .bookmarkedOnly) ?? false
    }
}

nonisolated struct UnitCounts: Equatable, Sendable {
    var due = 0
    var learning = 0
    var fresh = 0
    var total = 0
}

/// The flashcard session: the web's FlashcardApp controller, plus bookmarks and precomputed unit metadata.
/// Every change saves.
@MainActor @Observable final class FlashcardStore {
    let cards: [Card]
    let courses: [String]
    let units: [DeckUnit]
    let unitLabels: [String: String]

    private(set) var queue: [String] = []
    private(set) var revealed = false
    private(set) var filter: DeckFilter
    private(set) var bookmarkedOnly: Bool
    private(set) var limits: Limits
    private(set) var states: [String: CardState]
    private(set) var log: [String: DayLog]

    private var shuffleSeed: UInt32
    private var queueDay = "" // the day the queue was dealt
    private var undoSnapshot: (states: [String: CardState], log: [String: DayLog], queue: [String], queueDay: String,
                               note: String, gradedAt: Date)?
    private let byId: [String: Card]
    private let file: SaveFile<FlashcardSave>
    private let now: () -> Date
    private let calendar: Calendar
    private let isBookmarkedCheck: (String) -> Bool
    private let onStudyAction: () -> Void
    private let onUndoStudyAction: (Date) -> Void

    init(cards: [Card], save: SaveFile<FlashcardSave>, now: @escaping () -> Date = { .now },
         calendar: Calendar = .current,
         isBookmarked: @escaping (String) -> Bool = { _ in false },
         onStudyAction: @escaping () -> Void = {},
         onUndoStudyAction: @escaping (Date) -> Void = { _ in }) {
        var seen = Set<String>()
        let unique = cards.filter { seen.insert($0.id).inserted } // a repeated id would be dealt twice and trap the shuffle
        self.cards = unique
        courses = Deck.courses(unique)
        let derivedUnits = Deck.units(unique)
        units = derivedUnits
        unitLabels = Dictionary(uniqueKeysWithValues: derivedUnits.map { (Deck.unitKey($0.course, $0.unit), $0.label) })
        byId = Dictionary(uniqueKeysWithValues: unique.map { ($0.id, $0) })
        file = save
        self.now = now
        self.calendar = calendar
        isBookmarkedCheck = isBookmarked
        self.onStudyAction = onStudyAction
        self.onUndoStudyAction = onUndoStudyAction

        let saved = save.load() ?? FlashcardSave()
        states = [:]
        log = [:]
        limits = Limits()
        filter = DeckFilter()
        bookmarkedOnly = false
        shuffleSeed = 1
        apply(saved)
        persist()
    }

    var current: Card? { queue.first.flatMap { byId[$0] } }

    func card(for id: String) -> Card? { byId[id] }

    func state(of id: String) -> CardState { states[id] ?? CardState() }

    func unitLabel(for card: Card) -> String {
        unitLabels[Deck.unitKey(card.course, card.unit)]
            ?? Deck.unitLabel(course: card.course, unit: card.unit, decks: [card.deck])
    }

    var counts: Counts { counts(at: now()) }

    func counts(at date: Date) -> Counts {
        SRS.counts(activeDeck, states, now: date, calendar: calendar)
    }

    /// The actual deal respects daily limits and includes learning cards requeued
    /// before their next step. The full deck's counts can be much larger.
    var queueCounts: UnitCounts {
        var counts = UnitCounts(total: queue.count)
        for id in queue {
            switch state(of: id).phase {
            case .new: counts.fresh += 1
            case .review: counts.due += 1
            case .learning, .relearning: counts.learning += 1
            }
        }
        return counts
    }

    var filterDescription: String? {
        Deck.describe(filter, unitLabels: unitLabels)
    }

    var hasActiveSlice: Bool { !filter.isEmpty || bookmarkedOnly }

    var bookmarkedCount: Int {
        Deck.filter(cards, filter).filter { isBookmarkedCheck($0.id) }.count
    }

    /// Single-pass O(N) due/learning/fresh/total breakdown per unit key, for the Decks filter sheet.
    func unitSummaries(at date: Date) -> [String: UnitCounts] {
        var result: [String: UnitCounts] = [:]
        for card in cards {
            let key = Deck.unitKey(card.course, card.unit)
            var entry = result[key] ?? UnitCounts()
            entry.total += 1
            if let s = states[card.id], s.phase != .new {
                if s.phase == .review {
                    if SRS.isDue(s, now: date, calendar: calendar) { entry.due += 1 }
                } else {
                    entry.learning += 1
                }
            } else {
                entry.fresh += 1
            }
            result[key] = entry
        }
        return result
    }

    var previews: [Grade: String] {
        guard let card = current else { return [:] }
        return SRS.previewIntervals(state(of: card.id), now: now(), fuzzSeed: Hash.seedFrom(card.id), calendar: calendar)
    }

    var undoNote: String? { undoSnapshot?.note }
    var canUndo: Bool { undoSnapshot != nil }

    var nextDue: Date? { nextDue(at: now()) }

    /// Exact O(N) calculation of when the queue will next hold a card: the earliest learning step
    /// in the future, or tomorrow's midnight when new cards / capped reviews wait for fresh daily limits,
    /// or the earliest future review due date.
    func nextDue(at t: Date) -> Date? {
        let startToday = calendar.startOfDay(for: t)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: startToday),
              let dayAfterTomorrow = calendar.date(byAdding: .day, value: 2, to: startToday) else { return nil }

        var earliestLearning: Date?
        var hasFresh = false
        var hasReviewByTomorrow = false
        var earliestFutureReview: Date?

        for card in activeDeck {
            guard let s = states[card.id], s.phase != .new else {
                hasFresh = true
                continue
            }
            if s.phase == .learning || s.phase == .relearning {
                if s.due > t {
                    if earliestLearning == nil || s.due < earliestLearning! {
                        earliestLearning = s.due
                    }
                }
            } else if s.phase == .review {
                if s.due < dayAfterTomorrow {
                    hasReviewByTomorrow = true
                } else if earliestFutureReview == nil || s.due < earliestFutureReview! {
                    earliestFutureReview = calendar.startOfDay(for: s.due)
                }
            }
        }

        var candidates: [Date] = []
        if let earliestLearning { candidates.append(earliestLearning) }
        if (hasFresh && limits.newPerDay > 0) || (hasReviewByTomorrow && limits.reviewPerDay > 0) {
            candidates.append(tomorrow)
        }
        if limits.reviewPerDay > 0, let earliestFutureReview {
            candidates.append(earliestFutureReview)
        }
        return candidates.min()
    }

    /// The queue length the flashcard screen would build at `date`, with that day's counts.
    func studyCount(at date: Date) -> Int { build(at: date).count }

    func reveal() {
        if current != nil { revealed = true }
    }

    func grade(_ grade: Grade) {
        guard revealed, let id = queue.first else { return }
        let at = now()
        let prev = state(of: id)
        let next = SRS.schedule(prev, grade, now: at, fuzzSeed: Hash.seedFrom(id), calendar: calendar)
        let stillLearning = next.phase == .learning || next.phase == .relearning
        undoSnapshot = (states, log, queue, queueDay,
                        "\(stillLearning ? "Back" : "Due again") in \(SRS.formatInterval(next, now: at))", at)

        states[id] = next
        let key = SRS.dayKey(at, calendar: calendar)
        var day = log[key] ?? DayLog()
        // Only a first sight counts as new, and only a day-scale answer as a review.
        if prev.phase == .new { day.newDone += 1 }
        if prev.phase == .review { day.reviewsDone += 1 }
        log[key] = day

        queue = stillLearning ? SRS.requeue(queue, id) : queue.filter { $0 != id }
        dropUnbookmarked(keepingShown: false)
        // An empty queue, or one dealt before midnight, is dealt again for today.
        if queue.isEmpty || queueDay != key { deal(at: at) }
        revealed = false
        persist()
        onStudyAction()
    }

    /// One step back: the card returns face down, with its schedule, today's counts, and streak action restored.
    func undo() {
        guard let u = undoSnapshot else { return }
        (states, log, queue, queueDay) = (u.states, u.log, u.queue, u.queueDay)
        undoSnapshot = nil
        revealed = false
        refill() // midnight or a bookmark change can invalidate the restored deal
        persist()
        onUndoStudyAction(u.gradedAt)
    }

    /// Deals the queue again when it's empty (a learning step may have come due) or was dealt on an earlier
    /// day: the app can stay open overnight, and a new day brings new cards and fresh limits.
    func refill() {
        dropUnbookmarked(keepingShown: revealed)
        if queueDay != SRS.dayKey(now(), calendar: calendar) {
            rebuild()
        } else if queue.isEmpty {
            deal(at: now())
        }
    }

    /// In a bookmarked-only deck, a card unbookmarked since it was dealt leaves the queue, so it can't keep
    /// coming back through Again. A card turned over on screen stays until it's graded.
    private func dropUnbookmarked(keepingShown: Bool) {
        guard bookmarkedOnly else { return }
        let shown = keepingShown ? queue.first : nil
        let kept = queue.filter { $0 == shown || isBookmarkedCheck($0) }
        if kept != queue { queue = kept }
    }

    func setFilter(_ f: DeckFilter) {
        guard f != filter else { return } // re-tapping the current filter keeps the queue and Undo
        filter = f
        rebuild()
    }

    func setBookmarkedOnly(_ on: Bool) {
        guard on != bookmarkedOnly else { return }
        bookmarkedOnly = on
        rebuild()
    }

    func setLimits(_ l: Limits) {
        limits = Self.clamped(l)
        rebuild()
    }

    /// Forgets every card's schedule and deals a new shuffle. The streak lives elsewhere.
    func resetHistory() {
        states = [:]
        log = [:]
        shuffleSeed = .random(in: 1...UInt32.max)
        rebuild()
    }

    func snapshot() -> FlashcardSave {
        FlashcardSave(states: states, log: log, limits: limits, filter: filter,
                      shuffleSeed: shuffleSeed, bookmarkedOnly: bookmarkedOnly)
    }

    func restore(_ saved: FlashcardSave) {
        apply(saved)
        persist()
    }

    private var activeDeck: [Card] {
        let base = Deck.filter(cards, filter)
        return bookmarkedOnly ? base.filter { isBookmarkedCheck($0.id) } : base
    }

    private func build(at date: Date) -> [String] {
        let day = log[SRS.dayKey(date, calendar: calendar)] ?? DayLog()
        let options = QueueOptions(newPerDay: limits.newPerDay, reviewPerDay: limits.reviewPerDay,
                                   newDone: day.newDone, reviewsDone: day.reviewsDone, shuffleSeed: shuffleSeed)
        return SRS.buildQueue(activeDeck, states, options, now: date, calendar: calendar)
    }

    private func deal(at date: Date) {
        queue = build(at: date)
        queueDay = SRS.dayKey(date, calendar: calendar)
    }

    private func rebuild() {
        deal(at: now())
        undoSnapshot = nil
        revealed = false
        persist()
    }

    private func apply(_ saved: FlashcardSave) {
        states = saved.states.mapValues { $0.sanitized() }
        log = saved.log.mapValues { DayLog(newDone: max(0, $0.newDone), reviewsDone: max(0, $0.reviewsDone)) }
        limits = Self.clamped(saved.limits)
        // A course or unit the deck no longer has would hide cards behind a filter matching nothing.
        filter = Deck.prune(saved.filter, for: cards)
        bookmarkedOnly = saved.bookmarkedOnly
        shuffleSeed = saved.shuffleSeed == 0 ? .random(in: 1...UInt32.max) : saved.shuffleSeed
        undoSnapshot = nil
        revealed = false
        deal(at: now())
    }

    private static func clamped(_ l: Limits) -> Limits {
        Limits(newPerDay: min(9999, max(0, l.newPerDay)), reviewPerDay: min(9999, max(0, l.reviewPerDay)))
    }

    private func persist() {
        file.saveLoggingErrors(snapshot())
    }
}
