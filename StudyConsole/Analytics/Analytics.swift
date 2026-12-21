import Foundation

nonisolated struct DomainReadiness: Identifiable, Equatable, Sendable {
    let domainId: Int
    let name: String
    let weight: Int
    let answered: Int
    let right: Int
    let total: Int

    var id: Int { domainId }
    var percent: Int? { answered == 0 ? nil : Int((Double(right) / Double(answered) * 100).rounded()) }
}

nonisolated struct ExamReadiness: Equatable, Sendable {
    let bankCode: String
    let bankTitle: String
    let answered: Int
    let total: Int
    let rawPercent: Int?
    let weightedPercent: Int?
    let domains: [DomainReadiness]

    var attemptedSections: Int { domains.count { $0.answered > 0 } }
    var unattemptedDomainIds: [Int] {
        domains.filter { $0.answered == 0 && $0.total > 0 }.map(\.domainId)
    }

    /// Wait for enough practice in each section before recommending a drill.
    var weakDomains: [DomainReadiness] {
        domains
            .filter { $0.answered >= 5 && ($0.percent ?? passMark) < passMark }
            .sorted { $0.weight != $1.weight ? $0.weight > $1.weight : ($0.percent ?? 0) < ($1.percent ?? 0) }
    }

    var weakDomainIds: [Int] { weakDomains.map(\.domainId) }
}

nonisolated struct SRSMaturity: Equatable, Sendable {
    let fresh: Int
    let learning: Int
    let young: Int
    let mature: Int
    var total: Int { fresh + learning + young + mature }
}

nonisolated struct ForecastDay: Identifiable, Equatable, Sendable {
    let date: Date
    let key: String
    let dueCount: Int
    var id: String { key }
}

nonisolated struct LeechCard: Identifiable, Equatable, Sendable {
    let card: Card
    let lapses: Int
    let ease: Double
    let interval: Int
    var id: String { card.id }
}

/// Pure offline study analytics derived from existing quiz answers, SRS states, and activity logs.
nonisolated enum StudyAnalytics {
    static func examReadiness(bank: ExamBank, questions: [ExamQuestion], outcome: (String) -> Outcome) -> ExamReadiness {
        var byDomain: [Int: [ExamQuestion]] = [:]
        for q in questions { byDomain[q.domain, default: []].append(q) }

        var totalAnswered = 0
        var totalRight = 0
        var weightedSum = 0.0
        var weightCovered = 0.0

        let domainRows: [DomainReadiness] = bank.domains.map { d in
            let qs = byDomain[d.id] ?? []
            let tally = QuizRun.tally(qs.map(\.key), outcome: outcome)
            totalAnswered += tally.answered
            totalRight += tally.right
            if tally.answered > 0 {
                weightedSum += (Double(tally.right) / Double(tally.answered)) * Double(d.weight)
                weightCovered += Double(d.weight)
            }
            return DomainReadiness(domainId: d.id, name: d.name, weight: d.weight,
                                   answered: tally.answered, right: tally.right, total: qs.count)
        }

        let rawPercent = totalAnswered == 0 ? nil : Int((Double(totalRight) / Double(totalAnswered) * 100).rounded())
        let weightedPercent = weightCovered == 0 ? nil : Int((weightedSum / weightCovered * 100).rounded())

        return ExamReadiness(bankCode: bank.code, bankTitle: bank.title, answered: totalAnswered,
                             total: questions.count, rawPercent: rawPercent, weightedPercent: weightedPercent,
                             domains: domainRows)
    }

    static func srsMaturity(cards: [Card], states: [String: CardState]) -> SRSMaturity {
        var fresh = 0, learning = 0, young = 0, mature = 0
        for card in cards {
            guard let s = states[card.id], s.phase != .new else {
                fresh += 1
                continue
            }
            switch s.phase {
            case .new: fresh += 1
            case .learning, .relearning: learning += 1
            case .review:
                if SRS.isMature(s) { mature += 1 } else { young += 1 }
            }
        }
        return SRSMaturity(fresh: fresh, learning: learning, young: young, mature: mature)
    }

    /// Reviews falling due on each of the next `days` days (day 0 includes already-overdue reviews).
    static func reviewForecast(cards: [Card], states: [String: CardState], days: Int = 7, now: Date,
                               calendar: Calendar = .current) -> [ForecastDay] {
        guard days > 0 else { return [] }
        let startToday = calendar.startOfDay(for: now)
        var counts = Array(repeating: 0, count: days)

        for card in cards {
            guard let s = states[card.id], s.phase == .review else { continue }
            let dueDay = calendar.startOfDay(for: s.due)
            let diff = calendar.dateComponents([.day], from: startToday, to: dueDay).day ?? 0
            if diff <= 0 {
                counts[0] += 1
            } else if diff < days {
                counts[diff] += 1
            }
        }

        return (0..<days).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: startToday) else { return nil }
            return ForecastDay(date: date, key: SRS.dayKey(date, calendar: calendar), dueCount: counts[offset])
        }
    }

    /// Cards with at least `minLapses` lapses, sorted hardest first.
    static func leeches(cards: [Card], states: [String: CardState], minLapses: Int = 2, limit: Int = 15) -> [LeechCard] {
        cards.compactMap { card -> LeechCard? in
            guard let s = states[card.id], s.lapses >= minLapses else { return nil }
            return LeechCard(card: card, lapses: s.lapses, ease: s.ease, interval: s.interval)
        }
        .sorted { a, b in
            if a.lapses != b.lapses { return a.lapses > b.lapses }
            if a.ease != b.ease { return a.ease < b.ease }
            return a.card.id < b.card.id
        }
        .prefix(limit)
        .map { $0 }
    }
}
