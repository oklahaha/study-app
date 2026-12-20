import Foundation

/// Study actions per local day ("2026-01-15" -> 7): a flashcard graded or a question checked.
nonisolated struct ActivityLog: Codable, Equatable, Sendable {
    var days: [String: Int] = [:]

    mutating func record(_ date: Date, calendar: Calendar = .current) {
        days[SRS.dayKey(date, calendar: calendar), default: 0] += 1
    }

    mutating func undo(_ date: Date, calendar: Calendar = .current) {
        let key = SRS.dayKey(date, calendar: calendar)
        guard let current = days[key] else { return }
        if current <= 1 {
            days.removeValue(forKey: key)
        } else {
            days[key] = current - 1
        }
    }
}

nonisolated struct DayActivity: Identifiable, Equatable, Sendable {
    let date: Date
    let key: String
    let count: Int
    var id: String { key }
}

nonisolated enum Streak {
    /// Consecutive days with at least one study action. Until today ends, not having studied yet
    /// today doesn't break it: the count then runs back from yesterday.
    static func current(_ log: ActivityLog, now: Date, calendar: Calendar = .current) -> Int {
        func studied(_ day: Date) -> Bool { (log.days[SRS.dayKey(day, calendar: calendar)] ?? 0) > 0 }
        var day = calendar.startOfDay(for: now)
        if !studied(day) { day = calendar.date(byAdding: .day, value: -1, to: day)! }
        var count = 0
        while studied(day) {
            count += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }

    /// Longest consecutive run of studied days anywhere in the log.
    static func longest(_ log: ActivityLog, calendar: Calendar = .current) -> Int {
        let activeDates = log.days.compactMap { key, count -> Date? in
            guard count > 0 else { return nil }
            let parts = key.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        }.sorted()
        guard !activeDates.isEmpty else { return 0 }

        var best = 1
        var run = 1
        for i in 1..<activeDates.count {
            let expected = calendar.date(byAdding: .day, value: 1, to: activeDates[i - 1])
            if expected == activeDates[i] {
                run += 1
                best = max(best, run)
            } else if activeDates[i] != activeDates[i - 1] {
                run = 1
            }
        }
        return best
    }

    /// The trailing `count` local days ending today, oldest first.
    static func lastDays(_ log: ActivityLog, count: Int, now: Date, calendar: Calendar = .current) -> [DayActivity] {
        guard count > 0 else { return [] }
        let today = calendar.startOfDay(for: now)
        return (0..<count).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let key = SRS.dayKey(date, calendar: calendar)
            return DayActivity(date: date, key: key, count: log.days[key] ?? 0)
        }
    }
}
