import Observation
import SwiftUI

enum AppTab: Hashable { case today, exams, dsai }

nonisolated enum BookmarkKind: String, Codable, Hashable, CaseIterable, Sendable {
    case pmle, aif, dsaiQuiz, flashcards, notes
}

/// Saved bookmarks per mode, keyed by stable item key / slug so content updates never lose them.
nonisolated struct Bookmarks: Codable, Equatable, Sendable {
    var pmle: [String] = []
    var aif: [String] = []
    var dsaiQuiz: [String] = []
    var flashcards: [String] = []
    var notes: [String] = []

    init(pmle: [String] = [], aif: [String] = [], dsaiQuiz: [String] = [], flashcards: [String] = [], notes: [String] = []) {
        self.pmle = pmle
        self.aif = aif
        self.dsaiQuiz = dsaiQuiz
        self.flashcards = flashcards
        self.notes = notes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pmle = try c.decodeIfPresent([String].self, forKey: .pmle) ?? []
        aif = try c.decodeIfPresent([String].self, forKey: .aif) ?? []
        dsaiQuiz = try c.decodeIfPresent([String].self, forKey: .dsaiQuiz) ?? []
        flashcards = try c.decodeIfPresent([String].self, forKey: .flashcards) ?? []
        notes = try c.decodeIfPresent([String].self, forKey: .notes) ?? []
    }

    func keys(for kind: BookmarkKind) -> [String] {
        switch kind {
        case .pmle: pmle
        case .aif: aif
        case .dsaiQuiz: dsaiQuiz
        case .flashcards: flashcards
        case .notes: notes
        }
    }

    mutating func setKeys(_ keys: [String], for kind: BookmarkKind) {
        switch kind {
        case .pmle: pmle = keys
        case .aif: aif = keys
        case .dsaiQuiz: dsaiQuiz = keys
        case .flashcards: flashcards = keys
        case .notes: notes = keys
        }
    }

    func contains(_ kind: BookmarkKind, key: String) -> Bool {
        keys(for: kind).contains(key)
    }

    mutating func toggle(_ kind: BookmarkKind, key: String) {
        var list = keys(for: kind)
        if let i = list.firstIndex(of: key) {
            list.remove(at: i)
        } else {
            list.append(key)
        }
        setKeys(list, for: kind)
    }
}

/// App-wide settings, bookmarks, reading state and the streak's activity log. A mode's reset never touches these.
nonisolated struct AppSave: Codable, Equatable, Sendable {
    var version = 1
    var reminderOn = false
    var reminderHour = 19
    var reminderMinute = 0
    var activity = ActivityLog()
    /// "light" or "dark"; nil (or anything else) follows the system. Optional so older saves still decode.
    var appearance: String?
    var bookmarks = Bookmarks()
    var noteScrollOffsets: [String: Double] = [:]
    var lastOpenedNote: String? = nil
    var readNotes: [String] = []
    var noteFontScale: Double = 1.0
    /// Position in `DynamicTypeSize.allCases`; nil follows the system. Optional so older saves and backups still load.
    var textSize: Int?

    init(version: Int = 1, reminderOn: Bool = false, reminderHour: Int = 19, reminderMinute: Int = 0,
         activity: ActivityLog = ActivityLog(), appearance: String? = nil, bookmarks: Bookmarks = Bookmarks(),
         noteScrollOffsets: [String: Double] = [:], lastOpenedNote: String? = nil, readNotes: [String] = [],
         noteFontScale: Double = 1.0) {
        self.version = version
        self.reminderOn = reminderOn
        self.reminderHour = reminderHour
        self.reminderMinute = reminderMinute
        self.activity = activity
        self.appearance = appearance
        self.bookmarks = bookmarks
        self.noteScrollOffsets = noteScrollOffsets
        self.lastOpenedNote = lastOpenedNote
        self.readNotes = readNotes
        self.noteFontScale = noteFontScale
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        reminderOn = try c.decodeIfPresent(Bool.self, forKey: .reminderOn) ?? false
        reminderHour = min(23, max(0, try c.decodeIfPresent(Int.self, forKey: .reminderHour) ?? 19))
        reminderMinute = min(59, max(0, try c.decodeIfPresent(Int.self, forKey: .reminderMinute) ?? 0))
        activity = try c.decodeIfPresent(ActivityLog.self, forKey: .activity) ?? ActivityLog()
        appearance = try c.decodeIfPresent(String.self, forKey: .appearance)
        bookmarks = try c.decodeIfPresent(Bookmarks.self, forKey: .bookmarks) ?? Bookmarks()
        noteScrollOffsets = try c.decodeIfPresent([String: Double].self, forKey: .noteScrollOffsets) ?? [:]
        lastOpenedNote = try c.decodeIfPresent(String.self, forKey: .lastOpenedNote)
        readNotes = try c.decodeIfPresent([String].self, forKey: .readNotes) ?? []
        noteFontScale = min(1.4, max(0.85, try c.decodeIfPresent(Double.self, forKey: .noteFontScale) ?? 1.0))
        textSize = try c.decodeIfPresent(Int.self, forKey: .textSize)
            .map { min(DynamicTypeSize.allCases.count - 1, max(0, $0)) }
    }

    var dynamicTypeSize: DynamicTypeSize? { textSize.map { DynamicTypeSize.allCases[$0] } }

    var colorScheme: ColorScheme? {
        switch appearance {
        case "light": .light
        case "dark": .dark
        default: nil
        }
    }
}

