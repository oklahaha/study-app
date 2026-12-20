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
}

/// The flashcard session: the web's FlashcardApp controller. Every change saves.
@MainActor @Observable final class FlashcardStore {
    let cards: [Card]
    private(set) var queue: [String] = []
    private(set) var revealed = false
    private(set) var filter: DeckFilter
    private(set) var limits: Limits
    private(set) var states: [String: CardState]
    private(set) var log: [String: DayLog]

    private var shuffleSeed: UInt32
    private var queueDay = "" // the day the queue was dealt
    private var undoSnapshot: (states: [String: CardState], log: [String: DayLog], queue: [String], queueDay: String,
                               note: String)?
    private let byId: [String: Card]
    private let file: SaveFile<FlashcardSave>
    private let now: () -> Date
    private let calendar: Calendar
    private let onStudyAction: () -> Void

    init(cards: [Card], save: SaveFile<FlashcardSave>, now: @escaping () -> Date = { .now },
         calendar: Calendar = .current, onStudyAction: @escaping () -> Void = {}) {
        var seen = Set<String>()
        let unique = cards.filter { seen.insert($0.id).inserted } // a repeated id would be dealt twice and trap the shuffle
        self.cards = unique
        byId = Dictionary(uniqueKeysWithValues: unique.map { ($0.id, $0) })
        file = save
        self.now = now
        self.calendar = calendar
        self.onStudyAction = onStudyAction

        let saved = save.load() ?? FlashcardSave()
        states = saved.states.mapValues { $0.sanitized() }
        log = saved.log.mapValues { DayLog(newDone: max(0, $0.newDone), reviewsDone: max(0, $0.reviewsDone)) }
        limits = Self.clamped(saved.limits)
        // A course or unit the deck no longer has would hide cards behind a filter matching nothing.
        filter = Deck.prune(saved.filter, for: unique)
        shuffleSeed = saved.shuffleSeed == 0 ? .random(in: 1...UInt32.max) : saved.shuffleSeed
        deal(at: now())
        persist()
    }

    var current: Card? { queue.first.flatMap { byId[$0] } }

    func state(of id: String) -> CardState { states[id] ?? CardState() }

    var counts: Counts { SRS.counts(deck, states, now: now(), calendar: calendar) }

    var previews: [Grade: String] {
        guard let card = current else { return [:] }
        return SRS.previewIntervals(state(of: card.id), now: now(), fuzzSeed: Hash.seedFrom(card.id), calendar: calendar)
    }

    var undoNote: String? { undoSnapshot?.note }
    var canUndo: Bool { undoSnapshot != nil }

    /// When the queue would next hold a card, for the "Done for now" screen: the next learning step or
    /// review falling due, or tomorrow's midnight when new cards or capped reviews wait for the daily limits.
    var nextDue: Date? {
        let t = now()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: t))!
        let dues = deck.compactMap { states[$0.id] }.filter { $0.phase != .new && $0.due > t }.map(\.due)
        // shortcut: only the 10 earliest candidates are tried, so zero limits end in nil rather than a long scan.
        return Set(dues + [tomorrow]).sorted().prefix(10).first { studyCount(at: $0) > 0 }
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
                        "\(stillLearning ? "Back" : "Due again") in \(SRS.formatInterval(next, now: at))")

        states[id] = next
        let key = SRS.dayKey(at, calendar: calendar)
        var day = log[key] ?? DayLog()
        // Only a first sight counts as new, and only a day-scale answer as a review.
        if prev.phase == .new { day.newDone += 1 }
        if prev.phase == .review { day.reviewsDone += 1 }
        log[key] = day

        queue = stillLearning ? SRS.requeue(queue, id) : queue.filter { $0 != id }
        // An empty queue, or one dealt before midnight, is dealt again for today.
        if queue.isEmpty || queueDay != key { deal(at: at) }
        revealed = false
        persist()
        onStudyAction()
    }

    /// One step back: the card returns face down, with its schedule and today's counts as they were.
    func undo() {
        guard let u = undoSnapshot else { return }
        (states, log, queue, queueDay) = (u.states, u.log, u.queue, u.queueDay)
        undoSnapshot = nil
        revealed = false
        persist()
    }

    /// Deals the queue again when it's empty (a learning step may have come due) or was dealt on an earlier
    /// day: the app can stay open overnight, and a new day brings new cards and fresh limits.
    func refill() {
        if queueDay != SRS.dayKey(now(), calendar: calendar) {
            rebuild()
        } else if queue.isEmpty {
            deal(at: now())
        }
    }

    func setFilter(_ f: DeckFilter) {
        guard f != filter else { return } // re-tapping the current filter keeps the queue and Undo
        filter = f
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

    private var deck: [Card] { Deck.filter(cards, filter) }

    private func build(at date: Date) -> [String] {
        let day = log[SRS.dayKey(date, calendar: calendar)] ?? DayLog()
        let options = QueueOptions(newPerDay: limits.newPerDay, reviewPerDay: limits.reviewPerDay,
                                   newDone: day.newDone, reviewsDone: day.reviewsDone, shuffleSeed: shuffleSeed)
        return SRS.buildQueue(deck, states, options, now: date, calendar: calendar)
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

    private static func clamped(_ l: Limits) -> Limits {
        Limits(newPerDay: min(9999, max(0, l.newPerDay)), reviewPerDay: min(9999, max(0, l.reviewPerDay)))
    }

    private func persist() {
        // shortcut: a failed write is dropped silently; surface it if progress ever goes missing.
        try? file.save(FlashcardSave(states: states, log: log, limits: limits, filter: filter, shuffleSeed: shuffleSeed))
    }
}
