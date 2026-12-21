import Foundation
import Observation

/// One quiz (PMLE, AWS or DSAI): the web's PracticeApp state, plus Wrong only, Unanswered only,
/// Bookmarks and optional Needs-review exclusion. Every change saves.
@MainActor @Observable final class QuizStore<Item: Quizzable> {
    let items: [Item]
    private(set) var run: [String] = []
    private(set) var pos = 0
    private(set) var pending: [String] = [] // picks for the current question, before Check
    private(set) var filter: QuizFilter
    private(set) var wrongOnly: Bool
    private(set) var unansweredOnly: Bool
    private(set) var bookmarkedOnly: Bool
    private(set) var excludeNeedsReview: Bool
    private(set) var optSeed: UInt32
    private(set) var runRevision = 0

    private var order: [String] // the bank's keys in the saved shuffle
    private var savedOrder: [String] // `order` with the keys this file lacks still in place
    private var answers: [String: [String]] // keeps keys missing from `items`
    private var checkedThisRun: Set<String> = [] // Wrong only shows each question fresh until checked
    private let byKey: [String: Item]
    private let reviewKeys: Set<String>
    private let file: SaveFile<QuizSave>? // nil for untimed, in-memory mock retries
    private let cut: (QuizFilter) -> Set<String>?
    private let pruneFilter: (QuizFilter) -> QuizFilter
    private let onStudyAction: () -> Void
    private let isBookmarkedCheck: (String) -> Bool

    init(items: [Item], save: SaveFile<QuizSave>?, cut: @escaping (QuizFilter) -> Set<String>?,
         prune: @escaping (QuizFilter) -> QuizFilter = { $0 },
         isBookmarked: @escaping (String) -> Bool = { _ in false },
         needsReview: (Item) -> Bool = { _ in false },
         onStudyAction: @escaping () -> Void = {}) {
        var seen = Set<String>()
        let unique = items.filter { seen.insert($0.key).inserted } // a repeated key would count twice
        self.items = unique
        byKey = Dictionary(uniqueKeysWithValues: unique.map { ($0.key, $0) })
        reviewKeys = Set(unique.filter(needsReview).map(\.key))
        file = save
        self.cut = cut
        pruneFilter = prune
        isBookmarkedCheck = isBookmarked
        self.onStudyAction = onStudyAction

        let saved = save?.load() ?? QuizSave()
        order = []
        savedOrder = []
        answers = [:]
        optSeed = 1
        filter = QuizFilter()
        wrongOnly = false
        unansweredOnly = false
        bookmarkedOnly = false
        excludeNeedsReview = false
        apply(saved)
        persist()
    }

    var current: Item? { run.indices.contains(pos) ? byKey[run[pos]] : nil }

    /// Revealed once answered; in Wrong only, once checked in this run.
    var isRevealed: Bool {
        guard let key = current?.key else { return false }
        return wrongOnly ? checkedThisRun.contains(key) : outcome(for: key) != .unanswered
    }

    var canCheck: Bool {
        guard let item = current else { return false }
        return !isRevealed && pending.count == item.answers.count
    }

    var hasActiveSlice: Bool {
        !filter.isEmpty || wrongOnly || unansweredOnly || bookmarkedOnly || excludeNeedsReview
    }

    func item(for key: String) -> Item? { byKey[key] }

    func answer(for key: String) -> [String]? { answers[key] }

    func isBookmarked(key: String) -> Bool { isBookmarkedCheck(key) }

    func isNeedsReview(key: String) -> Bool { reviewKeys.contains(key) }

    func outcome(for key: String) -> Outcome {
        guard let item = byKey[key] else { return .unanswered }
        return QuizRun.outcome(answers[key], answers: item.answers)
    }

    /// Each menu count previews the run with that toggle on and compatible filters retained.
    var wrongCount: Int {
        QuizRun.keys(order: order, cut: cut(filter), wrongOnly: true, unansweredOnly: false,
                     bookmarkedOnly: bookmarkedOnly, isBookmarked: isBookmarkedCheck,
                     excludedKeys: excludeNeedsReview ? reviewKeys : [], outcome: outcome(for:)).count
    }

    var unansweredCount: Int {
        QuizRun.keys(order: order, cut: cut(filter), wrongOnly: false, unansweredOnly: true,
                     bookmarkedOnly: bookmarkedOnly, isBookmarked: isBookmarkedCheck,
                     excludedKeys: excludeNeedsReview ? reviewKeys : [], outcome: outcome(for:)).count
    }

    var bookmarkedCount: Int {
        QuizRun.keys(order: order, cut: cut(filter), wrongOnly: wrongOnly, unansweredOnly: unansweredOnly,
                     bookmarkedOnly: true, isBookmarked: isBookmarkedCheck,
                     excludedKeys: excludeNeedsReview ? reviewKeys : [], outcome: outcome(for:)).count
    }

    var runTally: (answered: Int, right: Int, wrong: Int) { QuizRun.tally(run, outcome: outcome(for:)) }
    var bankTally: (answered: Int, right: Int, wrong: Int) { QuizRun.tally(order, outcome: outcome(for:)) }

    /// Toggles for a multi-answer question, replaces for a single one; ignored once revealed.
    func select(_ originalLabel: String) {
        guard let item = current, !isRevealed else { return }
        if item.answers.count > 1 {
            if let i = pending.firstIndex(of: originalLabel) { pending.remove(at: i) } else { pending.append(originalLabel) }
        } else {
            pending = [originalLabel]
        }
    }

