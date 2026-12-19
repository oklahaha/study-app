import Foundation

/// One mode's progress as a JSON file in Application Support.
nonisolated struct SaveFile<T: Codable & Sendable>: Sendable {
    let url: URL

    init(name: String, directory: URL = .applicationSupportDirectory) {
        url = directory.appending(path: "\(name).json")
    }

    /// nil when there is no file yet. A file that can't be read is renamed aside
    /// (`<name>.corrupt-<unix seconds>.json`) rather than left to be overwritten, and the mode starts fresh.
    func load() -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        if let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(T.self, from: data) {
            return value
        }
        let name = url.deletingPathExtension().lastPathComponent
        let aside = url.deletingLastPathComponent()
            .appending(path: "\(name).corrupt-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: url, to: aside)
        return nil
    }

    func save(_ value: T) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
