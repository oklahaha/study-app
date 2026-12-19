import Testing
@testable import StudyConsole

/// A port of the web app's lib/deck.test.ts (same names and fixtures), plus unit labels from lib/dsai.ts.
struct DeckFilterTests {
    static func card(_ course: String, _ unit: String, _ n: Int) -> Card {
        Card(id: "\(course)-\(unit)-\(n)", front: "q", back: "a", course: course, unit: unit,
             topic: "t", tag: "\(course)::\(unit)::t", deck: "\(course)_\(unit)")
    }

    let deck = [
        card("C1", "L01", 1),
        card("C1", "L02", 2),
        card("C1", "Lab1", 3),
        card("C2", "Ch1", 4),
        card("C2", "Tut1", 5),
    ]

    func ids(_ f: DeckFilter) -> [String] { Deck.filter(deck, f).map(\.id) }

    @Test("an empty filter is the whole deck")
    func emptyFilter() {
        #expect(ids(DeckFilter()) == deck.map(\.id))
    }

    @Test("a course selection takes every unit of that course")
    func courseSelection() {
        #expect(ids(DeckFilter(courses: ["C1"])) == ["C1-L01-1", "C1-L02-2", "C1-Lab1-3"])
    }

    @Test("a unit selection narrows its course to that unit alone")
    func unitSelection() {
        #expect(ids(DeckFilter(units: ["C1::Lab1"])) == ["C1-Lab1-3"])
    }

    @Test("units and whole courses combine across courses")
    func unitsAndCoursesCombine() {
        #expect(ids(DeckFilter(courses: ["C2"], units: ["C1::L02"])) == ["C1-L02-2", "C2-Ch1-4", "C2-Tut1-5"])
    }

    @Test("picking a unit of a whole course replaces the whole-course selection")
    func unitReplacesWholeCourse() {
        let f = Deck.toggleUnit(DeckFilter(courses: ["C1"]), course: "C1", unit: "L01")
        #expect(f == DeckFilter(units: ["C1::L01"]))
        #expect(ids(f) == ["C1-L01-1"])
    }

    @Test("unpicking the last unit leaves the course off, not whole")
    func lastUnitOff() {
        #expect(Deck.toggleUnit(DeckFilter(units: ["C1::L01"]), course: "C1", unit: "L01") == DeckFilter())
    }

    @Test("toggling a narrowed course off clears its units too")
    func courseOffClearsUnits() {
        let f = Deck.toggleCourse(DeckFilter(courses: ["C2"], units: ["C1::L01", "C1::L02"]), "C1")
        #expect(f == DeckFilter(courses: ["C2"]))
    }

    @Test("courseSelection reports off / all / some")
    func selectionStates() {
        let f = DeckFilter(courses: ["C2"], units: ["C1::L01"])
        #expect(Deck.selection(f, course: "C1") == .some)
        #expect(Deck.selection(f, course: "C2") == .all)
        #expect(Deck.selection(f, course: "C3") == .off)
    }

    @Test("a whole course reports every one of its units as on")
    func wholeCourseUnitsOn() {
        let f = DeckFilter(courses: ["C1"])
        #expect(Deck.isUnitOn(f, course: "C1", unit: "Lab1"))
        #expect(!Deck.isUnitOn(f, course: "C2", unit: "Ch1"))
    }

    @Test("a narrowed course reports only the picked units as on")
    func narrowedCourseUnitsOn() {
        let f = DeckFilter(units: ["C1::L01"])
        #expect(Deck.isUnitOn(f, course: "C1", unit: "L01"))
        #expect(!Deck.isUnitOn(f, course: "C1", unit: "L02"))
    }

    @Test("a filter that matches nothing falls back to the whole deck")
    func noMatchFallsBack() {
        #expect(ids(DeckFilter(units: ["C1::Gone"])) == deck.map(\.id))
    }

    @Test("pruneFilter drops courses and units the deck no longer has")
    func prune() {
        let f = Deck.prune(DeckFilter(courses: ["C1", "C9"], units: ["C2::Ch1", "C2::Gone"]),
                           courses: ["C1", "C2"], unitKeys: ["C1::L01", "C2::Ch1"])
        #expect(f == DeckFilter(courses: ["C1"], units: ["C2::Ch1"]))
    }

    // From lib/dsai.ts.

    @Test func unitLabels() {
        #expect(Deck.unitLabel(course: "COM6001", unit: "Lecture_1", decks: ["COM6001_Lecture_1"]) == "Lecture 1")
        #expect(Deck.unitLabel(course: "COM6001", unit: "Lab1", decks: ["COM6001_Lab_1"]) == "Lab 1")
        #expect(Deck.unitLabel(course: "C", unit: "Lab1", decks: ["a", "b"]) == "Lab1")
    }

    @Test func unitsSortNumericallyAndCount() {
        let items = [
            Self.card("C2", "Ch1", 1),
            Self.card("C1", "Lecture_10", 2),
            Self.card("C1", "Lecture_2", 3),
            Self.card("C1", "Lecture_10", 4),
        ]
        #expect(Deck.units(items) == [
            DeckUnit(course: "C1", unit: "Lecture_2", label: "Lecture 2", count: 1),
            DeckUnit(course: "C1", unit: "Lecture_10", label: "Lecture 10", count: 2),
            DeckUnit(course: "C2", unit: "Ch1", label: "Ch1", count: 1),
        ])
        #expect(Deck.courses(items) == ["C1", "C2"])
    }
}
