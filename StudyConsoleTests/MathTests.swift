import Testing
import UIKit
@testable import StudyConsole

@MainActor
struct MathTests {
    @Test func rendersAFraction() {
        let r = MathImage.render(#"\frac{\sigma}{\sqrt{n}}"#, fontSize: 17, color: .label)
        #expect(r != nil && r!.image.size.width > 0)
        #expect((r?.descent ?? 0) > 0, "a fraction hangs below the baseline")
    }

    @Test func rejectsBrokenTeX() {
        #expect(MathImage.render(#"\frac{a}{"#, fontSize: 17, color: .label) == nil)
        #expect(!MathImage.parses(#"\frac{a}{"#))
    }

    /// Every formula in the DSAI decks must draw; a failure is fixed with a LaTeXCompat rewrite, never by editing the data.
    @Test func everyBundledFormulaParses() throws {
        let cards = try ContentLoader.load([Card].self, file: "cards.json")
        let mcqs = try ContentLoader.load([Mcq].self, file: "dsai-questions.json")
        var texts: [(id: String, text: String)] = cards.flatMap { [($0.id, $0.front), ($0.id, $0.back)] }
        for q in mcqs {
            texts += [(q.id, q.question), (q.id, q.hint)]
            texts += q.options.flatMap { [(q.id, $0.text), (q.id, $0.explanation)] }
        }
        let formulas = texts.flatMap { item in
            Rich.splitInline(item.text).filter { $0.kind == .math }.map { (id: item.id, tex: $0.content) }
        }
        #expect(!formulas.isEmpty)
        let failures = formulas.filter { !MathImage.parses($0.tex) }.map { "\($0.id): \($0.tex)" }
        #expect(failures.isEmpty, "\(failures.count) formulas don't parse:\n\(failures.joined(separator: "\n"))")
    }
}
