import Foundation
import Observation

enum Loaded<T> {
    case loading
    case ready(T)
    case failed(String)
}

enum ExamRoute: Hashable { case pmle, aif, mockPMLE, mockAIF }

enum DSAIRoute: Hashable { case flashcards, quiz, notes, note(String) }

/// Loads the bundled data and owns one store per mode. A file that fails to load fails only its own mode.
@MainActor @Observable final class Library {
    private(set) var pmle: Loaded<QuizStore<ExamQuestion>> = .loading
    private(set) var aif: Loaded<QuizStore<ExamQuestion>> = .loading
    private(set) var dsaiQuiz: Loaded<QuizStore<Mcq>> = .loading
    private(set) var flashcards: Loaded<FlashcardStore> = .loading
    private(set) var notes: Loaded<[Note]> = .loading
    private(set) var searchIndex: SearchEngine?
    let mockHistory: MockHistoryStore
    /// A restore failed and couldn't be undone: the app shows only the retry screen, so nothing is saved
    /// over files the next undo will put back.
    var restoreInterrupted = false

    private let app: AppStore
    private var started = false
    private var notesStarted = false

    init(app: AppStore, mockHistory: MockHistoryStore? = nil) {
        self.app = app
        self.mockHistory = mockHistory ?? MockHistoryStore()
    }

    /// Today needs every study file at once, so the four decode together off the main actor.
    func loadStudyContent() async {
        guard !started else { return }
        started = true
        async let pmleFile = Self.decode([ExamQuestion].self, ExamBank.pmle.file)
        async let aifFile = Self.decode([ExamQuestion].self, ExamBank.aif.file)
        async let mcqFile = Self.decode([Mcq].self, "dsai-questions.json")
        async let cardFile = Self.decode([Card].self, "cards.json")

        pmle = examStore(await pmleFile, .pmle)
        aif = examStore(await aifFile, .aif)
        dsaiQuiz = Self.loaded(await mcqFile) { [app] all in
            let mcqs = all.filter(\.isUsable)
            return QuizStore(items: mcqs, save: SaveFile(name: Self.dsaiQuizSave),
                             cut: { Set(Deck.filter(mcqs, $0.deck).map(\.id)) },
                             prune: { QuizFilter(sections: $0.sections, deck: Deck.prune($0.deck, for: mcqs)) },
                             isBookmarked: { app.isBookmarked(.dsaiQuiz, key: $0) },
                             onStudyAction: { app.recordStudyAction() })
        }
        flashcards = Self.loaded(await cardFile) { [app] cards in
            FlashcardStore(cards: cards, save: SaveFile(name: Self.flashcardsSave),
                           isBookmarked: { app.isBookmarked(.flashcards, key: $0) },
                           onStudyAction: { app.recordStudyAction() },
                           onUndoStudyAction: { app.undoStudyAction(at: $0) })
        }
        // Keep the 14-day reminder window fresh on launch once the deck is loaded.
        if app.settings.reminderOn {
            rescheduleReminders()
        }
    }

    func loadNotes() async {
        guard !notesStarted else { return }
        notesStarted = true
        notes = Self.loaded(await Self.decode([Note].self, "notes.json")) { $0 }
        // RootView loads study banks first. Reuse this immutable index for every search sheet.
        let pages = if case .ready(let v) = notes { v } else { [Note]() }
        let cards = if case .ready(let v) = flashcards { v.cards } else { [Card]() }
        let mcqs = if case .ready(let v) = dsaiQuiz { v.items } else { [Mcq]() }
        let google = if case .ready(let v) = pmle { v.items } else { [ExamQuestion]() }
        let aws = if case .ready(let v) = aif { v.items } else { [ExamQuestion]() }
        searchIndex = await SearchEngine.build(notes: pages, cards: cards, mcqs: mcqs, pmle: google, aif: aws)
    }

    /// Replaces the pending reminders: one per day for two weeks while the reminder is on, none when off.
    func rescheduleReminders() {
        if let plan = Self.reminderPlan(app.settings, flashcards, now: .now) {
            ReminderScheduler.reschedule(plan)
        }
    }

    /// The reminders to schedule: none when the setting is off; nil, leaving the pending ones alone, while
    /// the deck can't be counted (still loading, or its file failed).
    static func reminderPlan(_ s: AppSave, _ flashcards: Loaded<FlashcardStore>, now: Date) -> [ReminderPlanItem]? {
        guard s.reminderOn else { return [] }
        guard case .ready(let store) = flashcards else { return nil }
        return Reminder.plan(from: now, hour: s.reminderHour, minute: s.reminderMinute, count: store.studyCount(at:))
    }

