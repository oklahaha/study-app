import Foundation

nonisolated enum Outcome: Sendable { case unanswered, right, wrong }

nonisolated struct QuizFilter: Codable, Equatable, Sendable {
    var sections: [Int] = [] // exam quizzes; empty = all
    var deck = DeckFilter() // DSAI quiz
}

/// A quiz's saved state. Everything is keyed by item key, never by position, and answers are in the
/// original option labels. Keys missing from the current file are kept and ignored.
nonisolated struct QuizSave: Codable, Equatable, Sendable {
    var version = 1
    var order: [String] = [] // the whole bank, shuffled
    var currentKey: String? = nil
    var answers: [String: [String]] = [:]
    var optSeed: UInt32 = 0
    var filter = QuizFilter()
    var wrongOnly = false
}

/// The pure rules behind a quiz run.
nonisolated enum QuizRun {
    /// More than one answer means multi-select, scored by exact set match.
    static func isCorrect(_ picked: [String], _ answers: [String]) -> Bool {
        Set(picked) == Set(answers)
    }

    static func outcome(_ picked: [String]?, answers: [String]) -> Outcome {
        guard let picked, !picked.isEmpty else { return .unanswered }
        return isCorrect(picked, answers) ? .right : .wrong
    }

    /// Saved keys still in the bank keep their order; the rest drop out of the order (their answers
    /// stay saved), and keys new to the bank are dealt in at random positions.
    static func mergeOrder(saved: [String], bank: [String], using rng: inout some RandomNumberGenerator) -> [String] {
        let inBank = Set(bank)
        var seen = Set<String>()
        var order = saved.filter { inBank.contains($0) && seen.insert($0).inserted }
        for key in bank where !seen.contains(key) {
            order.insert(key, at: Int.random(in: 0...order.count, using: &rng))
        }
        return order
    }

    /// The run: the order, narrowed by the filter's cut (nil = everything) and, in Wrong only, to wrong answers.
    static func keys(order: [String], cut: Set<String>?, wrongOnly: Bool, outcome: (String) -> Outcome) -> [String] {
        order.filter { (cut?.contains($0) ?? true) && (!wrongOnly || outcome($0) == .wrong) }
    }

    static func tally(_ keys: [String], outcome: (String) -> Outcome) -> (answered: Int, right: Int, wrong: Int) {
        var t = (answered: 0, right: 0, wrong: 0)
        for key in keys {
            switch outcome(key) {
            case .right: t.answered += 1; t.right += 1
            case .wrong: t.answered += 1; t.wrong += 1
            case .unanswered: break
            }
        }
        return t
    }
}
