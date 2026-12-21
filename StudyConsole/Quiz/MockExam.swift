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
    // Optional for existing saves and version-one backups. One active mock per bank.
    var drafts: [String: MockDraft]?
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
                      durationSeconds: Int, timeLimitSeconds: Int, date: Date = .now, id: UUID = UUID()) -> MockAttempt {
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
        return MockAttempt(id: id, bankCode: bank.code, date: date, total: questions.count, right: right,
                           durationSeconds: max(0, durationSeconds), timeLimitSeconds: timeLimitSeconds,
                           domainScores: domainScores, missedKeys: missed)
    }
}

@MainActor @Observable final class MockHistoryStore {
    private(set) var history: MockHistory
    private(set) var saveFailed = false
    let file: SaveFile<MockHistory>
    private let onTimersChanged: ([String: MockDraft]) -> Void

    init(save: SaveFile<MockHistory> = SaveFile(name: "mock-history"),
         onTimersChanged: @escaping ([String: MockDraft]) -> Void = { _ in }) {
        file = save
        self.onTimersChanged = onTimersChanged
        history = save.load() ?? MockHistory()
    }

    func refreshTimers() {
        onTimersChanged(history.drafts ?? [:])
    }

    func attempts(for bank: ExamBank) -> [MockAttempt] {
        history.attempts.filter { $0.bankCode == bank.code }
    }

    @discardableResult
    func record(_ attempt: MockAttempt) -> Bool {
        guard !history.attempts.contains(where: { $0.id == attempt.id }) else { return false }
        if draft(forCode: attempt.bankCode)?.id == attempt.id {
            history.drafts?[attempt.bankCode] = nil
        }
        history.attempts.insert(attempt, at: 0)
        if history.attempts.count > 50 {
            history.attempts = Array(history.attempts.prefix(50))
        }
        persist()
        refreshTimers()
        return true
    }

    func delete(id: UUID) {
        history.attempts.removeAll { $0.id == id }
        persist()
    }

    func replaceHistory(_ newHistory: MockHistory) {
        history = newHistory
        persist()
        refreshTimers()
    }

    func draft(forCode code: String) -> MockDraft? {
        history.drafts?[code]
    }

    func discard(_ draft: MockDraft) {
        guard self.draft(forCode: draft.bankCode)?.id == draft.id else { return }
        history.drafts?[draft.bankCode] = nil
        persist()
        refreshTimers()
    }

    /// Install a new session or reconstruct the saved one. Only the current draft
    /// can write to its bank, so an old view cannot revive a discarded attempt.
    func open(_ draft: MockDraft, bank: ExamBank, questions: [ExamQuestion],
              now: @escaping () -> ContinuousClock.Instant = { .now },
              wallNow: @escaping () -> Date = { .now }, onComplete: @escaping (MockAttempt) -> Void) -> MockSession? {
        guard draft.bankCode == bank.code, !history.attempts.contains(where: { $0.id == draft.id }),
              self.draft(forCode: bank.code) == nil || self.draft(forCode: bank.code) == draft,
              let ordered = draft.resolve(in: questions) else { return nil }
        let session = MockSession(bank: bank, questions: ordered, timeLimitSeconds: draft.timeLimitSeconds,
                                  optSeed: draft.optSeed, now: now, draft: draft, wallNow: wallNow,
                                  onChange: { [weak self] value in
            guard let self, let previous = self.draft(forCode: bank.code), previous.id == value.id else { return }
            self.history.drafts?[bank.code] = value
            self.persist()
            if previous.isPaused != value.isPaused { self.refreshTimers() }
        }, onSubmit: { [weak self] attempt in
            guard let self, self.draft(forCode: bank.code)?.id == attempt.id, self.record(attempt) else { return }
            onComplete(attempt)
        })
        if history.drafts == nil { history.drafts = [:] }
        history.drafts?[bank.code] = session.snapshot()
        session.tick()
        if !session.isSubmitted {
            persist()
            refreshTimers()
        }
        return session
    }

    func persist() {
        do {
            try file.save(history)
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }
}

/// Active timed mock exam session state.
@MainActor @Observable final class MockSession {
    let id: UUID
    let bank: ExamBank
    let questions: [ExamQuestion]
    let optSeed: UInt32
    let timeLimitSeconds: Int

