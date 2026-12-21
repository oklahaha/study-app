import Foundation
import SwiftUI
import OSLog
import UniformTypeIdentifiers

/// A single portable JSON backup of every local store's progress.
nonisolated struct BackupBundle: Codable, Equatable, Sendable {
    var version = 1
    var exportedAt = Date.now
    var app: AppSave?
    var pmle: QuizSave?
    var aif: QuizSave?
    var dsaiQuiz: QuizSave?
    var flashcards: FlashcardSave?
    var mockHistory: MockHistory?
}

nonisolated enum BackupError: Error, LocalizedError, Equatable {
    case invalidJSON(String)
    case emptyBackup
    case rejected(String)
    case unreadableSave([String])
    case restoreInterrupted

    var errorDescription: String? {
        switch self {
        case .invalidJSON(let detail): "Couldn't read backup file: \(detail)"
        case .emptyBackup: "This backup file contains no Study Console progress."
        case .rejected(let reason): "This backup can't be restored: \(reason)."
        case .unreadableSave(let modes):
            "\(modes.formatted(.list(type: .and))) progress couldn't be read and was set aside, so this backup would be missing it."
        case .restoreInterrupted: "The restore failed partway. Close and reopen the app to finish putting your progress back."
        }
    }
}

nonisolated enum BackupCodec {
    static func encode(_ bundle: BackupBundle) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(bundle)
    }

    static func decode(_ data: Data) throws(BackupError) -> BackupBundle {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let bundle: BackupBundle
        do {
            bundle = try decoder.decode(BackupBundle.self, from: data)
        } catch {
            throw .invalidJSON(error.localizedDescription)
        }
        guard bundle.app != nil || bundle.pmle != nil || bundle.aif != nil ||
                bundle.dsaiQuiz != nil || bundle.flashcards != nil || bundle.mockHistory != nil else {
            throw .emptyBackup
        }
        let versions = [bundle.version, bundle.app?.version, bundle.pmle?.version, bundle.aif?.version,
                        bundle.dsaiQuiz?.version, bundle.flashcards?.version, bundle.mockHistory?.version]
        guard versions.allSatisfy({ ($0 ?? 1) <= 1 }) else { throw .rejected("it was made by a newer version of the app") }
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw .invalidJSON("not a JSON object")
        }
        for (section, shape) in exportShapes where json[section] != nil && !(json[section] is NSNull) {
            guard !lacksField(json[section], shape: shape) else { throw .rejected("its \(section) progress is incomplete") }
        }
        // Bookmark lookups scan these lists, so a huge one would stall every screen that checks them.
        guard BookmarkKind.allCases.allSatisfy({ (bundle.app?.bookmarks.keys(for: $0).count ?? 0) <= 10_000 }) else {
            throw .rejected("it holds too many bookmarks")
        }
        let counts = (bundle.app?.activity.days.values.map { $0 } ?? [])
            + (bundle.flashcards?.log.values.flatMap { [$0.newDone, $0.reviewsDone] } ?? [])
        guard counts.allSatisfy({ (0...1_000_000).contains($0) }),
              (bundle.mockHistory?.attempts ?? []).allSatisfy(\.isPlausible) else {
            throw .rejected("it holds counts or scores out of range")
        }
        if let history = bundle.mockHistory, let drafts = history.drafts {
            let completed = Set(history.attempts.map(\.id))
            guard Set(drafts.values.map(\.id)).count == drafts.count,
                  drafts.allSatisfy({ code, draft in
                      [ExamBank.pmle.code, ExamBank.aif.code].contains(code) && draft.bankCode == code
                          && draft.isValid && !completed.contains(draft.id)
                  }) else { throw .rejected("an unfinished mock exam is invalid") }
        }
        return bundle
    }

    /// Every field the exporter writes, at every level, as JSON from each section's empty save. The decoders
    /// default missing fields so older saves still load, which would let a hollow section (`{}`, a null, or
    /// `"bookmarks": {}`) restore as empty progress, so a backup section must hold all of them.
    private static var exportShapes: [String: Any] {
        func shape(_ value: some Encodable) -> Any {
            (try? JSONEncoder().encode(value)).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? [:]
        }
        return ["app": shape(AppSave()), "pmle": shape(QuizSave()), "aif": shape(QuizSave()),
                "dsaiQuiz": shape(QuizSave()), "flashcards": shape(FlashcardSave()), "mockHistory": shape(MockHistory())]
    }

    /// A key of `shape` (recursively, through objects) missing or null in `value`. An empty object in the
    /// shape is a map with no fixed keys (answers, card states), so it asks for nothing inside.
    private static func lacksField(_ value: Any?, shape: Any) -> Bool {
        guard let shape = shape as? [String: Any] else { return false }
        guard let object = value as? [String: Any] else { return true }
        return shape.contains { key, inner in
            object[key] == nil || object[key] is NSNull || lacksField(object[key], shape: inner)
        }
    }

    /// Reads a picked file off the main actor, refusing one too big to be a backup before loading it.
    @concurrent static func read(from url: URL) async throws -> BackupBundle {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 <= 20_000_000 else {
            throw BackupError.rejected("the file is too large to be a Study Console backup")
        }
        return try decode(Data(contentsOf: url))
    }

    static func defaultFilename(date: Date = .now) -> String {
        "StudyConsole-backup-\(SRS.dayKey(date)).json"
    }
}

/// SwiftUI FileDocument wrapper for `.fileExporter`.
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    let data: Data

    init(bundle: BackupBundle) throws {
        data = try BackupCodec.encode(bundle)
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private extension MockAttempt {
    /// What `MockExamEngine.grade` can produce; anything else would trap or mislead in the score views.
    nonisolated var isPlausible: Bool {
        (1...1_000).contains(total) && (0...total).contains(right)
            && (1...86_400).contains(timeLimitSeconds) && (0...timeLimitSeconds).contains(durationSeconds)
            && domainScores.allSatisfy { (1...total).contains($0.total) && (0...$0.total).contains($0.right) }
    }
}

/// The save files a restore is swapping in, written before the first swap and removed after the last. One
/// still there at launch means the app was killed mid-restore, and `recover` puts every listed file back.
nonisolated struct RestoreJournal: Codable, Sendable {
    /// Save file name (all in the journal's folder) -> whether it existed before the restore.
    var files: [String: Bool] = [:]

    /// Run before any store loads. False when a journal is there but couldn't be carried out: it's kept,
    /// and the app must not open its progress (or restore again) until a retry succeeds.
    static func recover(_ journal: SaveFile<RestoreJournal> = SaveFile(name: "restore-journal")) -> Bool {
        do {
            guard let pending = try journal.read() else { return true }
            let folder = journal.url.deletingLastPathComponent()
            for (name, hadFile) in pending.files {
                try SaveSwap.rollback(folder.appending(path: name), hadFile: hadFile)
            }
            try FileManager.default.removeItem(at: journal.url)
            return true
        } catch {
            Logger(subsystem: "com.oklahaha.StudyConsole", category: "Restore")
                .error("Couldn't undo an interrupted restore: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
