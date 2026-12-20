import Foundation
import Observation

nonisolated enum MockPreset: String, CaseIterable, Identifiable, Sendable {
    case full
    case quick

    var id: String { rawValue }

    func title(for bank: ExamBank) -> String {
        switch self {
        case .full: "Full exam (\(questionCount(for: bank)) Qs · \(durationMinutes(for: bank)) min)"
        case .quick: "Quick mock (20 Qs · 30 min)"
        }
    }

    func shortTitle(for bank: ExamBank) -> String {
        switch self {
        case .full: "Full (\(questionCount(for: bank)) Qs)"
        case .quick: "Quick (20 Qs)"
        }
    }

    func questionCount(for bank: ExamBank) -> Int {
        switch self {
        case .full: bank.code == "PMLE" ? 50 : 65
        case .quick: 20
        }
    }

    func durationMinutes(for bank: ExamBank) -> Int {
        switch self {
        case .full: bank.code == "PMLE" ? 120 : 90
        case .quick: 30
        }
    }
}

nonisolated struct MockDomainScore: Codable, Equatable, Identifiable, Sendable {
    let domainId: Int
    let right: Int
    let total: Int
    var id: Int { domainId }
    var percent: Int { total == 0 ? 0 : Int((Double(right) / Double(total) * 100).rounded()) }
}

nonisolated struct MockAttempt: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let bankCode: String
    let date: Date
    let total: Int
    let right: Int
    let durationSeconds: Int
    let timeLimitSeconds: Int
    let domainScores: [MockDomainScore]
    let missedKeys: [String]

    var percent: Int { total == 0 ? 0 : Int((Double(right) / Double(total) * 100).rounded()) }
    var passed: Bool { percent >= passMark }
}

nonisolated struct MockHistory: Codable, Equatable, Sendable {
    var version = 1
    var attempts: [MockAttempt] = []
}

/// Pure weighted sampling and grading logic for timed mock exams.
nonisolated enum MockExamEngine {
    /// Allocates `count` questions across `bank.domains` proportional to real exam weights using the
    /// largest-remainder method, gracefully capping to what each domain has in `questions`.
    static func sample(questions: [ExamQuestion], bank: ExamBank, count: Int, excludeNeedsReview: Bool = false,
                       using rng: inout some RandomNumberGenerator) -> [ExamQuestion] {
        // Empty when every question needs review: the caller says so rather than use the ones excluded.
        let usable = excludeNeedsReview ? questions.filter { !$0.needsReview } : questions
        let target = min(max(0, count), usable.count)
        guard target > 0 else { return [] }

        var byDomain: [Int: [ExamQuestion]] = [:]
        for q in usable { byDomain[q.domain, default: []].append(q) }
        for id in byDomain.keys { byDomain[id]?.shuffle(using: &rng) }

        let activeDomains = bank.domains.filter { !(byDomain[$0.id]?.isEmpty ?? true) }
        let totalWeight = Double(activeDomains.reduce(0) { $0 + $1.weight })
        guard totalWeight > 0 else {
            return Array(usable.shuffled(using: &rng).prefix(target))
        }

        // Initial largest-remainder allocation capped by domain availability.
        var quota: [Int: Int] = [:]
        var remainders: [(id: Int, rem: Double)] = []
        var allocated = 0
        for d in activeDomains {
            let exact = Double(target) * Double(d.weight) / totalWeight
            let available = byDomain[d.id]?.count ?? 0
            let take = min(available, Int(floor(exact)))
            quota[d.id] = take
            allocated += take
            remainders.append((d.id, exact - floor(exact)))
        }
        for item in remainders.sorted(by: { $0.rem > $1.rem }) where allocated < target {
            let available = byDomain[item.id]?.count ?? 0
            if (quota[item.id] ?? 0) < available {
                quota[item.id, default: 0] += 1
                allocated += 1
            }
        }
        // Top up from any remaining questions if a domain ran short.
        if allocated < target {
            for d in activeDomains.sorted(by: { $0.weight > $1.weight }) where allocated < target {
                let available = byDomain[d.id]?.count ?? 0
                let room = available - (quota[d.id] ?? 0)
                if room > 0 {
                    let add = min(room, target - allocated)
                    quota[d.id, default: 0] += add
                    allocated += add
                }
            }
        }

        var chosen: [ExamQuestion] = []
        for d in activeDomains {
            let n = quota[d.id] ?? 0
            if let list = byDomain[d.id] {
                chosen.append(contentsOf: list.prefix(n))
            }
        }
        // Safety top-up if questions existed outside declared domains.
        if chosen.count < target {
            let chosenKeys = Set(chosen.map(\.key))
            let extras = usable.filter { !chosenKeys.contains($0.key) }.shuffled(using: &rng)
            chosen.append(contentsOf: extras.prefix(target - chosen.count))
        }
        chosen.shuffle(using: &rng)
        return chosen
    }

    static func grade(questions: [ExamQuestion], bank: ExamBank, answers: [String: [String]],
                      durationSeconds: Int, timeLimitSeconds: Int, date: Date = .now) -> MockAttempt {
        var right = 0
        var missed: [String] = []
        var domainRight: [Int: Int] = [:]
        var domainTotal: [Int: Int] = [:]

        for q in questions {
            domainTotal[q.domain, default: 0] += 1
            if let picked = answers[q.key], QuizRun.isCorrect(picked, q.answers) {
                right += 1
                domainRight[q.domain, default: 0] += 1
            } else {
                missed.append(q.key)
            }
        }
        let domainScores = bank.domains.compactMap { d -> MockDomainScore? in
            let t = domainTotal[d.id] ?? 0
            guard t > 0 else { return nil }
            return MockDomainScore(domainId: d.id, right: domainRight[d.id] ?? 0, total: t)
        }
        return MockAttempt(id: UUID(), bankCode: bank.code, date: date, total: questions.count, right: right,
                           durationSeconds: max(0, durationSeconds), timeLimitSeconds: timeLimitSeconds,
                           domainScores: domainScores, missedKeys: missed)
    }
}

