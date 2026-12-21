import Testing
@testable import StudyConsole

struct DSAILinkTests {
    @MainActor @Test func linkedNotesKeepTheStudyRouteWhileSearchStartsAtNotes() {
        let app = AppStore(save: Fixtures.tempSave("links"))
        let library = Library(app: app, mockHistory: MockHistoryStore(save: Fixtures.tempSave("history")))
        app.selectedTab = .dsai
        for origin in [DSAIRoute.flashcards, .quiz] {
            app.dsaiPath = [origin]
            library.openStudyNote(slug: "lecture")
            #expect(app.dsaiPath == [origin, .note("lecture")])
            app.dsaiPath.removeLast()
            #expect(app.dsaiPath == [origin])
        }
        app.selectedTab = .today
        library.openNote(slug: "global")
        #expect(app.dsaiPath == [.notes, .note("global")])
        #expect(app.selectedTab == .dsai)
    }

    @Test func normalizesUnitTokensAcrossNamingConventions() {
        #expect(DSAILink.normalizedUnitToken("Week 8") == "8")
        #expect(DSAILink.normalizedUnitToken("Lecture_08") == "8")
        #expect(DSAILink.normalizedUnitToken("Lecture_8A") == "8a")
        #expect(DSAILink.normalizedUnitToken("Chapter 4A") == "4a")
        #expect(DSAILink.normalizedUnitToken("Module 2b") == "2b")
        #expect(DSAILink.normalizedUnitToken("Final Exam Revision") == nil)
    }

    @Test func mapsBetweenNotesAndUnitsInBundledContent() throws {
        let notes = try ContentLoader.load([Note].self, file: "notes.json")
        let cards = try ContentLoader.load([Card].self, file: "cards.json")

        // Every bundled card unit resolves to a real revision note.
        for unit in Deck.units(cards) {
            let match = DSAILink.note(forCourse: unit.course, unit: unit.unit, in: notes)
            #expect(match != nil, "Expected a matching note for \(unit.course)::\(unit.unit)")
        }

        // Week 8 in COM6002 maps to Lecture_8A; revision pages fall back to their whole course.
        if let w8 = notes.first(where: { $0.slug == "COM6002-w8" }) {
            #expect(DSAILink.filter(for: w8, in: cards) == DeckFilter(units: ["COM6002::Lecture_8A"]))
        }
        if let rev = notes.first(where: { $0.slug == "COM6001-revision" }) {
            #expect(DSAILink.filter(for: rev, in: cards) == DeckFilter(courses: ["COM6001"]))
        }
    }

    @Test func practiceDistinguishesLectureCourseAndMissingContent() {
        let note = Note(slug: "week", course: "C", courseTitle: "Course", unitLabel: "Week 3",
                        title: "Lecture", meta: "", headings: [], html: "")
        let other = Fixtures.card("1", course: "D", unit: "Lecture_3")
        let earlier = Fixtures.card("2", course: "C", unit: "Lecture_2")
        let matching = Fixtures.card("3", course: "C", unit: "Lecture_3")
        #expect(DSAILink.filter(for: note, in: [other]).isEmpty)
        #expect(DSAILink.filter(for: note, in: [other, earlier]) == DeckFilter(courses: ["C"]))
        #expect(DSAILink.filter(for: note, in: [earlier, matching]) == DeckFilter(units: ["C::Lecture_3"]))
    }

    @Test func cleansLatexInNoteHeadings() {
        #expect(DSAILink.plainHeading(#"8. \( A=\boldsymbol{X}'\boldsymbol{X} \) 嘅性質"#) == "8. A=X'X 嘅性質")
        #expect(DSAILink.plainHeading(#"6. Critical-value approach：三種 \(H_1\)（slide 14）"#) == "6. Critical-value approach：三種 H_1（slide 14）")
    }
}
