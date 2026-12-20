import Testing
@testable import StudyConsole

struct DSAILinkTests {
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

    @Test func cleansLatexInNoteHeadings() {
        #expect(DSAILink.plainHeading(#"8. \( A=\boldsymbol{X}'\boldsymbol{X} \) 嘅性質"#) == "8. A=X'X 嘅性質")
        #expect(DSAILink.plainHeading(#"6. Critical-value approach：三種 \(H_1\)（slide 14）"#) == "6. Critical-value approach：三種 H_1（slide 14）")
    }
}
