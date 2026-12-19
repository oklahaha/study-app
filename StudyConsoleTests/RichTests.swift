import Testing
@testable import StudyConsole

/// A port of the web app's lib/rich.test.ts.
struct RichTests {
    @Test("plain text is one run")
    func plainText() {
        #expect(Rich.splitInline("no markup here") == [TextRun(kind: .text, content: "no markup here")])
    }

    @Test("backticks and dollars split into code and math runs")
    func codeAndMath() {
        #expect(Rich.splitInline("Use `df.loc` when $n > 3$.") == [
            TextRun(kind: .text, content: "Use "),
            TextRun(kind: .code, content: "df.loc"),
            TextRun(kind: .text, content: " when "),
            TextRun(kind: .math, content: "n > 3"),
            TextRun(kind: .text, content: "."),
        ])
    }

    @Test("a dollar inside code stays code")
    func dollarInsideCode() {
        #expect(Rich.splitInline("`echo $HOME`") == [TextRun(kind: .code, content: "echo $HOME")])
    }

    @Test("an unclosed delimiter is literal text")
    func unclosedDelimiter() {
        #expect(Rich.splitInline("costs $5 today") == [TextRun(kind: .text, content: "costs $5 today")])
        #expect(Rich.splitInline("a ` stray") == [TextRun(kind: .text, content: "a ` stray")])
    }

    @Test("an escaped dollar is a literal dollar")
    func escapedDollar() {
        #expect(Rich.splitInline(#"\$5 and \$6"#) == [TextRun(kind: .text, content: "$5 and $6")])
    }

    @Test func rewriteTableMapsCommands() {
        #expect(LaTeXCompat.rewrite(#"\operatorname{sgn}(x)"#, table: [(#"\operatorname"#, #"\mathrm"#)]) == #"\mathrm{sgn}(x)"#)
    }
}
