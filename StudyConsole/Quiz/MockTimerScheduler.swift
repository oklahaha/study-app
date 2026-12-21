import ActivityKit
import Foundation
import OSLog
import UserNotifications

/// The notification and Lock Screen timer share one deadline, independent of the daily study reminder.
nonisolated struct MockTimerPlan: Equatable {
    let attributes: MockTimerAttributes
    let deadline: Date

    init?(_ draft: MockDraft, at now: Date) {
        let seconds = draft.secondsLeft(at: now)
        guard !draft.isPaused, seconds > 0, draft.isValid else { return nil }
        attributes = MockTimerAttributes(draftID: draft.id, bankCode: draft.bankCode,
                                         timeLimitSeconds: draft.timeLimitSeconds)
        deadline = now.addingTimeInterval(seconds)
    }

    static func identifier(for code: String) -> String { "mock-expiry-\(code)" }

    func notification(authorization: UNAuthorizationStatus, at now: Date) -> UNNotificationRequest? {
        guard [.authorized, .provisional, .ephemeral].contains(authorization), deadline > now else { return nil }
        let content = UNMutableNotificationContent()
        content.title = "\(attributes.bankCode) mock · Time’s up"
        content.body = "Open Study Console to see your score."
        content.sound = .default
        content.userInfo = ["mockID": attributes.draftID.uuidString]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: deadline.timeIntervalSince(now), repeats: false)
        return UNNotificationRequest(identifier: Self.identifier(for: attributes.bankCode), content: content, trigger: trigger)
    }
}

@MainActor final class MockTimerScheduler {
    private var alerts: Task<Void, Never>?
    private var activities: Task<Void, Never>?

    func refresh(_ drafts: [String: MockDraft]) {
        let now = Date.now
        let plans = drafts.compactMapValues { MockTimerPlan($0, at: now) }
        let center = UNUserNotificationCenter.current()
        alerts?.cancel()
        let inactive = [ExamBank.pmle.code, ExamBank.aif.code].filter { plans[$0] == nil }
        if !inactive.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: inactive.map(MockTimerPlan.identifier))
        }
        if !plans.isEmpty {
            alerts = Task {
                let status = await center.notificationSettings().authorizationStatus
                guard !Task.isCancelled else { return }
                Self.scheduleAlerts(plans, status: status, center: center)
            }
        }

        // End and request in order so a rapid pause/resume can't race a previous end.
        let previous = activities
        activities = Task {
            await previous?.value
            await Self.syncActivities(plans)
        }
    }

    /// Enqueue together on the main actor. A pause or discard must win over an earlier refresh.
    private static func scheduleAlerts(_ plans: [String: MockTimerPlan], status: UNAuthorizationStatus,
                                       center: UNUserNotificationCenter) {
        for (code, plan) in plans {
            if let request = plan.notification(authorization: status, at: .now) {
                center.add(request)
            } else {
                center.removePendingNotificationRequests(withIdentifiers: [MockTimerPlan.identifier(for: code)])
            }
        }
    }

    private static func syncActivities(_ plans: [String: MockTimerPlan]) async {
        var needed = plans
        for activity in Activity<MockTimerAttributes>.activities {
            let code = activity.attributes.bankCode
            if let plan = needed[code], activity.attributes == plan.attributes,
               abs(activity.content.state.deadline.timeIntervalSince(plan.deadline)) < 0.5 {
                needed[code] = nil
            } else {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        guard !needed.isEmpty, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        for plan in needed.values where plan.deadline > .now {
            let state = MockTimerAttributes.ContentState(deadline: plan.deadline)
            do {
                _ = try Activity.request(attributes: plan.attributes,
                                         content: ActivityContent(state: state, staleDate: plan.deadline))
            } catch {
                Logger(subsystem: "com.oklahaha.StudyConsole", category: "MockTimer")
                    .error("Failed to start mock countdown: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
