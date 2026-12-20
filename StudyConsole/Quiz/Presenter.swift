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

    /// Matches English and Traditional Chinese option references so shuffled letters stay consistent:
    /// - "Option B", "options A and C", "Option A AND B"
    /// - "Why not A:", "Why not B and D:"
    /// - "(D)", "(B, C)" and "B (Vertex AI)" (ignoring maths like P(A) and lowercase)
    /// - "選項 A", "選項 C 和 D", "選項 A、B", "選項 A 或 B", "選項（A 和 C）"
    /// - "（A 和 C）", "為什麼選擇 B？"
    private static let optionRef: NSRegularExpression = {
        let enLetters = #"[A-F](?:\s*(?:,|&|/|(?i:and|or))\s*[A-F])*"#
        let zhLetters = #"[A-F](?:\s*(?:[、,，/&]|和|及|與|或|(?i:and|or))\s*[A-F])*"#
        let patterns = [
            #"\b(?i:options?)\s+("# + enLetters + #")(?![A-Za-z0-9])"#,
            #"\b(?i:why\s+not)\s+("# + enLetters + #")(?=\s*[:：,\.\?？]|$)"#,
            #"(?<![A-Za-z0-9])\(("# + enLetters + #")\)"#,
            #"(?<![A-Za-z0-9])("# + enLetters + #")(?= \()"#,
            #"選項\s*("# + zhLetters + #")(?![A-Za-z0-9])"#,
            #"(?:選擇|不選|答案[為是]?)\s*("# + zhLetters + #")(?![A-Za-z0-9])"#,
            #"（("# + zhLetters + #")）"#,
        ]
        return try! NSRegularExpression(pattern: patterns.joined(separator: "|"))
    }()

    /// Matches standalone uppercase option letters inside a captured reference list, so words like "AND"
    /// or lowercase "and" are never corrupted.
    private static let standaloneLetter = try! NSRegularExpression(pattern: #"(?<![A-Za-z])[A-F](?![A-Za-z])"#)

    /// Remaps cited option letters to the shown letters in one pass, so A↔C swaps can't collide.
    /// Other bare capitals ("A model…") and lowercase letters are left alone.
    static func remapExplanation(_ text: String, _ origToDisplay: [String: String]) -> String {
        let ns = text as NSString
        var out = ""
        var last = 0
        for match in optionRef.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let groupRange = (1..<match.numberOfRanges)
                .map(match.range(at:))
                .first { $0.location != NSNotFound }!
            out += ns.substring(with: NSRange(location: last, length: groupRange.location - last))
            let slice = ns.substring(with: groupRange)
            out += remapLetters(in: slice, origToDisplay)
            last = groupRange.location + groupRange.length
        }
        return out + ns.substring(from: last)
    }

    private static func remapLetters(in slice: String, _ origToDisplay: [String: String]) -> String {
        let ns = slice as NSString
        var out = ""
        var last = 0
        for match in standaloneLetter.matches(in: slice, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: match.range.location - last))
            let letter = ns.substring(with: match.range)
            out += origToDisplay[letter] ?? letter
            last = match.range.location + match.range.length
        }
        return out + ns.substring(from: last)
    }
}
