import Testing
@testable import StudyConsole

struct QuizRunTests {
    @Test func scoringIsAnExactSetMatch() {
        #expect(QuizRun.isCorrect(["C", "A"], ["A", "C"]))
        #expect(!QuizRun.isCorrect(["A"], ["A", "C"]))
        #expect(QuizRun.outcome(nil, answers: ["A"]) == .unanswered)
        #expect(QuizRun.outcome(["B"], answers: ["A"]) == .wrong)
        #expect(QuizRun.outcome(["A"], answers: ["A"]) == .right)
    }

    @Test func mergeOrderKeepsSavedOrderAndDealsNewKeysIn() {
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<50 {
            let order = QuizRun.mergeOrder(saved: ["3", "1", "9", "2"], bank: ["1", "2", "3", "4", "4"], using: &rng)
            #expect(order.sorted() == ["1", "2", "3", "4", "9"], "a repeated key is dealt once")
            #expect(order.filter { $0 != "4" } == ["3", "1", "9", "2"], "a key missing from this file keeps its place")
        }
    }

    @Test func keysFollowTheOrderThroughCutAndWrongOnly() {
        let order = ["3", "1", "2"]
        #expect(QuizRun.keys(order: order, cut: ["1", "3"], wrongOnly: false) { _ in .unanswered } == ["3", "1"])
        #expect(QuizRun.keys(order: order, cut: nil, wrongOnly: true) { _ in .right } == [])
        #expect(QuizRun.keys(order: order, cut: nil, wrongOnly: true) { $0 == "1" ? .wrong : .right } == ["1"])
    }

    @Test func tallyCountsOnlyTheGivenKeys() {
        let outcomes: [String: Outcome] = ["1": .right, "2": .wrong, "9": .wrong]
        let t = QuizRun.tally(["1", "2", "3"]) { outcomes[$0] ?? .unanswered }
        #expect(t.answered == 2)
        #expect(t.right == 1)
        #expect(t.wrong == 1)
    }

    // Exam sections (the web app's lib/domains.ts).

    func question(_ id: Int, domain: Int) -> ExamQuestion {
        ExamQuestion(id: id, question: "Q", options: [ExamOption(label: "A", text: "a"), ExamOption(label: "B", text: "b")],
                     answers: ["A"], domain: domain, explanation: "", reference: nil, needsReview: false, flags: [],
                     source: nil, reviewNote: nil)
    }

    @Test func sectionsCutTheBank() {
        let q = [question(1, domain: 3), question(2, domain: 1), question(3, domain: 3)]
        #expect(Sections.cut(q, sections: []) == nil)
        #expect(Sections.cut(q, sections: [3]) == ["1", "3"])
        #expect(Sections.cut(q, sections: [99]) == nil, "a selection matching nothing means the whole bank")
    }

    @Test func domainsCarryTheRealExamWeights() {
        #expect(ExamBank.pmle.domains.map(\.weight) == [13, 16, 21, 20, 18, 13])
        #expect(ExamBank.aif.domains.map(\.weight) == [20, 24, 28, 14, 14])
    }

    @Test(arguments: [ExamBank.pmle, ExamBank.aif])
    func everyQuestionHasARealSectionAndNoSectionIsEmpty(bank: ExamBank) throws {
        let questions = try ContentLoader.load([ExamQuestion].self, file: bank.file)
        let ids = Set(bank.domains.map(\.id))
        for q in questions {
            #expect(ids.contains(q.domain), "Q\(q.id) has domain \(q.domain), which is not a section of \(bank.code)")
        }
        for d in bank.domains {
            #expect(questions.contains { $0.domain == d.id }, "section \(d.id) (\(d.name)) has no questions")
        }
    }
}
