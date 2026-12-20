import Foundation
import Observation

/// One quiz (PMLE, AWS or DSAI): the web's PracticeApp state, plus Wrong only. Every change saves.
@MainActor @Observable final class QuizStore<Item: Quizzable> {
    let items: [Item]
    private(set) var run: [String] = []
    private(set) var pos = 0
    private(set) var pending: [String] = [] // picks for the current question, before Check
    private(set) var filter: QuizFilter
    private(set) var wrongOnly: Bool
    private(set) var optSeed: UInt32

    private var order: [String] // the bank's keys in the saved shuffle
    private var savedOrder: [String] // `order` with the keys this file lacks still in place
    private var answers: [String: [String]] // keeps keys missing from `items`
    private var checkedThisRun: Set<String> = [] // Wrong only shows each question fresh until checked
    private let byKey: [String: Item]
    private let file: SaveFile<QuizSave>
    private let cut: (QuizFilter) -> Set<String>?
    private let onStudyAction: () -> Void

    init(items: [Item], save: SaveFile<QuizSave>, cut: @escaping (QuizFilter) -> Set<String>?,
         prune: (QuizFilter) -> QuizFilter = { $0 }, onStudyAction: @escaping () -> Void = {}) {
        var seen = Set<String>()
        let unique = items.filter { seen.insert($0.key).inserted } // a repeated key would count twice
        self.items = unique
        byKey = Dictionary(uniqueKeysWithValues: unique.map { ($0.key, $0) })
        file = save
        self.cut = cut
        self.onStudyAction = onStudyAction

        let saved = save.load() ?? QuizSave()
        var rng = SystemRandomNumberGenerator()
        let bank = unique.map(\.key)
        let merged = QuizRun.mergeOrder(saved: saved.order, bank: bank, using: &rng)
        savedOrder = merged
        order = merged.filter(Set(bank).contains)
        answers = saved.answers
        optSeed = saved.optSeed == 0 ? .random(in: 1...UInt32.max) : saved.optSeed
        filter = prune(saved.filter)
        wrongOnly = saved.wrongOnly
        rebuild()
        pos = QuizRun.resume(at: saved.currentKey, order: savedOrder, run: run)
        persist()
    }

    var current: Item? { run.indices.contains(pos) ? byKey[run[pos]] : nil }

    /// Revealed once answered; in Wrong only, once checked in this run.
    var isRevealed: Bool {
        guard let key = current?.key else { return false }
        return wrongOnly ? checkedThisRun.contains(key) : answers[key] != nil
    }

    var canCheck: Bool {
        guard let item = current else { return false }
        return !isRevealed && pending.count == item.answers.count
    }

    func answer(for key: String) -> [String]? { answers[key] }

    func outcome(for key: String) -> Outcome {
        guard let item = byKey[key] else { return .unanswered }
        return QuizRun.outcome(answers[key], answers: item.answers)
    }

    /// Wrong answers within the filter, whether or not Wrong only is on.
    var wrongCount: Int {
        QuizRun.keys(order: order, cut: cut(filter), wrongOnly: true, outcome: outcome(for:)).count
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
        pos = min(max(0, index), run.count - 1)
        pending = []
        persist()
    }

    func setFilter(_ f: QuizFilter) {
        guard f != filter else { return } // re-tapping the current filter keeps your place
        filter = f
        restart()
    }

    /// Opening the quiz again rebuilds a Wrong only run, so questions answered right since drop out.
    func reopen() {
        guard wrongOnly else { return }
        let key = current?.key
        rebuild()
        pos = QuizRun.resume(at: key, order: order, run: run)
        pending = []
        persist()
    }

    func setWrongOnly(_ on: Bool) {
        wrongOnly = on
        restart()
    }

    /// Clears answers, reshuffles questions and options, and turns Wrong only off. The filter stays.
    func reset() {
        answers = [:]
        var rng = SystemRandomNumberGenerator()
        order = QuizRun.mergeOrder(saved: [], bank: items.map(\.key), using: &rng)
        savedOrder = order
        optSeed = .random(in: 1...UInt32.max)
        wrongOnly = false
        restart()
    }

    private func restart() {
        rebuild()
        pos = 0
        pending = []
        persist()
    }

    private func rebuild() {
        checkedThisRun = []
        run = QuizRun.keys(order: order, cut: cut(filter), wrongOnly: wrongOnly, outcome: outcome(for:))
    }

    private func persist() {
        // shortcut: a failed write is dropped silently; surface it if progress ever goes missing.
        try? file.save(QuizSave(order: savedOrder, currentKey: current?.key, answers: answers, optSeed: optSeed,
                                filter: filter, wrongOnly: wrongOnly))
    }
}