    private(set) var pos = 0
    private(set) var answers: [String: [String]] = [:]
    private(set) var flagged: Set<String> = []
    private(set) var remainingSeconds: Int
    /// Shift the exact deadline by time paused. Reusing the rounded display
    /// seconds would grant up to a second of extra time on every pause.
    private var pausedAt: ContinuousClock.Instant?
    var isPaused: Bool {
        get { pausedAt != nil }
        set {
            guard newValue != isPaused, !isSubmitted else { return }
            let instant = now()
            if let pausedAt {
                deadline += instant - pausedAt
                self.pausedAt = nil
            } else if instant >= deadline {
                submit()
            } else {
                pausedAt = instant
                remainingSeconds = secondsLeft()
            }
            saveChanges()
        }
    }
    private(set) var result: MockAttempt?
    // The clock keeps running while the app is suspended, so time away from the app still counts.
    private let now: () -> ContinuousClock.Instant
    private let wallNow: () -> Date
    private let onChange: ((MockDraft) -> Void)?
    private let signatures: [String: UInt32]
    private let onSubmit: (MockAttempt) -> Void
    private var deadline: ContinuousClock.Instant

    init(bank: ExamBank, questions: [ExamQuestion], timeLimitSeconds: Int, optSeed: UInt32 = .random(in: 1...UInt32.max),
         now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
         draft: MockDraft? = nil, wallNow: @escaping () -> Date = { .now },
         onChange: ((MockDraft) -> Void)? = nil,
         onSubmit: @escaping (MockAttempt) -> Void = { _ in }) {
        self.id = draft?.id ?? UUID()
        self.wallNow = wallNow
        self.onChange = onChange
        self.signatures = draft?.signatures ?? MockDraft.signatures(for: questions)
        self.bank = bank
        self.questions = questions
        self.timeLimitSeconds = timeLimitSeconds
        self.remainingSeconds = timeLimitSeconds
        self.optSeed = optSeed
        self.now = now
        self.onSubmit = onSubmit
        let instant = now()
        let seconds = draft?.secondsLeft(at: wallNow()) ?? Double(timeLimitSeconds)
        deadline = instant + .seconds(seconds)
        if let draft {
            answers = draft.answers
            flagged = draft.flagged
            pos = questions.firstIndex { $0.key == draft.currentKey } ?? 0
            pausedAt = draft.isPaused ? instant : nil
            remainingSeconds = Int(ceil(seconds))
        }
    }

    func snapshot() -> MockDraft {
        let left = (deadline - (pausedAt ?? now())).components
        let seconds = max(0, Double(left.seconds) + Double(left.attoseconds) / 1e18)
        return MockDraft(id: id, bankCode: bank.code, keys: questions.map(\.key), signatures: signatures,
                         currentKey: current?.key ?? "", optSeed: optSeed, timeLimitSeconds: timeLimitSeconds,
                         answers: answers, flagged: flagged, remaining: seconds,
                         runningSince: isPaused ? nil : wallNow().timeIntervalSince1970)
    }

    private func saveChanges() {
        if !isSubmitted { onChange?(snapshot()) }
    }

    /// Whole seconds to the deadline, rounded up as a countdown shows them.
    private func secondsLeft() -> Int {
        let left = (deadline - (pausedAt ?? now())).components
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
        saveChanges()
    }

    func toggleFlag() {
        guard !isSubmitted, let key = current?.key else { return }
        if flagged.contains(key) { flagged.remove(key) } else { flagged.insert(key) }
        saveChanges()
    }

    func go(to index: Int) {
        guard !isSubmitted, !questions.isEmpty else { return }
        pos = min(max(0, index), questions.count - 1)
        saveChanges()
    }

    func tick() {
        guard !isSubmitted, !isPaused else { return }
        remainingSeconds = secondsLeft()
        if remainingSeconds == 0 {
            _ = submit()
        }
    }

    @discardableResult
    func submit() -> MockAttempt {
        if let existing = result { return existing }
        if !isPaused { remainingSeconds = secondsLeft() }
        let elapsed = max(0, timeLimitSeconds - remainingSeconds)
        let attempt = MockExamEngine.grade(questions: questions, bank: bank, answers: answers,
                                           durationSeconds: elapsed, timeLimitSeconds: timeLimitSeconds,
                                           date: wallNow(), id: id)
        result = attempt
        onSubmit(attempt)
        return attempt
    }
}