    // MARK: - Cross-linking & deep navigation

    func openNote(slug: String) {
        app.dsaiPath = [.notes, .note(slug)]
        app.selectedTab = .dsai
    }

    /// Keep the originating study screen alive, including pending picks and revealed cards.
    func openStudyNote(slug: String) {
        guard app.dsaiPath.last == .quiz || app.dsaiPath.last == .flashcards else { return }
        app.dsaiPath.append(.note(slug))
    }

    func practiceFlashcards(_ filter: DeckFilter) {
        guard case .ready(let store) = flashcards, !filter.isEmpty else { return }
        store.setBookmarkedOnly(false)
        store.setFilter(filter)
        app.dsaiPath = [.flashcards]
        app.selectedTab = .dsai
    }

    func practiceQuiz(_ filter: DeckFilter) {
        guard case .ready(let store) = dsaiQuiz, !filter.isEmpty else { return }
        store.setWrongOnly(false)
        store.setUnansweredOnly(false)
        store.setBookmarkedOnly(false)
        store.setFilter(QuizFilter(deck: filter))
        app.dsaiPath = [.quiz]
        app.selectedTab = .dsai
    }

    func openExamQuestion(bank: ExamBank, key: String) {
        let state = bank.code == ExamBank.pmle.code ? pmle : aif
        if case .ready(let store) = state {
            store.open(key: key)
        }
        app.examsPath = [bank.code == ExamBank.pmle.code ? .pmle : .aif]
        app.selectedTab = .exams
    }

    func openExamSections(bank: ExamBank, sections: [Int]) {
        let state = bank.code == ExamBank.pmle.code ? pmle : aif
        if case .ready(let store) = state {
            store.setWrongOnly(false)
            store.setUnansweredOnly(false)
            store.setBookmarkedOnly(false)
            store.setFilter(QuizFilter(sections: sections.sorted()))
        }
        app.examsPath = [bank.code == ExamBank.pmle.code ? .pmle : .aif]
        app.selectedTab = .exams
    }

    func openDSAIQuestion(key: String) {
        if case .ready(let store) = dsaiQuiz {
            store.open(key: key)
        }
        app.dsaiPath = [.quiz]
        app.selectedTab = .dsai
    }

    // MARK: - Backup & Restore

    /// A mode still loading, or whose content failed to load, exports what it last saved. A mode whose save
    /// was unreadable (and is still set aside) throws, as its current progress is an empty stand-in, unless
    /// you've agreed to leave such modes out, so a restore of this backup leaves them alone.
    func makeBackup(omittingUnreadable: Bool = false) throws -> BackupBundle {
        var unreadable: [String] = []
        func section<S, T: Codable & Sendable>(_ mode: String, _ state: Loaded<S>, _ file: SaveFile<T>,
                                               _ snapshot: (S) -> T) throws -> T? {
            if file.hasUnreadableCopy {
                unreadable.append(mode)
                return nil
            }
            if case .ready(let store) = state { return snapshot(store) }
            return try file.read()
        }
        let ready = Loaded<Void>.ready(())
        let bundle = BackupBundle(
            exportedAt: .now,
            app: try section("App settings", ready, app.file) { [app] in app.settings },
            pmle: try section("PMLE", pmle, SaveFile(name: ExamBank.pmle.saveName)) { $0.snapshot() },
            aif: try section("AWS AIF-C01", aif, SaveFile(name: ExamBank.aif.saveName)) { $0.snapshot() },
            dsaiQuiz: try section("DSAI quiz", dsaiQuiz, SaveFile(name: Self.dsaiQuizSave)) { $0.snapshot() },
            flashcards: try section("Flashcards", flashcards, SaveFile(name: Self.flashcardsSave)) { $0.snapshot() },
            mockHistory: try section("Mock exam history", ready, mockHistory.file) { [mockHistory] in mockHistory.history })
        // Every mode left out is named, so agreeing to it covers all of them.
        if !unreadable.isEmpty && !omittingUnreadable { throw BackupError.unreadableSave(unreadable) }
        return bundle
    }

