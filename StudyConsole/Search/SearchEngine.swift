import Foundation

nonisolated enum SearchScope: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case notes = "Notes"
    case flashcards = "Cards"
    case dsaiQuiz = "DSAI"
    case pmle = "PMLE"
    case aif = "AWS"

    var id: String { rawValue }
}

nonisolated enum SearchHitKind: Equatable, Hashable, Sendable {
    case note(slug: String)
    case flashcard(id: String)
    case dsaiQuiz(id: String)
    case pmle(key: String)
    case aif(key: String)

    var badge: String {
        switch self {
        case .note: "Note"
        case .flashcard: "Card"
        case .dsaiQuiz: "DSAI"
        case .pmle: "PMLE"
        case .aif: "AWS"
        }
    }

    var systemImage: String {
        switch self {
        case .note: "book"
        case .flashcard: "rectangle.stack"
        case .dsaiQuiz: "checklist"
        case .pmle: "cloud"
        case .aif: "cpu"
        }
    }
}

nonisolated struct SearchHit: Identifiable, Equatable, Sendable {
    let id: String
    let kind: SearchHitKind
    let title: String
    let subtitle: String
    let snippet: String?
    let score: Int
}

/// Offline full-text search across notes, flashcards, DSAI MCQs, and both certification banks.
nonisolated struct SearchEngine: Sendable {
    private static let htmlTagRegex = try! NSRegularExpression(pattern: #"<[^>]+>"#)
    private static let whitespaceRegex = try! NSRegularExpression(pattern: #"\s+"#)

    static func stripHTML(_ html: String) -> String {
        let ns = html as NSString
        let noTags = htmlTagRegex.stringByReplacingMatches(in: html, range: NSRange(location: 0, length: ns.length), withTemplate: " ")
        let ns2 = noTags as NSString
        return whitespaceRegex.stringByReplacingMatches(in: noTags, range: NSRange(location: 0, length: ns2.length), withTemplate: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// All expensive text extraction is shared across searches. Only the visible
    /// results need to locate an excerpt in the original, mixed-case text.
    private struct Entry: Sendable {
        let id: String
        let kind: SearchHitKind
        let scope: SearchScope
        let title: String
        let subtitle: String
        let primary: String
        let full: String
        let detail: String
        var headings: String?
        var headingSearch: String?
        var examID: String?
        var explanation: String?

        func score(terms: [String], idLookup: String?) -> Int? {
            if let examID, examID == idLookup { return 100 }
            if SearchEngine.matchesAll(terms, in: primary) {
                switch kind {
                case .note: return 90
                case .flashcard: return 80
                case .dsaiQuiz: return 78
                case .pmle, .aif: return 76
                }
            }
            if let headingSearch, SearchEngine.matchesAll(terms, in: headingSearch) { return 75 }
            guard SearchEngine.matchesAll(terms, in: full) else { return nil }
            switch kind {
            case .note: return 50
            case .flashcard: return 55
            case .dsaiQuiz: return 52
            case .pmle, .aif: return 48
            }
        }

        func hit(score: Int, term: String) -> SearchHit {
            func snippet(_ text: String) -> String? { SearchEngine.excerpt(around: term, in: text) }
            let preview: String?
            switch kind {
            case .note:
                preview = score == 90 ? nil : snippet(score == 75 ? headings ?? "" : detail)
            case .flashcard:
                preview = (score == 80 ? nil : snippet(detail)) ?? SearchEngine.compactPreview(detail)
            case .dsaiQuiz:
                preview = snippet(detail)
            case .pmle, .aif:
                preview = score == 48 ? (explanation.flatMap(snippet) ?? snippet(detail)) : nil
            }
            return SearchHit(id: id, kind: kind, title: title, subtitle: subtitle, snippet: preview, score: score)
        }
    }

    private let entries: [Entry]

    @concurrent static func build(notes: [Note], cards: [Card], mcqs: [Mcq],
                                  pmle: [ExamQuestion], aif: [ExamQuestion]) async -> SearchEngine {
        SearchEngine(notes: notes, cards: cards, mcqs: mcqs, pmle: pmle, aif: aif)
    }

    init(notes: [Note], cards: [Card], mcqs: [Mcq], pmle: [ExamQuestion], aif: [ExamQuestion]) {
        var rows: [Entry] = []
        for n in notes {
            let headings = n.headings.map { DSAILink.plainHeading($0.text) }.joined(separator: " · ")
            let meta = "\(n.title) \(n.course) \(n.courseTitle) \(n.unitLabel)".lowercased()
            let plain = Self.stripHTML(n.html)
            rows.append(Entry(id: "note:\(n.slug)", kind: .note(slug: n.slug), scope: .notes,
                              title: n.title, subtitle: "\(n.course) · \(n.unitLabel)", primary: n.title.lowercased(),
                              full: "\(meta) \(plain.lowercased())", detail: plain, headings: headings,
                              headingSearch: "\(meta) \(headings.lowercased())"))
        }
        func subtitle(_ item: some Filed) -> String {
            let unit = Deck.unitLabel(course: item.course, unit: item.unit, decks: [item.deck])
            return "\(item.course) · \(unit)"
        }
        for c in cards {
            let front = c.front.lowercased()
            rows.append(Entry(id: "card:\(c.id)", kind: .flashcard(id: c.id), scope: .flashcards,
                              title: Self.compactPreview(c.front), subtitle: subtitle(c), primary: front,
                              full: "\(front) \(c.back) \(c.course) \(c.unit)".lowercased(), detail: c.back))
        }
        for q in mcqs {
            let options = q.options.map(\.text).joined(separator: " ")
            let stem = q.question.lowercased()
            rows.append(Entry(id: "mcq:\(q.id)", kind: .dsaiQuiz(id: q.id), scope: .dsaiQuiz,
                              title: Self.compactPreview(q.question), subtitle: subtitle(q), primary: stem,
                              full: "\(stem) \(options) \(q.hint) \(q.course) \(q.unit)".lowercased(), detail: options))
        }
        func addExam(_ items: [ExamQuestion], _ bank: ExamBank, _ scope: SearchScope) {
            let names = Dictionary(uniqueKeysWithValues: bank.domains.map { ($0.id, $0.name) })
            for q in items {
                let section = names[q.domain].map { "§\(q.domain) \($0)" } ?? "§\(q.domain)"
                let rest = q.options.map(\.text).joined(separator: " ") + " " + q.explanation
                let stem = q.question.lowercased()
                let kind: SearchHitKind = scope == .pmle ? .pmle(key: q.key) : .aif(key: q.key)
                rows.append(Entry(id: "\(bank.code):\(q.key)", kind: kind, scope: scope,
                                  title: Self.compactPreview(q.question), subtitle: "\(bank.code) · ID \(q.id) · \(section)",
                                  primary: stem, full: "\(stem) \(rest.lowercased())", detail: rest,
                                  examID: q.key, explanation: q.explanation))
            }
        }
        addExam(pmle, .pmle, .pmle)
        addExam(aif, .aif, .aif)
        entries = rows
    }

    @concurrent func searchAsync(query: String, scope: SearchScope, limit: Int = 60) async -> [SearchHit] {
        search(query: query, scope: scope, limit: limit)
    }

    func search(query: String, scope: SearchScope, limit: Int = 60) -> [SearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let terms = trimmed.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = terms.first, limit > 0 else { return [] }
        let raw = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        let idLookup = !raw.isEmpty && raw.allSatisfy(\.isNumber) ? raw : nil
        var matches: [(entry: Entry, score: Int)] = []
        for entry in entries where scope == .all || entry.scope == scope {
            guard !Task.isCancelled else { return [] }
            if let score = entry.score(terms: terms, idLookup: idLookup) {
                matches.append((entry, score))
            }
        }
        matches.sort { $0.score != $1.score ? $0.score > $1.score : $0.entry.title < $1.entry.title }
        return matches.prefix(limit).map { $0.entry.hit(score: $0.score, term: first) }
    }

    private static func matchesAll(_ terms: [String], in haystack: String) -> Bool {
        terms.allSatisfy { haystack.contains($0) }
    }

    private static func compactPreview(_ s: String) -> String {
        let clean = s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.count > 120 ? String(clean.prefix(117)) + "…" : clean
    }

    private static func excerpt(around term: String, in text: String) -> String? {
        guard let range = text.range(of: term, options: [.caseInsensitive]) else { return nil }
        let start = text.index(range.lowerBound, offsetBy: -35, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: 85, limitedBy: text.endIndex) ?? text.endIndex
        let prefix = start > text.startIndex ? "…" : ""
        let suffix = end < text.endIndex ? "…" : ""
        return prefix + text[start..<end].replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces) + suffix
    }
}