    func check() {
        guard canCheck, let key = current?.key else { return }
        answers[key] = pending
        checkedThisRun.insert(key)
        pending = []
        persist()
        onStudyAction()
    }

    func tryAgain() {
        guard let key = current?.key else { return }
        answers[key] = nil
        checkedThisRun.remove(key)
        pending = []
        persist()
    }

    func go(to index: Int) {
        guard !run.isEmpty else { return }
        let target = min(max(0, index), run.count - 1)
        guard target != pos else { return }
        pos = target
        pending = []
        persist()
    }

    func index(ofKey key: String) -> Int? {
        run.firstIndex(of: key)
    }

    /// Jumps to a specific item by key. If it's currently hidden by a filter, clears the conflicting
    /// filters so the item becomes reachable immediately.
    @discardableResult
    func open(key: String) -> Bool {
        guard byKey[key] != nil else { return false }
        // Rebuild first: a snapshot run can still hold a question its filter now drops (answered in
        // Unanswered only), which the quiz screen's reopen() would then remove.
        rebuild()
        if !run.contains(key) {
            wrongOnly = false
            unansweredOnly = false
            bookmarkedOnly = false
            excludeNeedsReview = false
            filter = QuizFilter()
            rebuild()
        }
        if let idx = run.firstIndex(of: key) {
            pos = idx
            pending = []
            persist()
            return true
        }
        return false
    }

    /// Only another question in this snapshot can be a destination. Wrapping back to
    /// the current question would discard its pending picks without moving anywhere.
    var nextUnansweredIndex: Int? {
        guard run.count > 1 else { return nil }
        for offset in 1..<run.count {
            let candidate = (pos + offset) % run.count
            if outcome(for: run[candidate]) == .unanswered { return candidate }
        }
        return nil
    }

    @discardableResult
    func goToNextUnanswered() -> Bool {
        guard let target = nextUnansweredIndex else { return false }
        go(to: target)
        return true
    }

    func setFilter(_ f: QuizFilter) {
        guard f != filter else { return } // re-tapping the current filter keeps your place
        filter = f
        restart()
    }

    /// Opening the quiz again rebuilds snapshot-based runs (Wrong only / Unanswered only / Bookmarked only),
    /// so questions fixed, answered, or unbookmarked since drop out cleanly.
    func reopen() {
        guard wrongOnly || unansweredOnly || bookmarkedOnly else { return }
        let key = current?.key
        rebuild()
        pos = QuizRun.resume(at: key, order: order, run: run)
        pending = []
        persist()
    }

    func setWrongOnly(_ on: Bool) {
        wrongOnly = on
        if on { unansweredOnly = false }
        restart()
    }

    func setUnansweredOnly(_ on: Bool) {
        unansweredOnly = on
        if on { wrongOnly = false }
        restart()
    }

    func setBookmarkedOnly(_ on: Bool) {
        bookmarkedOnly = on
        restart()
    }

    func setExcludeNeedsReview(_ on: Bool) {
        excludeNeedsReview = on
        restart()
    }

    func clearAllFilters() {
        filter = QuizFilter()
        wrongOnly = false
        unansweredOnly = false
        bookmarkedOnly = false
        excludeNeedsReview = false
        restart()
    }

    /// Clears answers, reshuffles questions and options, and turns Wrong/Unanswered only off. The section/deck filter stays.
    func reset() {
        answers = [:]
        var rng = SystemRandomNumberGenerator()
        order = QuizRun.mergeOrder(saved: [], bank: items.map(\.key), using: &rng)
        savedOrder = order
        optSeed = .random(in: 1...UInt32.max)
        wrongOnly = false
        unansweredOnly = false
        restart()
    }

    func snapshot() -> QuizSave {
        QuizSave(order: savedOrder, currentKey: current?.key, answers: answers, optSeed: optSeed,
                 filter: filter, wrongOnly: wrongOnly, unansweredOnly: unansweredOnly,
                 bookmarkedOnly: bookmarkedOnly, excludeNeedsReview: excludeNeedsReview)
    }

    func restore(_ saved: QuizSave) {
        apply(saved)
        persist()
    }

    private func apply(_ saved: QuizSave) {
        var rng = SystemRandomNumberGenerator()
        let bank = items.map(\.key)
        let merged = QuizRun.mergeOrder(saved: saved.order, bank: bank, using: &rng)
        savedOrder = merged
        order = merged.filter(Set(bank).contains)
        answers = saved.answers
        optSeed = saved.optSeed == 0 ? .random(in: 1...UInt32.max) : saved.optSeed
        filter = pruneFilter(saved.filter)
        wrongOnly = saved.wrongOnly
        unansweredOnly = saved.wrongOnly ? false : saved.unansweredOnly
        bookmarkedOnly = saved.bookmarkedOnly
        excludeNeedsReview = saved.excludeNeedsReview
        rebuild()
        pos = QuizRun.resume(at: saved.currentKey, order: savedOrder, run: run)
        pending = []
    }

    private func restart() {
        rebuild()
        pos = 0
        pending = []
        persist()
    }

    private func rebuild() {
        checkedThisRun = []
        runRevision += 1
        run = QuizRun.keys(order: order, cut: cut(filter), wrongOnly: wrongOnly, unansweredOnly: unansweredOnly,
                           bookmarkedOnly: bookmarkedOnly, isBookmarked: isBookmarkedCheck,
                           excludedKeys: excludeNeedsReview ? reviewKeys : [], outcome: outcome(for:))
    }

    private func persist() {
        file?.saveLoggingErrors(snapshot())
    }
}
