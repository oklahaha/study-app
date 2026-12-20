import Foundation

// The deck filter of the web app's lib/deck.ts, plus deriveUnits / unitLabel from lib/dsai.ts.
// A filter is whole courses plus units ("COURSE::UNIT") that narrow their course, so
// {courses: [C2], units: [C1::Lab1]} reads "all of C2, plus just Lab 1 of C1".

/// Anything filed under a course and unit: a flashcard or a DSAI question.
nonisolated protocol Filed {
    var course: String { get }
    var unit: String { get }
    var deck: String { get }
}

nonisolated extension Card: Filed {}
nonisolated extension Mcq: Filed {}

nonisolated struct DeckFilter: Codable, Equatable, Sendable {
    var courses: [String] = []
    var units: [String] = []
    var isEmpty: Bool { courses.isEmpty && units.isEmpty }
}

nonisolated enum CourseSelection { case off, all, some }

/// Not `Unit`, which Foundation already defines.
nonisolated struct DeckUnit: Hashable, Sendable {
    let course: String
    let unit: String
    let label: String
    let count: Int
}

nonisolated enum Deck {
    static func unitKey(_ course: String, _ unit: String) -> String { "\(course)::\(unit)" }

    static func courseOf(_ key: String) -> String {
        key.range(of: "::").map { String(key[..<$0.lowerBound]) } ?? key
    }

    static func selection(_ f: DeckFilter, course: String) -> CourseSelection {
        if f.units.contains(where: { courseOf($0) == course }) { return .some }
        return f.courses.contains(course) ? .all : .off
    }

    /// Picked directly, or swept in by its whole course.
    static func isUnitOn(_ f: DeckFilter, course: String, unit: String) -> Bool {
        switch selection(f, course: course) {
        case .all: true
        case .off: false
        case .some: f.units.contains(unitKey(course, unit))
        }
    }

    /// All or nothing: a course that is on in any form switches off with its units.
    static func toggleCourse(_ f: DeckFilter, _ course: String) -> DeckFilter {
        if selection(f, course: course) == .off {
            return DeckFilter(courses: f.courses + [course], units: f.units)
        }
        return DeckFilter(courses: f.courses.filter { $0 != course }, units: f.units.filter { courseOf($0) != course })
    }

    /// Picking a unit of a whole course means "just this one"; unpicking the last unit leaves the course off.
    static func toggleUnit(_ f: DeckFilter, course: String, unit: String) -> DeckFilter {
        let key = unitKey(course, unit)
        if f.units.contains(key) {
            return DeckFilter(courses: f.courses, units: f.units.filter { $0 != key })
        }
        return DeckFilter(courses: f.courses.filter { $0 != course }, units: f.units + [key])
    }

    /// Drops selections the data no longer has.
    static func prune(_ f: DeckFilter, courses: [String], unitKeys: [String]) -> DeckFilter {
        DeckFilter(courses: f.courses.filter(courses.contains), units: f.units.filter(unitKeys.contains))
    }

    static func prune<T: Filed>(_ f: DeckFilter, for items: [T]) -> DeckFilter {
        prune(f, courses: courses(items), unitKeys: units(items).map { unitKey($0.course, $0.unit) })
    }

    /// A filter that matches nothing falls back to everything, never an empty run.
    static func filter<T: Filed>(_ items: [T], _ f: DeckFilter) -> [T] {
        if f.isEmpty { return items }
        var narrowed: [String: Set<String>] = [:]
        for key in f.units { narrowed[courseOf(key), default: []].insert(key) }
        let whole = Set(f.courses)
        let cut = items.filter { item in
            if let units = narrowed[item.course] { return units.contains(unitKey(item.course, item.unit)) }
            return whole.contains(item.course)
        }
        return cut.isEmpty ? items : cut
    }

    static func courses<T: Filed>(_ items: [T]) -> [String] {
        Set(items.map(\.course)).sorted()
    }

    /// Units per course, derived from the data and sorted by course, then label ("Lecture 2" before "Lecture 10").
    static func units<T: Filed>(_ items: [T]) -> [DeckUnit] {
        var order: [String] = []
        var seen: [String: (course: String, unit: String, decks: Set<String>, count: Int)] = [:]
        for item in items {
            let key = unitKey(item.course, item.unit)
            if seen[key] == nil {
                order.append(key)
                seen[key] = (item.course, item.unit, [], 0)
            }
            seen[key]!.decks.insert(item.deck)
            seen[key]!.count += 1
        }
        return order.map { key in
            let u = seen[key]!
            return DeckUnit(course: u.course, unit: u.unit, label: unitLabel(course: u.course, unit: u.unit, decks: u.decks),
                            count: u.count)
        }
        .sorted {
            $0.course != $1.course
                ? $0.course.localizedStandardCompare($1.course) == .orderedAscending
                : $0.label.localizedStandardCompare($1.label) == .orderedAscending
        }
    }

    /// "Lecture_1" reads "Lecture 1". A unit from an Anki tag carries only a code ("Lab1"), so its
    /// label comes from its one source file's stem; a unit spanning two decks keeps its code.
    static func unitLabel(course: String, unit: String, decks: Set<String>) -> String {
        if unit.contains("_") { return unit.replacingOccurrences(of: "_", with: " ") }
        guard decks.count == 1, let stem = decks.first else { return unit }
        let tail = stem.hasPrefix(course) ? String(stem.dropFirst(course.count)) : stem
        let label = String(tail.drop { "_- ".contains($0) })
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return label.isEmpty ? unit : label
    }

    /// Short human-readable summary of a non-empty deck filter, for filter chips.
    static func describe(_ f: DeckFilter, unitLabels: [String: String] = [:]) -> String? {
        guard !f.isEmpty else { return nil }
        if f.courses.count == 1 && f.units.isEmpty {
            return f.courses[0]
        }
        if f.courses.isEmpty && f.units.count == 1 {
            let key = f.units[0]
            let course = courseOf(key)
            if let label = unitLabels[key] { return "\(course) · \(label)" }
            let unit = key.range(of: "::").map { String(key[$0.upperBound...]) } ?? key
            return "\(course) · \(unit.replacingOccurrences(of: "_", with: " "))"
        }
        var parts: [String] = []
        if !f.courses.isEmpty {
            parts.append(f.courses.count == 1 ? f.courses[0] : "\(f.courses.count) courses")
        }
        if !f.units.isEmpty {
            parts.append(f.units.count == 1 ? "1 unit" : "\(f.units.count) units")
        }
        return parts.joined(separator: " · ")
    }
}