    /// Writes every included file beside its live one, journals the swap, then renames each over its live
    /// file. A failure puts the old files back and throws with nothing changed; the app being killed midway
    /// is undone at the next launch by `RestoreJournal.recover`. Then every loaded mode reloads: from the
    /// backup where it has one, else from itself, since restored bookmarks and activity change its runs and
    /// make a pending flashcard Undo stale. A mode still loading reads the restored file when it opens.
    func restoreBackup(_ b: BackupBundle) throws {
        var swaps: [(staged: URL, live: URL, hadFile: Bool)] = []
        var replaced: [() -> Void] = []
        func stage<T>(_ value: T?, _ file: SaveFile<T>) throws {
            guard let value else { return }
            swaps.append((try file.stage(value), file.url, false))
            replaced.append(file.discardUnreadableCopies) // restored progress replaces what was lost
        }
        func discardStaged() { for s in swaps { try? FileManager.default.removeItem(at: s.staged) } }
        let journalFile = SaveFile<RestoreJournal>(name: "restore-journal",
                                                   directory: app.file.url.deletingLastPathComponent())
        // An earlier restore not yet undone still needs the `.previous.json` files a new one would replace.
        guard !FileManager.default.fileExists(atPath: journalFile.url.path) else {
            restoreInterrupted = true
            throw BackupError.restoreInterrupted
        }
        do {
            try stage(b.app, app.file)
            try stage(b.pmle, SaveFile(name: ExamBank.pmle.saveName))
            try stage(b.aif, SaveFile(name: ExamBank.aif.saveName))
            try stage(b.dsaiQuiz, SaveFile(name: Self.dsaiQuizSave))
            try stage(b.flashcards, SaveFile(name: Self.flashcardsSave))
            try stage(b.mockHistory, mockHistory.file)
            for i in swaps.indices { swaps[i].hadFile = try SaveSwap.keepPrevious(swaps[i].live) }
            var journal = RestoreJournal()
            for s in swaps { journal.files[s.live.lastPathComponent] = s.hadFile }
            try journalFile.save(journal)
        } catch {
            discardStaged() // no live file has changed yet
            throw error
        }
        var swapped = 0
        do {
            for s in swaps {
                try SaveSwap.move(s.staged, to: s.live)
                swapped += 1
            }
            try FileManager.default.removeItem(at: journalFile.url)
        } catch {
            discardStaged()
            do {
                for s in swaps.prefix(swapped).reversed() { try SaveSwap.rollback(s.live, hadFile: s.hadFile) }
                // A surviving journal would roll back subsequent study on the next launch.
                try FileManager.default.removeItem(at: journalFile.url)
            } catch {
                restoreInterrupted = true // the kept journal is retried from the recovery screen
                throw BackupError.restoreInterrupted
            }
            throw error
        }
        replaced.forEach { $0() }

        if let s = b.app { app.replaceSettings(s) }
        if case .ready(let store) = pmle { store.restore(b.pmle ?? store.snapshot()) }
        if case .ready(let store) = aif { store.restore(b.aif ?? store.snapshot()) }
        if case .ready(let store) = dsaiQuiz { store.restore(b.dsaiQuiz ?? store.snapshot()) }
        if case .ready(let store) = flashcards { store.restore(b.flashcards ?? store.snapshot()) }
        if let s = b.mockHistory { mockHistory.replaceHistory(s) }
        rescheduleReminders()
    }

    // MARK: - Helpers

    private func examStore(_ file: Result<[ExamQuestion], ContentError>, _ bank: ExamBank) -> Loaded<QuizStore<ExamQuestion>> {
        Self.loaded(file) { [app] all in
            let questions = all.filter(\.isUsable)
            let validDomainIds = Set(bank.domains.map(\.id))
            return QuizStore(items: questions, save: SaveFile(name: bank.saveName),
                             cut: { Sections.cut(questions, sections: $0.sections) },
                             prune: { QuizFilter(sections: $0.sections.filter(validDomainIds.contains), deck: $0.deck) },
                             isBookmarked: { app.isBookmarked(bank.bookmarkKind, key: $0) },
                             needsReview: \.needsReview,
                             onStudyAction: { app.recordStudyAction() })
        }
    }

    private static let dsaiQuizSave = "dsai-quiz"
    private static let flashcardsSave = "flashcards"

    private static func loaded<T, U>(_ file: Result<T, ContentError>, _ make: (T) -> U) -> Loaded<U> {
        switch file {
        case .success(let value): .ready(make(value))
        case .failure(.missing(let name)): .failed("\(name): not found in the app")
        case .failure(.malformed(let name, let detail)): .failed("\(name): \(detail)")
        }
    }

    @concurrent nonisolated private static func decode<T: Decodable & Sendable>(_ type: T.Type, _ file: String) async
        -> Result<T, ContentError> {
        Result { () throws(ContentError) in try ContentLoader.load(type, file: file) }
    }
}