@MainActor @Observable final class MockHistoryStore {
    private(set) var history: MockHistory
    let file: SaveFile<MockHistory>

    init(save: SaveFile<MockHistory> = SaveFile(name: "mock-history")) {
        file = save
        history = save.load() ?? MockHistory()
    }

    func attempts(for bank: ExamBank) -> [MockAttempt] {
        history.attempts.filter { $0.bankCode == bank.code }
    }

    func record(_ attempt: MockAttempt) {
        history.attempts.insert(attempt, at: 0)
        if history.attempts.count > 50 {
            history.attempts = Array(history.attempts.prefix(50))
        }
        file.saveLoggingErrors(history)
    }

    func delete(id: UUID) {
        history.attempts.removeAll { $0.id == id }
        file.saveLoggingErrors(history)
    }

    func replaceHistory(_ newHistory: MockHistory) {
        history = newHistory
        file.saveLoggingErrors(history)
    }
}

/// Active timed mock exam session state.
@MainActor @Observable final class MockSession {
    let bank: ExamBank
    let questions: [ExamQuestion]
    let optSeed: UInt32
    let timeLimitSeconds: Int

    var pos = 0
    var answers: [String: [String]] = [:]
    var flagged: Set<String> = []
    private(set) var remainingSeconds: Int
    /// Pausing freezes the time left; resuming sets a new deadline from it.
    var isPaused = false {
        didSet {
            guard isPaused != oldValue, !isSubmitted else { return }
            if isPaused { remainingSeconds = secondsLeft() } else { deadline = now() + .seconds(remainingSeconds) }
        }
    }
    private(set) var result: MockAttempt?
    // The clock keeps running while the app is suspended, so time away from the app still counts.
    private let now: () -> ContinuousClock.Instant
    private var deadline: ContinuousClock.Instant

    init(bank: ExamBank, questions: [ExamQuestion], timeLimitSeconds: Int, optSeed: UInt32 = .random(in: 1...UInt32.max),
         now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now }) {
        self.bank = bank
        self.questions = questions
        self.timeLimitSeconds = timeLimitSeconds
        self.remainingSeconds = timeLimitSeconds
        self.optSeed = optSeed
        self.now = now
        deadline = now() + .seconds(timeLimitSeconds)
    }

    /// Whole seconds to the deadline, rounded up as a countdown shows them.
    private func secondsLeft() -> Int {
        let left = (deadline - now()).components
        return max(0, Int(left.seconds) + (left.attoseconds > 0 ? 1 : 0))
    }

    var current: ExamQuestion? { questions.indices.contains(pos) ? questions[pos] : nil }
    var isSubmitted: Bool { result != nil }

    var answeredCount: Int {
        questions.filter { q in
            guard let picks = answers[q.key] else { return false }
            return picks.count == q.answers.count
        }.count
    }

    func select(_ originalLabel: String) {
        guard !isSubmitted, !isPaused, secondsLeft() > 0, let q = current else { return }
        if q.answers.count > 1 {
            var picks = answers[q.key] ?? []
            if let i = picks.firstIndex(of: originalLabel) {
                picks.remove(at: i)
            } else {
                picks.append(originalLabel)
            }
            answers[q.key] = picks.isEmpty ? nil : picks
        } else {
            answers[q.key] = [originalLabel]
        }
    }

    func toggleFlag() {
        guard let key = current?.key else { return }
        if flagged.contains(key) { flagged.remove(key) } else { flagged.insert(key) }
    }

    func go(to index: Int) {
        guard !questions.isEmpty else { return }
        pos = min(max(0, index), questions.count - 1)
    }

    func tick() {
        guard !isSubmitted, !isPaused else { return }
        remainingSeconds = secondsLeft()
        if remainingSeconds == 0 {
            _ = submit()
        }
    }

    func submit() -> MockAttempt {
        if let existing = result { return existing }
        if !isPaused { remainingSeconds = secondsLeft() }
        let elapsed = max(0, timeLimitSeconds - remainingSeconds)
        let attempt = MockExamEngine.grade(questions: questions, bank: bank, answers: answers,
                                           durationSeconds: elapsed, timeLimitSeconds: timeLimitSeconds)
        result = attempt
        return attempt
    }
}
