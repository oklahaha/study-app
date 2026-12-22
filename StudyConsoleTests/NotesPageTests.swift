import Foundation
import SwiftUI
import Testing
@testable import StudyConsole

struct NotesPageTests {
    let base = URL(fileURLWithPath: "/app/")

    @Test func linksOpenLecturesOrSafariAndNothingElse() {
        #expect(NotesPage.decision(for: base, baseURL: base) == .allow)
        #expect(NotesPage.decision(for: URL(string: "file:///app/#s3")!, baseURL: base) == .allow)
        #expect(NotesPage.decision(for: URL(string: "file:///dsai/notes/COM6001-w3")!, baseURL: base) == .openNote("COM6001-w3"))
        #expect(NotesPage.decision(for: URL(string: "https://cloud.google.com/vertex-ai")!, baseURL: base)
                == .openExternal(URL(string: "https://cloud.google.com/vertex-ai")!))
        #expect(NotesPage.decision(for: URL(string: "javascript:alert(1)")!, baseURL: base) == .block)
        #expect(NotesPage.decision(for: URL(string: "file:///etc/passwd")!, baseURL: base) == .block)
        #expect(NotesPage.decision(for: URL(string: "file:///dsai/notes/")!, baseURL: base) == .block)
    }

    /// The reader serves its page from a custom scheme: WebKit drops a file:///dsai/notes/… link as
    /// outside the sandbox before the navigation decider ever sees it.
    @Test func customSchemeLinksRouteTheSameWay() {
        let base = NotesPage.baseURL
        #expect(base.scheme != "file")
        #expect(NotesPage.decision(for: base, baseURL: base) == .allow)
        #expect(NotesPage.decision(for: URL(string: "#s2", relativeTo: base)!.absoluteURL, baseURL: base) == .allow)
        #expect(NotesPage.decision(for: URL(string: "/dsai/notes/COM6001-w3", relativeTo: base)!.absoluteURL, baseURL: base)
                == .openNote("COM6001-w3"))
        #expect(NotesPage.decision(for: URL(string: "katex.min.css", relativeTo: base)!.absoluteURL, baseURL: base) == .block)
    }

    @Test func schemeHandlerServesOnlyThePagesOwnFiles() {
        let base = NotesPage.baseURL
        #expect(NotesPage.resource(for: URL(string: "katex.min.css", relativeTo: base)!)?.mimeType == "text/css")
        #expect(NotesPage.resource(for: URL(string: "auto-render.min.js", relativeTo: base)!)?.mimeType == "text/javascript")
        #expect(NotesPage.resource(for: URL(string: "KaTeX_Main-Regular.woff2", relativeTo: base)!)?.mimeType == "font/woff2")
        #expect(NotesPage.resource(for: URL(string: "questions.json", relativeTo: base)!) == nil)
        #expect(NotesPage.resource(for: URL(string: "missing.css", relativeTo: base)!) == nil)
        #expect(NotesPage.resource(for: URL(string: "file:///etc/hosts")!) == nil)
    }

    @Test func pageWrapsTheNoteWithKaTeXAndEscapesTheMeta() {
        let note = Note(slug: "C-1", course: "C", courseTitle: "Course", unitLabel: "Lecture 1", title: "Title",
                        meta: "A <b> & B", headings: [], html: "<h2 id=\"s1\">Hi \\(x^2\\)</h2>")
        let html = NotesPage.html(for: note)
        #expect(html.contains(#"lang="zh-HK""#))
        #expect(html.contains("katex.min.css"))
        #expect(html.contains("notes.css"))
        #expect(html.contains("auto-render.min.js"))
        #expect(html.contains(note.html))
        #expect(html.contains("A &lt;b&gt; &amp; B"))
        #expect(!html.contains("A <b> & B"))
        #expect(html.components(separatedBy: "left:").count - 1 == 2, "exactly two delimiters: $$…$$ and \\(…\\)")
    }

    @Test func pageInjectsExplicitThemeAndFontScale() {
        let note = Note(slug: "C-1", course: "C", courseTitle: "Course", unitLabel: "Lecture 1", title: "Title",
                        meta: "Meta", headings: [], html: "<p>Hi</p>")
        let dark = NotesPage.html(for: note, theme: .dark, fontScale: 1.15)
        #expect(dark.contains(#"data-theme="dark""#))
        #expect(dark.contains("--note-scale: 1.15;"))
        #expect(dark.contains("--note-size: 17.0px;"))

        let light = NotesPage.html(for: note, theme: .light, fontScale: 0.85)
        #expect(light.contains(#"data-theme="light""#))
        #expect(light.contains("--note-scale: 0.85;"))
    }
}
