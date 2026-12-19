import Foundation
import Testing
@testable import StudyConsole

/// A quiz item with four options; "5" is a "choose two".
private struct Q: Quizzable {
    let id: String
    var answers: [String] { id == "5" ? ["A", "C"] : ["A"] }
    var key: String { id }
    var optionLabels: [String] { ["A", "B", "C", "D"] }
}

private func items(_ n: Int) -> [Q] { (1...n).map { Q(id: String($0)) } }

@MainActor
struct QuizStoreTests {
    let file: SaveFile<QuizSave> = Fixtures.tempSave("quiz")

    /// Sections stand in for keys here: a filter with sections [1, 3] cuts the run to keys "1" and "3".
    fileprivate func store(_ list: [Q] = items(5), onStudyAction: @escaping () -> Void = {}) -> QuizStore<Q> {
        QuizStore(items: list, save: file, cut: { $0.sections.isEmpty ? nil : Set($0.sections.map(String.init)) },
                  onStudyAction: onStudyAction)
    }

    fileprivate func open(_ s: QuizStore<Q>, _ key: String) {
        s.go(to: s.run.firstIndex(of: key)!)
    }

    fileprivate func answer(_ s: QuizStore<Q>, _ key: String, _ picks: [String]) {
        open(s, key)
        if s.isRevealed { s.tryAgain() }
        picks.forEach(s.select)
        s.check()
    }

    @Test func selectAndCheck() {
        var actions = 0
        let s = store { actions += 1 }

        open(s, "1")
        s.select("A")
        s.select("B")
        #expect(s.pending == ["B"], "a single answer replaces")
        #expect(s.canCheck)
        s.check()
        #expect(s.outcome(for: "1") == .wrong)
        #expect(s.isRevealed)
        #expect(actions == 1)

        open(s, "5")
        s.select("A")
        #expect(!s.canCheck, "a choose-two waits for both picks")
        s.select("C")
        s.select("C")
        #expect(s.pending == ["A"], "a multi answer toggles")
        s.select("C")
        s.check()
        #expect(s.outcome(for: "5") == .right)
        #expect(actions == 2)
        s.select("B")
        #expect(s.answer(for: "5") == ["A", "C"], "picks are ignored once revealed")
    }

    @Test func tryAgainClears() {
        let s = store()
        answer(s, "1", ["B"])
        s.tryAgain()
        #expect(s.outcome(for: "1") == .unanswered)
        #expect(!s.isRevealed)
    }

    @Test func wrongOnlyIsASnapshot() {
        let s = store()
        answer(s, "1", ["B"])
        answer(s, "2", ["A"])
        s.setWrongOnly(true)
        #expect(s.run == ["1"])
        #expect(s.pos == 0)
        #expect(!s.isRevealed, "an old wrong answer is shown fresh")

        s.select("A")
        s.check()
        #expect(s.run == ["1"], "a question answered right stays until the run is rebuilt")
        #expect(s.outcome(for: "1") == .right)
        #expect(s.isRevealed)

        s.setWrongOnly(false)
        s.setWrongOnly(true)
        #expect(s.run == [])
        #expect(s.current == nil)
    }

    @Test func chooseTwoInWrongOnly() throws {
        try file.save(QuizSave(answers: ["5": ["A"]]))
        let s = store()
        #expect(s.outcome(for: "5") == .wrong, "half right is wrong")
        #expect(s.wrongCount == 1)

        s.setWrongOnly(true)
        #expect(s.run == ["5"])
        s.select("C")
        #expect(!s.canCheck)
        s.select("A")
        #expect(s.canCheck)
        s.check()
        #expect(s.outcome(for: "5") == .right)
    }

    @Test func reopensWhereItLeftOff() {
        let s = store()
        answer(s, "2", ["A"]) // a single-answer item: the shuffle decides what sits at position 3
        s.go(to: 3)
        let key = s.current!.key

        let again = store()
        #expect(again.current?.key == key)
        #expect(again.answer(for: "2") == ["A"])
        #expect(again.optSeed == s.optSeed)
        #expect(again.optSeed != 0)
    }

    @Test func bankGrowsKeepsPlace() {
        let s = store()
        answer(s, "2", ["A"])
        open(s, "3")

        let grown = store(items(6))
        #expect(grown.current?.key == "3")
        #expect(grown.run.contains("6"))
        #expect(grown.run.count == 6)
        #expect(grown.answer(for: "2") == ["A"])
    }

    @Test func partialCopyKeepsProgress() {
        let s = store()
        for key in ["1", "2", "3", "4", "5"] { answer(s, key, key == "5" ? ["A", "C"] : ["A"]) }

        let partial = store(items(3))
        #expect(partial.bankTally.answered == 3, "counts iterate the bank, not the saved answers")
        answer(partial, "1", ["B"])

        let full = store()
        #expect(full.answer(for: "4") == ["A"])
        #expect(full.answer(for: "5") == ["A", "C"])
        #expect(full.answer(for: "1") == ["B"])
        #expect(full.bankTally.answered == 5)
    }

    @Test func filterCutsTheRunAndCountsWrongWithinIt() {
        let s = store()
        answer(s, "1", ["B"])
        answer(s, "2", ["B"])
        s.setFilter(QuizFilter(sections: [1, 3]))
        #expect(Set(s.run) == ["1", "3"])
        #expect(s.pos == 0)
        #expect(s.wrongCount == 1)
        #expect(s.runTally.answered == 1)
        #expect(s.bankTally.wrong == 2)
    }

    @Test func resetClearsAnswersAndWrongOnly() {
        let s = store()
        answer(s, "1", ["B"])
        s.setFilter(QuizFilter(sections: [1, 2]))
        s.setWrongOnly(true)
        let seed = s.optSeed

        s.reset()
        #expect(s.bankTally.answered == 0)
        #expect(!s.wrongOnly)
        #expect(s.optSeed != seed)
        #expect(s.filter == QuizFilter(sections: [1, 2]))
        #expect(Set(s.run) == ["1", "2"])
        #expect(store().bankTally.answered == 0, "the reset is saved")
    }
}

@MainActor
struct QuizStoreFilterTests {
    let file: SaveFile<QuizSave> = Fixtures.tempSave("quiz")

    @Test func reselectingTheSameFilterKeepsYourPlace() {
        let s = QuizStore(items: (1...5).map { FilterItem(id: String($0)) }, save: file,
                          cut: { $0.sections.isEmpty ? nil : Set($0.sections.map(String.init)) })
        s.go(to: 3)
        s.setFilter(QuizFilter())
        #expect(s.pos == 3, "tapping the filter that is already on must not restart the run")
    }
}

private struct FilterItem: Quizzable {
    let id: String
    var key: String { id }
    var answers: [String] { ["A"] }
    var optionLabels: [String] { ["A", "B"] }
}
