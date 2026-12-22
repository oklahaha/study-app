import SwiftUI
import WebKit

/// One lecture in a web view with the bundled KaTeX, Find in page, persisted scroll position,
/// text size controls, bookmarks, and cross-links to Flashcards / DSAI Quiz.
struct NoteReaderView: View {
    let note: Note
    let notes: [Note]
    private let app: AppStore

    @Environment(Library.self) private var library
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var page: WebPage
    @State private var showFind = false
    @State private var allowScrollSaving = false

    private static let fontScales: [(label: String, value: Double)] = [
        ("Smaller (85%)", 0.85),
        ("Default (100%)", 1.0),
        ("Large (115%)", 1.15),
        ("Extra large (130%)", 1.3),
    ]

    init(note: Note, notes: [Note], app: AppStore) {
        self.note = note
        self.notes = notes
        self.app = app
        var configuration = WebPage.Configuration()
        configuration.urlSchemeHandlers[URLScheme(NotesPage.baseURL.scheme!)!] = BundleSchemeHandler()
        _page = State(initialValue: WebPage(configuration: configuration, navigationDecider: NotesDecider(
            onNote: { app.dsaiPath.append(.note($0)) },
            onExternal: { UIApplication.shared.open($0) })))
    }

    private var bodySize: Double {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        return UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits).pointSize
    }

    private var siblings: [Note] { notes.filter { $0.course == note.course } }
    private var prevNote: Note? { neighbour(-1) }
    private var nextNote: Note? { neighbour(1) }

    var body: some View {
        let isBookmarked = app.isBookmarked(.notes, key: note.slug)
        WebView(page)
            .webViewContentBackground(.hidden)
            .background(Color(.systemBackground))
            .findNavigator(isPresented: $showFind)
            .webViewOnScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, y in
                if allowScrollSaving && y >= 0 {
                    app.saveNoteScroll(note.slug, offset: Double(y))
                }
            }
            .navigationTitle(note.title)
            .navigationSubtitle(note.unitLabel)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar) // else the tab bar covers the lecture bar
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(isBookmarked ? "Remove bookmark" : "Bookmark",
                           systemImage: isBookmarked ? "bookmark.fill" : "bookmark") {
                        app.toggleBookmark(.notes, key: note.slug)
                        Haptics.select()
                    }
                    Menu("Contents", systemImage: "list.bullet") {
                        ForEach(note.headings, id: \.id) { heading in
                            Button(DSAILink.plainHeading(heading.text)) {
                                Task {
                                    _ = try? await page.callJavaScript(
                                        "document.getElementById(id)?.scrollIntoView({behavior: 'smooth', block: 'start'})",
                                        arguments: ["id": heading.id])
                                }
                            }
                        }
                    }
                    .disabled(note.headings.isEmpty)
                    Menu("More", systemImage: "ellipsis") {
                        Button("Find in lecture", systemImage: "magnifyingglass") {
                            showFind = true
                        }
                        Menu("Practice", systemImage: "bolt") {
                            practiceOptions
                        }
                        Menu("Notes text size", systemImage: "textformat.size") {
                            ForEach(Self.fontScales, id: \.value) { option in
                                Button {
                                    app.setNoteFontScale(option.value)
                                } label: {
                                    if abs(app.settings.noteFontScale - option.value) < 0.01 {
                                        Label(option.label, systemImage: "checkmark")
                                    } else {
                                        Text(option.label)
                                    }
                                }
                            }
                        }
                    }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button { open(offset: -1) } label: {
                        Label(prevNote?.unitLabel ?? "Previous", systemImage: "chevron.backward")
                            .labelStyle(.titleAndIcon)
                            .lineLimit(1)
                    }
                    .disabled(prevNote == nil)
                    Spacer()
                    Button { open(offset: 1) } label: {
                        NavLabel(title: nextNote?.unitLabel ?? "Next", systemImage: "chevron.forward", trailingIcon: true)
                            .lineLimit(1)
                    }
                    .disabled(nextNote == nil)
                }
            }
            .onDisappear { app.flushReadingPosition() }
            .task(id: note.slug) {
                app.flushReadingPosition() // the note just left, when Previous / Next switch in place
                allowScrollSaving = false
                app.recordNoteOpened(note.slug)
                let html = NotesPage.html(for: note, theme: app.settings.colorScheme,
                                          fontScale: app.settings.noteFontScale, bodySize: bodySize)
                do {
                    for try await event in page.load(html: html, baseURL: NotesPage.baseURL) {
                        if case .finished = event {
                            let savedY = app.noteScrollOffset(for: note.slug)
                            if savedY > 0 {
                                _ = try? await page.callJavaScript("window.scrollTo(0, y)", arguments: ["y": savedY])
                            }
                            allowScrollSaving = true
                        }
                    }
                } catch {
                    allowScrollSaving = true
                }
            }
            .onChange(of: app.settings.colorScheme) { _, scheme in
                Task { await applyAppearance(scheme) }
            }
            .onChange(of: app.settings.noteFontScale) { _, scale in
                Task {
                    _ = try? await page.callJavaScript(
                        "document.documentElement.style.setProperty('--note-scale', String(scale))",
                        arguments: ["scale": scale])
                }
            }
            .onChange(of: bodySize) { _, size in
                Task {
                    _ = try? await page.callJavaScript(
                        "document.documentElement.style.setProperty('--note-size', size + 'px')",
                        arguments: ["size": size])
                }
            }
    }

    @ViewBuilder private var practiceOptions: some View {
        if case .ready(let store) = library.flashcards {
            practiceButton("Flashcards", filter: DSAILink.filter(for: note, in: store.cards),
                           action: library.practiceFlashcards)
        } else {
            Button("Flashcards unavailable") {}.disabled(true)
        }
        if case .ready(let store) = library.dsaiQuiz {
            practiceButton("DSAI quiz", filter: DSAILink.filter(for: note, in: store.items),
                           action: library.practiceQuiz)
        } else {
            Button("DSAI quiz unavailable") {}.disabled(true)
        }
    }

    private func practiceButton(_ title: String, filter: DeckFilter, action: @escaping (DeckFilter) -> Void) -> some View {
        let scope = filter.isEmpty ? "Unavailable" : filter.units.isEmpty ? "Whole course" : "This lecture"
        return Button("\(title) · \(scope)") { action(filter) }
            .disabled(filter.isEmpty)
    }

    private func applyAppearance(_ scheme: ColorScheme?) async {
        let js: String = switch scheme {
        case .light: "document.documentElement.dataset.theme = 'light'"
        case .dark: "document.documentElement.dataset.theme = 'dark'"
        default: "delete document.documentElement.dataset.theme"
        }
        _ = try? await page.callJavaScript(js)
    }

    private func neighbour(_ offset: Int) -> Note? {
        guard let i = siblings.firstIndex(where: { $0.slug == note.slug }),
              siblings.indices.contains(i + offset) else { return nil }
        return siblings[i + offset]
    }

    /// Previous and next replace this lecture rather than stacking up.
    private func open(offset: Int) {
        guard let next = neighbour(offset), !app.dsaiPath.isEmpty else { return }
        app.dsaiPath[app.dsaiPath.count - 1] = .note(next.slug)
    }
}

