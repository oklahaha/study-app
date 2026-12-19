import Foundation

/// Study actions per local day ("2026-01-15" -> 7): a flashcard graded or a question checked.
nonisolated struct ActivityLog: Codable, Equatable, Sendable {
    var days: [String: Int] = [:]

    mutating func record(_ date: Date, calendar: Calendar = .current) {
        days[SRS.dayKey(date, calendar: calendar), default: 0] += 1
    }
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
}
