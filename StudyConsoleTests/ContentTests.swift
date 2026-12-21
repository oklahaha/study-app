import Foundation
import Testing
@testable import StudyConsole

struct ContentTests {
    @Test func decodesEveryBundledFile() throws {
        #expect(try !ContentLoader.load([ExamQuestion].self, file: "questions.json").isEmpty)
        #expect(try !ContentLoader.load([ExamQuestion].self, file: "aif-questions.json").isEmpty)
        #expect(try !ContentLoader.load([Card].self, file: "cards.json").isEmpty)
        #expect(try !ContentLoader.load([Mcq].self, file: "dsai-questions.json").isEmpty)
        #expect(try !ContentLoader.load([Note].self, file: "notes.json").isEmpty)
    }

    @Test func idsAreUnique() throws {
        let ids: [String: [String]] = [
            "questions.json": try ContentLoader.load([ExamQuestion].self, file: "questions.json").map(\.key),
            "aif-questions.json": try ContentLoader.load([ExamQuestion].self, file: "aif-questions.json").map(\.key),
            "cards.json": try ContentLoader.load([Card].self, file: "cards.json").map(\.id),
            "dsai-questions.json": try ContentLoader.load([Mcq].self, file: "dsai-questions.json").map(\.id),
            "notes.json": try ContentLoader.load([Note].self, file: "notes.json").map(\.id),
        ]
        for (file, list) in ids {
            #expect(Set(list).count == list.count, "\(file) has duplicate ids")
        }
    }

    @Test func malformedFileNamesTheFile() {
        let error = #expect(throws: ContentError.self) {
            try ContentLoader.decode([Card].self, from: Data("[{".utf8), file: "cards.json")
        }
        guard case .malformed(file: "cards.json", _)? = error else {
            Issue.record("expected .malformed for cards.json, got \(String(describing: error))")
            return
        }
    }

    @Test func missingFileIsReported() {
        #expect(throws: ContentError.missing(file: "nope.json")) {
            try ContentLoader.load([Card].self, file: "nope.json")
        }
    }

    @Test func usableNeedsTwoOptionsAndRealAnswers() {
        func question(_ labels: [String], answers: [String]) -> ExamQuestion {
            ExamQuestion(id: 1, question: "Q", options: labels.map { ExamOption(label: $0, text: $0) },
                         answers: answers, domain: 1, explanation: "", reference: nil, needsReview: false,
                         flags: [], source: nil, reviewNote: nil)
        }
        #expect(!question(["A", "B", "C", "D"], answers: ["E"]).isUsable)
        #expect(!question(["A"], answers: ["A"]).isUsable)
        #expect(!question(["A", "B"], answers: []).isUsable)
        #expect(!question(["A", "A"], answers: ["A"]).isUsable)
        #expect(!question(["A", "B"], answers: ["A", "A"]).isUsable)
        #expect(!question((1...200).map(String.init), answers: ["1"]).isUsable)
        #expect(question(["A", "B", "C", "D"], answers: ["B"]).isUsable)
    }

    @Test func optionalExamFieldsDecode() throws {
        let json = #"""
        [{"id": 1, "question": "Q", "options": [{"label": "A", "text": "a"}, {"label": "B", "text": "b"}],
          "answers": ["A"], "domain": 1, "explanation": "E", "needsReview": false, "flags": []}]
        """#
        let q = try #require(try ContentLoader.decode([ExamQuestion].self, from: Data(json.utf8), file: "t.json").first)
        #expect(q.source == nil)
        #expect(q.reference == nil)
        #expect(q.reviewNote == nil)
    }
}
