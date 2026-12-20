import Foundation
import OSLog

/// One mode's progress as a JSON file in Application Support.
nonisolated struct SaveFile<T: Codable & Sendable>: Sendable {
    private static var logger: Logger { Logger(subsystem: "com.oklahaha.StudyConsole", category: "SaveFile") }

    let url: URL

    init(name: String, directory: URL = .applicationSupportDirectory) {
        url = directory.appending(path: "\(name).json")
    }

    /// nil when there is no file yet. A file that can't be read is renamed aside
    /// (`<name>.corrupt-<unix seconds>-<short id>.json`) rather than left to be overwritten, and the mode starts fresh.
    func load() -> T? {
        do {
            return try read()
        } catch {
            Self.logger.error("Failed to load \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
        let name = url.deletingPathExtension().lastPathComponent
        let stamp = Int(Date().timeIntervalSince1970)
        let suffix = String(UUID().uuidString.prefix(8))
        let aside = url.deletingLastPathComponent()
            .appending(path: "\(name).corrupt-\(stamp)-\(suffix).json")
        do {
            try FileManager.default.moveItem(at: url, to: aside)
        } catch {
            Self.logger.error("Failed to move corrupt save \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
        return nil
    }

    /// A save that couldn't be read is still set aside, so this mode's progress is lost until a restore
    /// replaces it. It's on disk, not in memory, so it outlives the empty save the mode then writes.
    var hasUnreadableCopy: Bool { !unreadableCopies.isEmpty }

    func discardUnreadableCopies() {
        for copy in unreadableCopies { try? FileManager.default.removeItem(at: copy) }
    }

    private var unreadableCopies: [URL] {
        let folder = url.deletingLastPathComponent()
        let prefix = url.deletingPathExtension().lastPathComponent + ".corrupt-"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasPrefix(prefix) }.map { folder.appending(path: $0) }
    }

    /// nil when there is no file yet; throws, touching nothing, when the file can't be read.
    func read() throws -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }

    func save(_ value: T) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }

    /// Writes `value` beside the file, leaving the file itself alone until `commit`. A restore stages every
    /// file before committing any, so a full disk fails it before anything is replaced.
    func stage(_ value: T) throws -> URL {
        let staged = url.deletingPathExtension().appendingPathExtension("staged.json")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: staged, options: .atomic)
        return staged
    }

    /// Saves and logs any disk error rather than dropping it completely silently.
    func saveLoggingErrors(_ value: T) {
        do {
            try save(value)
        } catch {
            Self.logger.error("Failed to save \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Swaps restored save files in with hard links and renames, which need no free space, and never leave a
/// moment with no live file: the old one is linked as `<name>.previous.json`, then the new one renamed over it.
nonisolated enum SaveSwap {
    static func previous(_ url: URL) -> URL { url.deletingPathExtension().appendingPathExtension("previous.json") }

    /// Keeps the live file as `.previous.json`; returns whether there was one.
    static func keepPrevious(_ url: URL) throws -> Bool {
        let previous = previous(url)
        unlink(previous.path)
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        guard link(url.path, previous.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        return true
    }

    /// Atomically replaces `to` with `from`.
    static func move(_ from: URL, to: URL) throws {
        guard rename(from.path, to.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Puts back what `keepPrevious` kept, through a temporary link so `.previous.json` stays: a recovery
    /// cut short can run again from the start. Safe for a file whose new version never went in.
    static func rollback(_ url: URL, hadFile: Bool) throws {
        guard hadFile else {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return
        }
        let temporary = url.deletingPathExtension().appendingPathExtension("rollback.json")
        unlink(temporary.path)
        guard link(previous(url).path, temporary.path) == 0 else { throw CocoaError(.fileReadNoSuchFile) }
        try move(temporary, to: url)
        unlink(temporary.path) // left behind when it and the live file were already the same file
    }
}
