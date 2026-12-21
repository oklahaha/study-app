import ActivityKit
import Foundation

/// No questions or answers leave the app. The system renders the clock from these dates.
nonisolated struct MockTimerAttributes: ActivityAttributes, Equatable {
    let draftID: UUID
    let bankCode: String
    let timeLimitSeconds: Int

    struct ContentState: Codable, Hashable {
        let deadline: Date
    }
}
