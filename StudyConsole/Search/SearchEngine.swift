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
nonisolated enum SearchEngine {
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

    @concurrent static func searchAsync(query: String, scope: SearchScope, notes: [Note], cards: [Card],
                                        mcqs: [Mcq], pmle: [ExamQuestion], aif: [ExamQuestion],
                                        limit: Int = 60) async -> [SearchHit] {
        search(query: query, scope: scope, notes: notes, cards: cards, mcqs: mcqs, pmle: pmle, aif: aif, limit: limit)
    }

    static func search(query: String, scope: SearchScope, notes: [Note], cards: [Card],
                       mcqs: [Mcq], pmle: [ExamQuestion], aif: [ExamQuestion],
                       limit: Int = 60) -> [SearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let idLookup: String? = {
            let raw = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
            return raw.allSatisfy(\.isNumber) && !raw.isEmpty ? raw : nil
        }()
        let terms = trimmed.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return [] }

        var hits: [SearchHit] = []

        if scope == .all || scope == .notes {
            for note in notes {
                let titleLower = note.title.lowercased()
                let metaLower = "\(note.course) \(note.courseTitle) \(note.unitLabel)".lowercased()
                let headingsText = note.headings.map { DSAILink.plainHeading($0.text) }.joined(separator: " · ")
                let headingsLower = headingsText.lowercased()

                var score = 0
                var snippet: String? = nil

                if matchesAll(terms, in: titleLower) {
                    score = 90
                } else if matchesAll(terms, in: "\(titleLower) \(metaLower) \(headingsLower)") {
                    score = 75
                    snippet = excerpt(around: terms[0], in: headingsText)
                } else {
                    let plain = stripHTML(note.html)
                    let combined = "\(titleLower) \(metaLower) \(plain.lowercased())"
                    if matchesAll(terms, in: combined) {
                        score = 50
                        snippet = excerpt(around: terms[0], in: plain)
                    }
                }
                if score > 0 {
                    hits.append(SearchHit(id: "note:\(note.slug)", kind: .note(slug: note.slug),
                                          title: note.title, subtitle: "\(note.course) · \(note.unitLabel)",
                                          snippet: snippet, score: score))
                }
            }
        }

        if scope == .all || scope == .flashcards {
            for card in cards {
                let frontLower = card.front.lowercased()
                let backLower = card.back.lowercased()
                let metaLower = "\(card.course) \(card.unit)".lowercased()
                var score = 0
                var snippet: String? = nil
                if matchesAll(terms, in: frontLower) {
                    score = 80
                    snippet = compactPreview(card.back)
                } else if matchesAll(terms, in: "\(frontLower) \(backLower) \(metaLower)") {
                    score = 55
                    snippet = excerpt(around: terms[0], in: card.back) ?? compactPreview(card.back)
                }
                if score > 0 {
                    hits.append(SearchHit(id: "card:\(card.id)", kind: .flashcard(id: card.id),
                                          title: compactPreview(card.front),
                                          subtitle: "\(card.course) · \(Deck.unitLabel(course: card.course, unit: card.unit, decks: [card.deck]))",
                                          snippet: snippet, score: score))
                }
            }
        }

        if scope == .all || scope == .dsaiQuiz {
            for q in mcqs {
                let stemLower = q.question.lowercased()
                let optsText = q.options.map(\.text).joined(separator: " ")
                let fullLower = "\(stemLower) \(optsText.lowercased()) \(q.hint.lowercased()) \(q.course.lowercased()) \(q.unit.lowercased())"
                var score = 0
                if matchesAll(terms, in: stemLower) {
                    score = 78
                } else if matchesAll(terms, in: fullLower) {
                    score = 52
                }
                if score > 0 {
                    hits.append(SearchHit(id: "mcq:\(q.id)", kind: .dsaiQuiz(id: q.id),
                                          title: compactPreview(q.question),
                                          subtitle: "\(q.course) · \(Deck.unitLabel(course: q.course, unit: q.unit, decks: [q.deck]))",
                                          snippet: excerpt(around: terms[0], in: optsText), score: score))
                }
            }
        }

        if scope == .all || scope == .pmle {
            hits.append(contentsOf: searchExam(pmle, bank: .pmle, terms: terms, idLookup: idLookup) { .pmle(key: $0) })
        }
        if scope == .all || scope == .aif {
            hits.append(contentsOf: searchExam(aif, bank: .aif, terms: terms, idLookup: idLookup) { .aif(key: $0) })
        }

        hits.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.title < b.title
        }
        return Array(hits.prefix(limit))
    }

    private static func searchExam(_ questions: [ExamQuestion], bank: ExamBank, terms: [String], idLookup: String?,
                                   makeKind: (String) -> SearchHitKind) -> [SearchHit] {
        let domainNames = Dictionary(uniqueKeysWithValues: bank.domains.map { ($0.id, $0.name) })
        var out: [SearchHit] = []
        for q in questions {
            var score = 0
            var snippet: String? = nil
            if let idLookup, q.key == idLookup {
                score = 100
            } else {
                let stemLower = q.question.lowercased()
                if matchesAll(terms, in: stemLower) {
                    score = 76
                } else {
                    let rest = q.options.map(\.text).joined(separator: " ") + " " + q.explanation
                    if matchesAll(terms, in: "\(stemLower) \(rest.lowercased())") {
                        score = 48
                        snippet = excerpt(around: terms[0], in: q.explanation) ?? excerpt(around: terms[0], in: rest)
                    }
                }
            }
            if score > 0 {
                let section = domainNames[q.domain].map { "§\(q.domain) \($0)" } ?? "§\(q.domain)"
                out.append(SearchHit(id: "\(bank.code):\(q.key)", kind: makeKind(q.key),
                                     title: compactPreview(q.question),
                                     subtitle: "\(bank.code) · ID \(q.id) · \(section)",
                                     snippet: snippet, score: score))
            }
        }
        return out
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
