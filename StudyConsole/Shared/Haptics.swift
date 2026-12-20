import UIKit

/// Light, unobtrusive tactile feedback for study actions.
@MainActor enum Haptics {
    static func select() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func reveal() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func grade() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    static func verdict(correct: Bool) {
        UINotificationFeedbackGenerator().notificationOccurred(correct ? .success : .error)
    }
}