/// Serves the page's KaTeX and notes.css from the bundle at `NotesPage.baseURL`.
private struct BundleSchemeHandler: URLSchemeHandler {
    func reply(for request: URLRequest) -> some AsyncSequence<URLSchemeTaskResult, any Error> {
        AsyncThrowingStream { continuation in
            guard let url = request.url, let file = NotesPage.resource(for: url) else {
                continuation.finish(throwing: URLError(.fileDoesNotExist))
                return
            }
            continuation.yield(.response(URLResponse(url: url, mimeType: file.mimeType,
                                                     expectedContentLength: file.data.count, textEncodingName: "utf-8")))
            continuation.yield(.data(file.data))
            continuation.finish()
        }
    }
}

/// Applies `NotesPage.decision` to every navigation the page attempts.
private struct NotesDecider: WebPage.NavigationDeciding {
    let onNote: @MainActor (String) -> Void
    let onExternal: @MainActor (URL) -> Void

    mutating func decidePolicy(for action: WebPage.NavigationAction,
                               preferences: inout WebPage.NavigationPreferences) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        switch NotesPage.decision(for: url, baseURL: NotesPage.baseURL) {
        case .allow:
            return .allow
        case .openNote(let slug):
            onNote(slug)
            return .cancel
        case .openExternal(let url):
            onExternal(url)
            return .cancel
        case .block:
            return .cancel
        }
    }
}
