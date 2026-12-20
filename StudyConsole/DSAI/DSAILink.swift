import Foundation

/// Data-driven cross-linking between DSAI revision notes, flashcards, and MCQs.
/// Derives matches dynamically from course/unit labels without hardcoding course names.
nonisolated enum DSAILink {
    private static let unitTokenRegex = try! NSRegularExpression(
        pattern: #"(?:week|lecture|chapter|ch|module|lab|tut|tutorial|m|w)[\s_\-]*0*([0-9]+[a-z]?)"#,
        options: [.caseInsensitive])

    /// Normalizes labels like "Week 8", "Lecture_08", "Chapter 4A", "Module 2b" to a comparable token ("8", "4a", "2b").
    static func normalizedUnitToken(_ text: String) -> String? {
        let ns = text as NSString
        guard let m = unitTokenRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return ns.substring(with: m.range(at: 1)).lowercased()
    }

    /// Maps a revision note to the matching `DeckFilter` in `items` (cards or MCQs).
    /// Falls back to the whole course for revision pages or units not yet present in the deck.
    static func filter<T: Filed>(for note: Note, in items: [T]) -> DeckFilter {
        let courseItems = items.filter { $0.course == note.course }
        guard !courseItems.isEmpty else { return DeckFilter() }

        let units = Array(Set(courseItems.map(\.unit))).sorted()
        if let token = normalizedUnitToken(note.unitLabel) {
            let exact = units.filter { normalizedUnitToken($0) == token }
            if !exact.isEmpty {
                return DeckFilter(units: exact.map { Deck.unitKey(note.course, $0) })
            }
            // Handles cases like "Week 8" <-> "Lecture_8A".
            let prefixed = units.filter {
                guard let u = normalizedUnitToken($0) else { return false }
                return u.hasPrefix(token) && u.dropFirst(token.count).allSatisfy(\.isLetter)
            }
            if !prefixed.isEmpty {
                return DeckFilter(units: prefixed.map { Deck.unitKey(note.course, $0) })
            }
        }
        return DeckFilter(courses: [note.course])
    }

    /// Finds the best matching revision note for a flashcard or MCQ's `(course, unit)`.
    static func note(forCourse course: String, unit: String, in notes: [Note]) -> Note? {
        let courseNotes = notes.filter { $0.course == course }
        guard !courseNotes.isEmpty, let target = normalizedUnitToken(unit) else { return nil }

        let exact = courseNotes.filter { normalizedUnitToken($0.unitLabel) == target }
        if !exact.isEmpty {
            // Prefer primary lectures over supplements if two share the same number (e.g. Chapter 7 vs Supplement).
            return exact.first { !$0.unitLabel.localizedCaseInsensitiveContains("supplement") } ?? exact.first
        }

        // Handles "Lecture_8A" -> "Week 8".
        let digits = String(target.prefix(while: \.isNumber))
        guard !digits.isEmpty, digits != target else { return nil }
        return courseNotes.first { normalizedUnitToken($0.unitLabel) == digits }
    }

    private static let latexCommandWrap = try! NSRegularExpression(pattern: #"\\(?:boldsymbol|mathbf|mathrm|text|mathit)\{([^{}]+)\}"#)

    /// Cleans inline `\( ... \)` LaTeX markers in note headings for plain native SwiftUI menu labels.
    static func plainHeading(_ text: String) -> String {
        var out = text
            .replacingOccurrences(of: #"\("#, with: "")
            .replacingOccurrences(of: #"\)"#, with: "")
        let ns = out as NSString
        out = latexCommandWrap.stringByReplacingMatches(in: out, range: NSRange(location: 0, length: ns.length), withTemplate: "$1")
        return out
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
