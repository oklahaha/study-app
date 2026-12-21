import Foundation

/// A portable checkpoint. Use elapsed wall time only between processes. Inside a
/// session the monotonic clock handles suspension and clock changes.
nonisolated struct MockDraft: Codable, Equatable, Sendable, Identifiable {
    let id: UUID
    let bankCode: String
    let keys: [String]
    let signatures: [String: UInt32]
    let currentKey: String
    let optSeed: UInt32
    let timeLimitSeconds: Int
    let answers: [String: [String]]
    let flagged: Set<String>
    let remaining: TimeInterval
    let runningSince: TimeInterval?

    var isPaused: Bool { runningSince == nil }

    static func start(bank: ExamBank, questions: [ExamQuestion], timeLimitSeconds: Int, at date: Date = .now) -> MockDraft {
        MockDraft(id: UUID(), bankCode: bank.code, keys: questions.map(\.key), signatures: signatures(for: questions),
                  currentKey: questions.first?.key ?? "", optSeed: .random(in: 1...UInt32.max),
                  timeLimitSeconds: timeLimitSeconds, answers: [:], flagged: [],
                  remaining: Double(timeLimitSeconds), runningSince: date.timeIntervalSince1970)
    }

    func secondsLeft(at date: Date) -> TimeInterval {
        let elapsed = runningSince.map { max(0, date.timeIntervalSince1970 - $0) } ?? 0
        return max(0, remaining - elapsed)
    }

    func statusLabel(at date: Date) -> String {
        if isPaused { return "Paused" }
        return secondsLeft(at: date) > 0 ? "Running" : "Time’s up"
    }

    /// Changing an explanation is harmless. Changing the stem, choices, key or
    /// section could change what an already selected answer means.
    static func signatures(for questions: [ExamQuestion]) -> [String: UInt32] {
        var result: [String: UInt32] = [:]
        for q in questions {
            let fields = [String(q.domain), q.question] + q.options.flatMap { [$0.label, $0.text] } + q.answers.sorted()
            result[q.key] = Hash.fnv1a(fields.joined(separator: "\u{0}"))
        }
        return result
    }

    var isValid: Bool {
        let ids = Set(keys)
        return (1...1000).contains(keys.count) && ids.count == keys.count && ids.contains(currentKey)
            && Set(signatures.keys) == ids && flagged.isSubset(of: ids) && Set(answers.keys).isSubset(of: ids)
            && (1...86_400).contains(timeLimitSeconds) && (0...Double(timeLimitSeconds)).contains(remaining)
            && answers.values.allSatisfy { !$0.isEmpty && $0.count <= 26 && Set($0).count == $0.count }
    }

    /// A partial content copy must never shorten an exam or silently regrade it.
    func resolve(in questions: [ExamQuestion]) -> [ExamQuestion]? {
        guard isValid else { return nil }
        let lookup = Dictionary(questions.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = keys.compactMap { lookup[$0] }
        guard ordered.count == keys.count, Self.signatures(for: ordered) == signatures else { return nil }
        for q in ordered {
            guard q.isUsable, (answers[q.key] ?? []).allSatisfy(q.optionLabels.contains) else { return nil }
        }
        return ordered
    }
}
