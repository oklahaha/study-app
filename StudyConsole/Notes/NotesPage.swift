import Foundation
import SwiftUI

nonisolated enum NotesNav: Equatable, Sendable {
    case allow
    case openNote(String)
    case openExternal(URL)
    case block
}

/// A revision-notes lecture as a local web page: the note's HTML with the bundled KaTeX auto-render
/// and notes.css, which resolve against the app bundle.
nonisolated enum NotesPage {
    static func html(for note: Note, theme: ColorScheme? = nil, fontScale: Double = 1.0, bodySize: Double = 17) -> String {
        let themeAttr: String = switch theme {
        case .light: #" data-theme="light""#
        case .dark: #" data-theme="dark""#
        default: ""
        }
        let clampedScale = min(1.4, max(0.85, fontScale))
        let scaleStyle = String(format: "--note-scale: %.2f; --note-size: %.1fpx;", clampedScale, bodySize)
        return #"""
        <!DOCTYPE html>
        <html lang="zh-HK"\#(themeAttr) style="\#(scaleStyle)">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <link rel="stylesheet" href="katex.min.css">
        <link rel="stylesheet" href="notes.css">
        <script defer src="katex.min.js"></script>
        <script defer src="auto-render.min.js" onload="renderMathInElement(document.body, {
          delimiters: [{left: '$$', right: '$$', display: true}, {left: '\\(', right: '\\)', display: false}],
          throwOnError: false
        })"></script>
        </head>
        <body><main class="notes-prose"><p class="meta">\#(escape(note.meta))</p>\#(note.html)</main></body>
        </html>
        """#
    }

    /// Where the reader serves the page from. A custom scheme, because WebKit drops a link to
    /// file:///dsai/notes/… as outside the sandbox before the navigation decider sees it.
    static let baseURL = URL(string: "studyconsole://notes/")!

    /// The page itself (with or without a #fragment) may load; /dsai/notes/<slug> opens that lecture in
    /// the app; http(s) opens in Safari; anything else is blocked.
    static func decision(for url: URL, baseURL: URL) -> NotesNav {
        let scheme = url.scheme?.lowercased()
        if scheme == "http" || scheme == "https" { return .openExternal(url) }
        guard scheme == baseURL.scheme?.lowercased(), url.host == baseURL.host else { return .block }
        if url.path == baseURL.path { return .allow }
        let prefix = "/dsai/notes/"
        guard url.path.hasPrefix(prefix) else { return .block }
        let slug = String(url.path.dropFirst(prefix.count))
        return slug.isEmpty || slug.contains("/") ? .block : .openNote(slug)
    }

    private static let mimeTypes = ["css": "text/css", "js": "text/javascript", "woff2": "font/woff2"]

    /// A file the page asks for at the base URL: only its stylesheets, scripts and fonts, from the bundle.
    static func resource(for url: URL) -> (data: Data, mimeType: String)? {
        guard url.scheme == baseURL.scheme, let mimeType = mimeTypes[url.pathExtension],
              let file = Bundle.main.url(forResource: url.deletingPathExtension().lastPathComponent,
                                         withExtension: url.pathExtension),
              let data = try? Data(contentsOf: file) else { return nil }
        return (data, mimeType)
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
