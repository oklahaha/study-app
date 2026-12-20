import Foundation
import UserNotifications

nonisolated struct ReminderPlanItem: Equatable, Sendable {
    let fireDate: Date
    let count: Int
}

/// The daily reminder: one local notification per day for the next two weeks, each saying how many
/// flashcards that day's queue would hold, and none on a day with nothing to study.
nonisolated enum Reminder {
    static let horizonDays = 14

    /// Starts today if the reminder time is still ahead, otherwise tomorrow.
    static func plan(from now: Date, hour: Int, minute: Int, calendar: Calendar = .current,
                     count: (Date) -> Int) -> [ReminderPlanItem] {
        let today = calendar.startOfDay(for: now)
        let todayAt = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: today)
        let first = (todayAt.map { $0 > now } ?? false) ? 0 : 1
        return (first..<first + horizonDays).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fire = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { return nil }
            let n = count(fire)
            return n > 0 ? ReminderPlanItem(fireDate: fire, count: n) : nil
        }
    }

    static func body(_ count: Int) -> String {
        count == 1 ? "1 flashcard to study" : "\(count) flashcards to study"
    }
}

enum ReminderScheduler {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    /// Replaces every pending reminder (the only notifications the app schedules) with `plan`. It never
    /// suspends, so overlapping calls can't interleave: the center applies them in call order, and the last wins.
    static func reschedule(_ plan: [ReminderPlanItem], calendar: Calendar = .current) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for item in plan {
            let content = UNMutableNotificationContent()
            content.title = "Study Console"
            content.body = Reminder.body(item.count)
            content.sound = .default
            let when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: item.fireDate)
            let request = UNNotificationRequest(identifier: "reminder-\(SRS.dayKey(item.fireDate, calendar: calendar))",
                                                content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false))
            center.add(request)
        }
    }
}
