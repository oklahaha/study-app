import Foundation
@testable import StudyConsole

enum Fixtures {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Hong_Kong")!
        return c
    }()

    /// 2026-01-15 10:00 in `calendar`.
    static let now = calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 10))!

    static func examQuestion(_ id: Int, domain: Int, needsReview: Bool = false) -> ExamQuestion {
        ExamQuestion(id: id, question: "Q\(id)", options: [ExamOption(label: "A", text: "a"), ExamOption(label: "B", text: "b")],
                     answers: ["A"], domain: domain, explanation: "E", reference: nil,
                     needsReview: needsReview, flags: [], source: nil, reviewNote: nil)
    }

    static func card(_ id: String, course: String = "COM6001", unit: String = "Lecture_1") -> Card {
        Card(id: id, front: "front \(id)", back: "back \(id)", course: course, unit: unit,
             topic: "", tag: "\(course)::\(unit)", deck: "\(course)_\(unit)")
    }

    /// A save file in a fresh temporary directory.
    static func tempSave<T>(_ name: String) -> SaveFile<T> {
        SaveFile(name: name, directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    }
}