@MainActor @Observable final class AppStore {
    var selectedTab: AppTab = .today
    var examsPath: [ExamRoute] = []
    var dsaiPath: [DSAIRoute] = []
    private(set) var settings: AppSave {
        didSet { if settings.bookmarks != oldValue.bookmarks { bookmarkSets = Self.sets(settings.bookmarks) } }
    }
    /// Bookmark lookups run per card and per question while building runs and reminders, so they use Sets.
    private var bookmarkSets: [BookmarkKind: Set<String>]

    let file: SaveFile<AppSave>
    private let now: () -> Date
    private let calendar: Calendar

    init(save: SaveFile<AppSave>, now: @escaping () -> Date = { .now }, calendar: Calendar = .current) {
        file = save
        self.now = now
        self.calendar = calendar
        let loaded = save.load() ?? AppSave()
        settings = loaded
        bookmarkSets = Self.sets(loaded.bookmarks)
    }

    private static func sets(_ b: Bookmarks) -> [BookmarkKind: Set<String>] {
        Dictionary(uniqueKeysWithValues: BookmarkKind.allCases.map { ($0, Set(b.keys(for: $0))) })
    }

    var streak: Int { streak(at: now()) }
    var todayActions: Int { todayActions(at: now()) }

    func streak(at date: Date) -> Int {
        Streak.current(settings.activity, now: date, calendar: calendar)
    }

    func todayActions(at date: Date) -> Int {
        settings.activity.days[SRS.dayKey(date, calendar: calendar)] ?? 0
    }

    func recordStudyAction() {
        settings.activity.record(now(), calendar: calendar)
        persist()
    }

    /// Takes back the action recorded at `date`, which may be yesterday if Undo came after midnight.
    func undoStudyAction(at date: Date) {
        settings.activity.undo(date, calendar: calendar)
        persist()
    }

    func setReminder(on: Bool, hour: Int, minute: Int) {
        settings.reminderOn = on
        settings.reminderHour = min(23, max(0, hour))
        settings.reminderMinute = min(59, max(0, minute))
        persist()
    }

    func setAppearance(_ scheme: ColorScheme?) {
        settings.appearance = scheme == .dark ? "dark" : scheme == .light ? "light" : nil
        persist()
    }

    /// nil follows the system's text size.
    func setTextSize(_ size: DynamicTypeSize?) {
        settings.textSize = size.flatMap { DynamicTypeSize.allCases.firstIndex(of: $0) }
        persist()
    }

    // MARK: - Bookmarks

    func isBookmarked(_ kind: BookmarkKind, key: String) -> Bool {
        bookmarkSets[kind]?.contains(key) ?? false
    }

    func toggleBookmark(_ kind: BookmarkKind, key: String) {
        settings.bookmarks.toggle(kind, key: key)
        persist()
    }

    /// Add a whole result in one write, keeping existing bookmarks and their order.
    func addBookmarks(_ kind: BookmarkKind, keys: [String]) {
        var seen = bookmarkKeys(for: kind)
        let additions = keys.filter { seen.insert($0).inserted }
        guard !additions.isEmpty else { return }
        let existing = settings.bookmarks.keys(for: kind)
        settings.bookmarks.setKeys(existing + additions, for: kind)
        persist()
    }

    func bookmarkKeys(for kind: BookmarkKind) -> Set<String> {
        bookmarkSets[kind] ?? []
    }

    // MARK: - Notes reading state

    func recordNoteOpened(_ slug: String) {
        var changed = false
        if settings.lastOpenedNote != slug {
            settings.lastOpenedNote = slug
            changed = true
        }
        if !settings.readNotes.contains(slug) {
            settings.readNotes.append(slug)
            changed = true
        }
        if changed { persist() }
    }

    func isNoteRead(_ slug: String) -> Bool {
        settings.readNotes.contains(slug)
    }

    func noteScrollOffset(for slug: String) -> Double {
        settings.noteScrollOffsets[slug] ?? 0
    }

    func saveNoteScroll(_ slug: String, offset: Double) {
        let clamped = max(0, offset.rounded())
        guard abs((settings.noteScrollOffsets[slug] ?? 0) - clamped) >= 12 else { return }
        settings.noteScrollOffsets[slug] = clamped // saved by flushReadingPosition, not on every scroll frame
    }

    /// Writes the scroll positions kept in memory; called when a note closes and when the app backgrounds.
    func flushReadingPosition() {
        persist()
    }

    func setNoteFontScale(_ scale: Double) {
        settings.noteFontScale = min(1.4, max(0.85, scale))
        persist()
    }

    func replaceSettings(_ newSettings: AppSave) {
        settings = newSettings
        persist()
    }

    private func persist() {
        file.saveLoggingErrors(settings)
    }
}
