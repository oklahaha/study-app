import Foundation

// A port of the web app's lib/format.ts. It works on NSString (UTF-16) offsets with
// NSRegularExpression, as the JS does with string indices, and because Swift Regex has no lookbehind.

nonisolated enum StemSegment: Equatable, Sendable {
    case text(String)
    case code(String)
}

nonisolated struct NumberedText: Equatable, Sendable {
    let lead: String // prose before the first step, usually ""
    let steps: [String]
}

nonisolated struct Explanation: Equatable, Sendable {
    let paragraphs: [String]
    let furtherReading: [String] // reference titles; one entry if they can't be split
}

nonisolated enum Format {
    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern)
    }

    private static func trim(_ s: some StringProtocol) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func dropTrailingWhitespace(_ s: String) -> String {
        String(s.reversed().drop(while: \.isWhitespace).reversed())
    }

    private static let fence = regex("```[^\\n]*\\n([\\s\\S]*?)```")

    /// Prose and ```-fenced code runs, in order. An unterminated fence stays in the prose.
    static func splitCodeBlocks(_ text: String) -> [StemSegment] {
        let ns = text as NSString
        var segments: [StemSegment] = []
        var cut = 0
        for m in fence.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let prose = trim(ns.substring(with: NSRange(location: cut, length: m.range.location - cut)))
            if !prose.isEmpty { segments.append(.text(prose)) }
            let code = dropTrailingWhitespace(ns.substring(with: m.range(at: 1)))
            if !code.isEmpty { segments.append(.code(code)) }
            cut = m.range.location + m.range.length
        }
        let tail = trim(ns.substring(from: cut))
        if !tail.isEmpty { segments.append(.text(tail)) }
        return segments
    }

    private static let maxSteps = 20
    private static let anyMarker = regex(#"(^|[\s:])([0-9]{1,2})([.)]?)\s+(?=(\S))"#)
    private static let markerRegexes: [NSRegularExpression] = (1...maxSteps).map { n in
        regex(#"(^|[\s:])\#(n)([.)]?)\s+(?=(\S))"#)
    }

    /// A digit only counts as a marker with a "." / ")" separator, or when the word after it is not
    /// lowercase ("a cluster with 2 n1-highcpu-64 machines" is prose). `mustOpen` also requires it to
    /// open the text or follow a colon.
    private static func findMarker(_ s: NSString, _ n: Int, from: Int, mustOpen: Bool) -> (at: Int, body: Int)? {
        let re = markerRegexes[n - 1]
        let range = NSRange(location: from, length: s.length - from)
        for m in re.matches(in: s as String, options: .withoutAnchoringBounds, range: range) {
            let at = m.range.location + m.range(at: 1).length
            if isProse(s, m, separator: 2, next: 3) { continue }
            if mustOpen {
                let preceding = dropTrailingWhitespace(s.substring(to: at))
                if !preceding.isEmpty && !preceding.hasSuffix(":") { continue }
            }
            return (at, m.range.location + m.range.length)
        }
        return nil
    }

    private static func isProse(_ s: NSString, _ m: NSTextCheckingResult, separator: Int, next: Int) -> Bool {
        m.range(at: separator).length == 0 && s.substring(with: m.range(at: next)).first.map { ("a"..."z").contains($0) } == true
    }

    /// Does any marker numbered `minN` or above still appear in `s`?
    private static func hasMarker(in s: String, from minN: Int) -> Bool {
        let ns = s as NSString
        return anyMarker.matches(in: s, range: NSRange(location: 0, length: ns.length)).contains { m in
            !isProse(ns, m, separator: 3, next: 4) && Int(ns.substring(with: m.range(at: 2)))! >= minN
        }
    }

    /// The PDF flattens "1. Do X 2. Do Y" onto one line; recover the steps. Returns nil whenever the
    /// text is not an unambiguous enumeration, and the caller renders it verbatim.
    static func parseNumberedSteps(_ text: String) -> NumberedText? {
        let s = trim(text) as NSString
        if s.length == 0 { return nil }

        var marks: [(at: Int, body: Int)] = []
        for n in 1...maxSteps {
            guard let mark = findMarker(s, n, from: marks.last?.body ?? 0, mustOpen: n == 1) else { break }
            marks.append(mark)
        }
        if marks.count < 2 { return nil }

        let steps = marks.indices.map { i in
            let end = i + 1 < marks.count ? marks[i + 1].at : s.length
            return trim(s.substring(with: NSRange(location: marks[i].body, length: end - marks[i].body)))
        }
        // A later marker left inside the last step means one was skipped or mangled: render verbatim.
        if hasMarker(in: steps[steps.count - 1], from: marks.count + 1) { return nil }
        return NumberedText(lead: trim(s.substring(to: marks[0].at)), steps: steps)
    }

    /// Only absolute http(s) URLs with a host survive, deduplicated and in order: anything else
    /// (`javascript:`, relative paths) would be unsafe or useless as a link.
    static func parseReferences(_ raw: String?) -> [URL] {
        var urls: [URL] = []
        for token in (raw ?? "").split(whereSeparator: \.isWhitespace) {
            guard let url = URL(string: String(token)),
                  let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
                  url.host?.isEmpty == false,
                  !urls.contains(url) else { continue }
            urls.append(url)
        }
        return urls
    }

    private static let referencesLabel = regex(#"\bReferences?:"#)
    private static let bracketedTitles = regex(#"^(\[[^\]]*\]\s*)+$"#)
    private static let bracketedTitle = regex(#"\[([^\]]+)\]"#)
    private static let newlines = regex(#"\n+"#)
    private static let optionSentence = regex(#"(?<=[.!?)"”])\s+(?=Options? [A-F]\b)"#)

    private static func split(_ s: String, by re: NSRegularExpression) -> [String] {
        let ns = s as NSString
        var pieces: [String] = []
        var last = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            pieces.append(ns.substring(with: NSRange(location: last, length: m.range.location - last)))
            last = m.range.location + m.range.length
        }
        pieces.append(ns.substring(from: last))
        return pieces
    }

    /// A new paragraph at every sentence that opens "Option X" / "Options X and Y"; a trailing
    /// "References:" run becomes further reading, split into a list only when the titles are bracketed.
    static func splitExplanation(_ text: String) -> Explanation {
        let ns = text as NSString
        var body = text
        var tail = ""
        if let ref = referencesLabel.matches(in: text, range: NSRange(location: 0, length: ns.length)).last {
            body = dropTrailingWhitespace(ns.substring(to: ref.range.location))
            tail = trim(ns.substring(from: ref.range.location + ref.range.length))
        }

        let tailNS = tail as NSString
        let whole = NSRange(location: 0, length: tailNS.length)
        let furtherReading: [String] =
            tail.isEmpty ? []
            : bracketedTitles.firstMatch(in: tail, range: whole) != nil
            ? bracketedTitle.matches(in: tail, range: whole).map { trim(tailNS.substring(with: $0.range(at: 1))) }
            : [tail]

        let paragraphs = split(body, by: newlines)
            .flatMap { split($0, by: optionSentence) }
            .map(trim)
            .filter { !$0.isEmpty }
        return Explanation(paragraphs: paragraphs, furtherReading: furtherReading)
    }
}
