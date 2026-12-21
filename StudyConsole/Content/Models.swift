import Foundation

// Mirrors the web app's lib/questions.ts, lib/cards.ts, lib/mcq.ts and lib/notes.ts.

nonisolated struct ExamOption: Codable, Hashable, Sendable {
    let label: String
    let text: String
}

/// A PMLE or AIF-C01 question. `id` is the dump's own question number (AIF has gaps).
nonisolated struct ExamQuestion: Codable, Identifiable, Sendable {
    let id: Int
    let question: String
    let options: [ExamOption]
    let answers: [String]
    let domain: Int
    let explanation: String
    let reference: String?
    let needsReview: Bool
    let flags: [String]
    let source: String?
    let reviewNote: String?
}

nonisolated struct Card: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let front: String
    let back: String
    let course: String
    let unit: String
    let topic: String
    let tag: String
    let deck: String
}

nonisolated struct McqOption: Codable, Hashable, Sendable {
    let label: String
    let text: String
    let explanation: String
}

nonisolated struct Mcq: Codable, Identifiable, Sendable {
    let id: String
    let question: String
    let options: [McqOption]
    let answers: [String]
    let hint: String
    let course: String
    let unit: String
    let deck: String
}

nonisolated struct NoteHeading: Codable, Hashable, Sendable {
    let id: String
    let text: String
}

nonisolated struct Note: Codable, Identifiable, Sendable {
    let slug: String
    let course: String
    let courseTitle: String
    let unitLabel: String
    let title: String
    let meta: String
    let headings: [NoteHeading]
    let html: String
    var id: String { slug }
}

/// What both quizzes need from an item. Progress is keyed by `key`, never by position.
nonisolated protocol Quizzable: Identifiable, Sendable {
    var key: String { get }
    var answers: [String] { get }
    var optionLabels: [String] { get }
}

nonisolated extension Quizzable {
    /// Each displayed letter A–Z must identify exactly one option. Repeated answer
    /// labels would make the required pick count disagree with exact-set scoring.
    var isUsable: Bool {
        let labels = optionLabels
        let unique = Set(labels)
        return (2...26).contains(labels.count) && unique.count == labels.count
            && !answers.isEmpty && Set(answers).count == answers.count && answers.allSatisfy(unique.contains)
    }
}

nonisolated extension ExamQuestion: Quizzable {
    var key: String { String(id) }
    var optionLabels: [String] { options.map(\.label) }
}

nonisolated extension Mcq: Quizzable {
    var key: String { id }
    var optionLabels: [String] { options.map(\.label) }
}
