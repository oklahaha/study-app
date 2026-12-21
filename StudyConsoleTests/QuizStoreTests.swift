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

    /// Review Focus: an incomplete copy must not scramble the run, and the full copy brings it back.
    @Test func aPartialCopyMovesOnAndTheFullCopyRestoresTheOrder() {
        let s = store()
        let shuffled = s.run
        s.go(to: 2)

        let partial = store(items(5).filter { $0.key != shuffled[2] })
        #expect(partial.current?.key == shuffled[3], "the place moves on to the next question, not back to the first")

        let restored = store()
        #expect(restored.run == shuffled, "the missing question comes back to its old place")
    }

    @Test func aRepeatedKeyCountsOnce() {
        let s = store([Q(id: "1"), Q(id: "1"), Q(id: "2")])
        #expect(s.items.map(\.key) == ["1", "2"])
    }

    @Test func reopeningRebuildsWrongOnly() {
        let s = store()
        answer(s, "1", ["B"])
        answer(s, "2", ["B"])
        s.setWrongOnly(true)
        open(s, "1")
        s.select("A")
        s.check()

        s.reopen()
        #expect(s.run == ["2"], "a question answered right drops out when the quiz is opened again")
        #expect(s.current?.key == "2")
        #expect(!s.isRevealed)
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

    @Test func unansweredBookmarkedAndNextUnanswered() {
        var bookmarks: Set<String> = ["2", "4"]
        let s = QuizStore(items: items(5), save: file,
                          cut: { $0.sections.isEmpty ? nil : Set($0.sections.map(String.init)) },
                          isBookmarked: { bookmarks.contains($0) },
                          needsReview: { $0.id == "3" })
        answer(s, "1", ["A"])
        answer(s, "2", ["B"])
        #expect(s.unansweredCount == 3)
        #expect(s.bookmarkedCount == 2)

        s.setUnansweredOnly(true)
        #expect(Set(s.run) == ["3", "4", "5"])
        #expect(s.bookmarkedCount == 1)
        #expect(!s.wrongOnly)

        s.setWrongOnly(true)
        #expect(!s.unansweredOnly, "Wrong only and Unanswered only are mutually exclusive")
        #expect(s.run == ["2"])

        s.setWrongOnly(false)
        s.setBookmarkedOnly(true)
        #expect(Set(s.run) == ["2", "4"])
        #expect(s.unansweredCount == 1)
        #expect(s.wrongCount == 1)

        // Opening a key hidden by the current filter clears filters and jumps straight to it.
        #expect(s.open(key: "3"))
        #expect(s.current?.key == "3")
        #expect(!s.bookmarkedOnly)

        // A question answered in Unanswered only is still in that run until it's rebuilt; opening it
        // from search must not leave it where the quiz screen's reopen() drops it.
        s.setUnansweredOnly(true)
        answer(s, "4", ["A"])
        #expect(s.open(key: "4"))
        s.reopen()
        #expect(s.current?.key == "4")
        #expect(!s.unansweredOnly)

        s.setExcludeNeedsReview(true)
        #expect(!s.run.contains("3"))

        // Next unanswered finds an unanswered question in the run.
        s.setExcludeNeedsReview(false)
        open(s, "1")
        #expect(s.goToNextUnanswered())
        #expect(s.outcome(for: s.current!.key) == .unanswered)

        bookmarks.remove("4")
        #expect(s.bookmarkedCount == 1)
    }

    @Test func nextUnansweredKeepsPendingPicksWhenOnlyOtherQuestionsAreOutsideTheRun() throws {
        try file.save(QuizSave(order: ["1", "2", "3"], answers: ["1": [], "2": ["A"]], bookmarkedOnly: true))
        let s = QuizStore(items: items(3), save: file, cut: { _ in nil }, isBookmarked: { $0 != "3" })
        #expect(!s.isRevealed)
        s.select("B")
        #expect(s.nextUnansweredIndex == nil)
        #expect(!s.goToNextUnanswered())
        s.go(to: s.pos)
        #expect(s.pending == ["B"])
        s.go(to: 1)
        #expect(s.goToNextUnanswered())
        #expect(s.current?.key == "1")
    }

    @Test func legacyQuizSaveDecodesWithoutNewFields() throws {
        let legacyJSON = #"{"version":1,"order":["1","2"],"currentKey":"2","answers":{"1":["A"]},"optSeed":42,"filter":{"sections":[],"deck":{"courses":[],"units":[]}},"wrongOnly":false}"#
        let decoded = try JSONDecoder().decode(QuizSave.self, from: Data(legacyJSON.utf8))
        #expect(decoded.currentKey == "2")
        #expect(!decoded.unansweredOnly)
        #expect(!decoded.bookmarkedOnly)
        #expect(!decoded.excludeNeedsReview)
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

    @Test func aSavedUnitTheBankNoLongerHasIsDropped() throws {
        let bank = [DeckItem(id: "1", unit: "L1"), DeckItem(id: "2", unit: "L2")]
        try file.save(QuizSave(filter: QuizFilter(deck: DeckFilter(units: ["C1::L1", "C1::L9"]))))
        let s = QuizStore(items: bank, save: file, cut: { Set(Deck.filter(bank, $0.deck).map(\.id)) },
                          prune: { QuizFilter(sections: $0.sections, deck: Deck.prune($0.deck, for: bank)) })
        #expect(s.filter.deck == DeckFilter(units: ["C1::L1"]))
    }
}

private struct FilterItem: Quizzable {
    let id: String
    var key: String { id }
    var answers: [String] { ["A"] }
    var optionLabels: [String] { ["A", "B"] }
}

private struct DeckItem: Quizzable, Filed {
    let id: String
    let unit: String
    var course: String { "C1" }
    var deck: String { "C1_\(unit)" }
    var key: String { id }
    var answers: [String] { ["A"] }
    var optionLabels: [String] { ["A", "B"] }
}
