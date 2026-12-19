import Foundation

nonisolated enum RunKind: Sendable { case text, code, math }

nonisolated struct TextRun: Equatable, Sendable {
    let kind: RunKind
    let content: String
}

/// Inline markup in the DSAI decks (the web app's lib/rich.ts): `code` in backticks and $LaTeX$
/// between single dollars, with \$ for a literal dollar. An unclosed delimiter stays literal text.
nonisolated enum Rich {
    static func splitInline(_ text: String) -> [TextRun] {
        let chars = Array(text)
        var runs: [TextRun] = []
        var buf = ""
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\\", i + 1 < chars.count, chars[i + 1] == "$" {
                buf.append("$")
                i += 2
                continue
            }
            if c == "`" || c == "$", let end = chars[(i + 1)...].firstIndex(of: c) {
                let body = String(chars[(i + 1)..<end])
                if !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if !buf.isEmpty { runs.append(TextRun(kind: .text, content: buf)) }
                    buf = ""
                    runs.append(TextRun(kind: c == "`" ? .code : .math, content: body))
                    i = end + 1
                    continue
                }
            }
            buf.append(c)
            i += 1
        }
        if !buf.isEmpty { runs.append(TextRun(kind: .text, content: buf)) }
        return runs
    }
}

/// Maps LaTeX commands SwiftMath lacks to ones that draw the same symbols, before parsing.
nonisolated enum LaTeXCompat {
    static let rewrites: [(String, String)] = []

    static func rewrite(_ tex: String, table: [(String, String)] = rewrites) -> String {
        table.reduce(tex) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
}
