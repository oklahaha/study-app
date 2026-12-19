import SwiftUI
import WebKit

/// One lecture in a web view with the bundled KaTeX. Links to other lectures open them in the app,
/// web links open in Safari, and nothing else navigates.
struct NoteReaderView: View {
    let note: Note
    let notes: [Note]
    private let app: AppStore
    @State private var page: WebPage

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

    private var siblings: [Note] { notes.filter { $0.course == note.course } }

    var body: some View {
        WebView(page)
            .navigationTitle(note.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu("Contents", systemImage: "list.bullet") {
                        ForEach(note.headings, id: \.id) { heading in
                            Button(heading.text) {
                                Task {
                                    _ = try? await page.callJavaScript("document.getElementById(id)?.scrollIntoView()",
                                                                       arguments: ["id": heading.id])
                                }
                            }
                        }
                    }
                    .disabled(note.headings.isEmpty)
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Previous lecture", systemImage: "chevron.backward") { open(offset: -1) }
                        .disabled(neighbour(-1) == nil)
                    Spacer()
                    Text(note.unitLabel).font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Button("Next lecture", systemImage: "chevron.forward") { open(offset: 1) }
                        .disabled(neighbour(1) == nil)
                }
            }
            .task(id: note.slug) {
                page.load(html: NotesPage.html(for: note), baseURL: NotesPage.baseURL)
            }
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
    static let baseURL = NotesPage.baseURL
    let onNote: @MainActor (String) -> Void
    let onExternal: @MainActor (URL) -> Void

    mutating func decidePolicy(for action: WebPage.NavigationAction,
                               preferences: inout WebPage.NavigationPreferences) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        switch NotesPage.decision(for: url, baseURL: Self.baseURL) {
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
