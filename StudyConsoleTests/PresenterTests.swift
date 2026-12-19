import Testing
@testable import StudyConsole

/// Parity with the web app: values computed by running lib/present.ts and lib/mcq-present.ts in node.
struct PresenterTests {
    let abcd = ["A", "B", "C", "D"]

    func shown(_ s: Shuffle) -> String { s.order.map { abcd[$0] }.joined() }

    @Test func examShuffleMatchesTheWeb() {
        let e = Presenter.shuffle(labels: abcd, key: Presenter.examKey(id: 1, seed: 99))
        #expect(shown(e) == "DCAB")
        #expect(Presenter.remapExplanation("Option B is right; options A and C are wrong.", e.origToDisplay)
                == "Option D is right; options C and B are wrong.")
        #expect(Presenter.shuffle(labels: abcd, key: Presenter.examKey(id: 417, seed: 123456789)).origToDisplay["B"] == "C")
    }

    @Test func mcqShuffleMatchesTheWeb() {
        #expect(shown(Presenter.shuffle(labels: abcd, key: Presenter.mcqKey(id: "1d3ff32acfbf", seed: 1))) == "DBAC")
        #expect(shown(Presenter.shuffle(labels: abcd, key: Presenter.mcqKey(id: "1d3ff32acfbf", seed: 99))) == "ADCB")
    }

    @Test func remapLeavesBareLettersAndLowercaseAlone() {
        #expect(Presenter.remapExplanation("A model is best. option a stays.", ["A": "C"]) == "A model is best. option a stays.")
    }

    @Test func labelMapsAreInverse() {
        let s = Presenter.shuffle(labels: abcd, key: 12345)
        for label in abcd {
            #expect(s.displayToOrig[s.origToDisplay[label]!] == label)
        }
    }

    @Test("deterministic for a seed, and seeds actually vary the arrangement")
    func deterministicAndVaried() {
        func arrangement(_ seed: UInt32) -> [Int] {
            Presenter.shuffle(labels: abcd, key: Presenter.mcqKey(id: "a1b2c3d4e5f6", seed: seed)).order
        }
        #expect(arrangement(7) == arrangement(7))
        #expect(Set((1...30).map { arrangement(UInt32($0)) }).count > 1)
    }
}
