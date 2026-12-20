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

    @Test func remapsLettersInParentheses() {
        let map = ["A": "B", "B": "D", "C": "A", "D": "C"]
        #expect(Presenter.remapExplanation("Accuracy (C) misleads, precision (B, D) alone falls short, and dropping it (A) loses signal.", map)
                == "Accuracy (A) misleads, precision (D, C) alone falls short, and dropping it (B) loses signal.")
        #expect(Presenter.remapExplanation("(a) and (AI) stay.", map) == "(a) and (AI) stay.")
        #expect(Presenter.remapExplanation("P(A) = 0.8 and f(B) are maths.", map) == "P(A) = 0.8 and f(B) are maths.")
    }

    @Test func remapsLettersBeforeABracket() {
        let map = ["A": "B", "B": "D", "C": "A", "D": "C"]
        #expect(Presenter.remapExplanation("The official answer is B (Vertex AI); the vote favored C (AutoML), not (D).", map)
                == "The official answer is D (Vertex AI); the vote favored A (AutoML), not (C).")
        #expect(Presenter.remapExplanation("為什麼不選 A / B (Batching 參數)：", map) == "為什麼不選 B / D (Batching 參數)：")
    }

    @Test func remapLeavesBareLettersAndLowercaseAlone() {
        #expect(Presenter.remapExplanation("A model is best. option a stays.", ["A": "C"]) == "A model is best. option a stays.")
    }

    @Test func remapsChineseAndWhyNotReferencesWithoutCorruptingWords() {
        let map = ["A": "B", "B": "D", "C": "A", "D": "C", "E": "E", "F": "F"]
        #expect(Presenter.remapExplanation("選項（A 和 C）以及選項 C 和 D 都不對。", map)
                == "選項（B 和 A）以及選項 A 和 C 都不對。")
        #expect(Presenter.remapExplanation("不需要像選項 A、B、C 或 D 那樣。", map)
                == "不需要像選項 B、D、A 或 C 那樣。")
        #expect(Presenter.remapExplanation("為什麼選擇 B？如果選 AutoML 或選 Export 就不行。", map)
                == "為什麼選擇 D？如果選 AutoML 或選 Export 就不行。")
        #expect(Presenter.remapExplanation("Why not A: slow. Why not B and D: costly.", map)
                == "Why not B: slow. Why not D and C: costly.")
        #expect(Presenter.remapExplanation("Option A AND B are both right.", map)
                == "Option B AND D are both right.", "uppercase AND must not be corrupted")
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
