import Foundation

/// One question's option arrangement. `order[position]` is the original option index, and the
/// option at `position` is shown with the letter "A", "B", … for that position.
nonisolated struct Shuffle: Equatable, Sendable {
    let order: [Int]
    let origToDisplay: [String: String]
    let displayToOrig: [String: String]
}

/// The option shuffle of the web app's lib/present.ts (exams) and lib/mcq-present.ts (DSAI).
/// Answers stay in original labels; only the view is relabelled.
nonisolated enum Presenter {
    static func shuffle(labels: [String], key: UInt32) -> Shuffle {
        let order = Hash.permute(labels.count, key: key)
        var origToDisplay: [String: String] = [:]
        var displayToOrig: [String: String] = [:]
        for (position, original) in order.enumerated() {
            let display = String(UnicodeScalar(UInt8(65 + position)))
            origToDisplay[labels[original]] = display
            displayToOrig[display] = labels[original]
        }
        return Shuffle(order: order, origToDisplay: origToDisplay, displayToOrig: displayToOrig)
    }

    static func examKey(id: Int, seed: UInt32) -> UInt32 {
        UInt32(truncatingIfNeeded: id &* 2654435761) ^ seed
    }

    static func mcqKey(id: String, seed: UInt32) -> UInt32 {
        Hash.fnv1a(id) ^ seed
    }

    private static let optionRef = try! NSRegularExpression(
        pattern: #"\b(options?\s+)([A-E](?:\s*(?:,|and|&|or|/)\s*[A-E])*)"#, options: [.caseInsensitive])

    /// Remaps "Option B", "options A and C", "A/B" to the shown letters in one pass, so A↔C swaps
    /// can't collide. Bare capitals ("A model…") and lowercase letters are left alone.
    static func remapExplanation(_ text: String, _ origToDisplay: [String: String]) -> String {
        let ns = text as NSString
        var out = ""
        var last = 0
        for match in optionRef.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let letters = match.range(at: 2)
            out += ns.substring(with: NSRange(location: last, length: letters.location - last))
            for c in ns.substring(with: letters) {
                let s = String(c)
                out += "ABCDE".contains(c) ? origToDisplay[s] ?? s : s
            }
            last = letters.location + letters.length
        }
        return out + ns.substring(from: last)
    }
}
