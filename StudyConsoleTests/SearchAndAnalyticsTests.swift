import Foundation
import Testing
@testable import StudyConsole

struct SearchAndAnalyticsTests {
    let cal = Fixtures.calendar
    let now = Fixtures.now

    @Test func searchFindsAcrossSourcesAndBoostsExactExamID() {
        let note = Note(slug: "COM6001-w1", course: "COM6001", courseTitle: "Big Data", unitLabel: "Week 1",
                        title: "Intro to Spark", meta: "", headings: [], html: "<p>Uses <b>MapReduce</b> pipelines.</p>")
        let card = Card(id: "c1", front: "What is Mahalanobis distance?", back: "Covariance-weighted distance",
                        course: "COM6004", unit: "Chapter_2", topic: "", tag: "", deck: "COM6004_Chapter_2")
        let mcq = Mcq(id: "m1", question: "Which uses MapReduce?", options: [McqOption(label: "A", text: "Hadoop", explanation: "")],
                      answers: ["A"], hint: "", course: "COM6001", unit: "Lecture_1", deck: "COM6001_Lecture_1")
        let exam = ExamQuestion(id: 237, question: "Configure Vertex AI endpoints", options: [], answers: ["A"],
                                domain: 4, explanation: "Vertex scales", reference: nil, needsReview: false,
                                flags: [], source: nil, reviewNote: nil)

        let index = SearchEngine(notes: [note], cards: [card], mcqs: [mcq], pmle: [exam], aif: [])
        let idHits = index.search(query: "#237", scope: .all)
        #expect(idHits.first?.kind == .pmle(key: "237"))
        #expect(idHits.first?.score == 100)

        let textHits = index.search(query: "mapreduce", scope: .all)
        #expect(Set(textHits.map(\.kind)) == [.note(slug: "COM6001-w1"), .dsaiQuiz(id: "m1")])

        let scoped = index.search(query: "mahalanobis", scope: .notes)
        #expect(scoped.isEmpty)
        #expect(index.search(query: "mApReDuce", scope: .all) == textHits)
        #expect(index.search(query: "Vertex scales", scope: .pmle).first?.snippet == "Vertex scales")
        #expect(index.search(query: "mahalanobis covariance", scope: .flashcards).first?.score == 55)
        #expect(index.search(query: "mapreduce", scope: .all, limit: 1) == Array(textHits.prefix(1)))
        #expect(index.search(query: "mapreduce", scope: .all, limit: 0).isEmpty)
    }

    @Test func indexedSearchKeepsUnicodeHeadingsMarkupAndIdenticalExamIDsSeparate() async {
        let note = Note(slug: "n", course: "X", courseTitle: "Stats", unitLabel: "Week 2", title: "資料",
                        meta: "", headings: [NoteHeading(id: "h", text: "分佈")], html: "<p>樣本 &amp; variance</p>")
        let exam = Fixtures.examQuestion(31, domain: 1)
        let index = await SearchEngine.build(notes: [note], cards: [], mcqs: [], pmle: [exam], aif: [exam])
        let exact = await index.searchAsync(query: "#31", scope: .all)
        #expect(Set(exact.map(\.kind)) == [.aif(key: "31"), .pmle(key: "31")])
        #expect(index.search(query: "分佈 stats", scope: .notes).first?.score == 75)
        #expect(index.search(query: "樣本", scope: .notes).first?.snippet == "樣本 & variance")
        #expect(index.search(query: "31", scope: .aif).first?.kind == .aif(key: "31"))
    }

    @Test func coverageDistinguishesPerfectPartialAccuracyFromCompleteCoverage() {
        let qs = [Fixtures.examQuestion(1, domain: 1), Fixtures.examQuestion(2, domain: 3)]
        let r = StudyAnalytics.examReadiness(bank: .pmle, questions: qs) { $0 == "1" ? .right : .unanswered }
        #expect(r.attemptedSections == 1)
        #expect(r.weightedPercent == 100)
        #expect(r.unattemptedDomainIds == [3], "missing sections cannot be offered for practice")
        #expect(r.weakDomainIds.isEmpty)
    }

    @Test func examReadinessWeightsSmallSamplesWithoutRecommendingADrill() {
        let qs = [
            ExamQuestion(id: 1, question: "Q1", options: [], answers: ["A"], domain: 3, explanation: "", reference: nil, needsReview: false, flags: [], source: nil, reviewNote: nil), // weight 28
            ExamQuestion(id: 2, question: "Q2", options: [], answers: ["A"], domain: 4, explanation: "", reference: nil, needsReview: false, flags: [], source: nil, reviewNote: nil), // weight 14
            ExamQuestion(id: 3, question: "Q3", options: [], answers: ["A"], domain: 4, explanation: "", reference: nil, needsReview: false, flags: [], source: nil, reviewNote: nil),
        ]
        // Domain 3 (weight 28): 0/1 = 0%; Domain 4 (weight 14): 2/2 = 100%.
        // Raw = 2/3 (67%), Weighted = (0*28 + 1*14) / (28+14) = 33%.
        let outcomes: [String: Outcome] = ["1": .wrong, "2": .right, "3": .right]
        let r = StudyAnalytics.examReadiness(bank: .aif, questions: qs) { outcomes[$0] ?? .unanswered }
        #expect(r.rawPercent == 67)
        #expect(r.weightedPercent == 33)
        #expect(r.weakDomainIds.isEmpty)
    }

    @Test func drillsRequireFiveAnswersPerSectionAndPrioritizeExamWeight() {
        let qs = (1...20).map { Fixtures.examQuestion($0, domain: $0 <= 5 ? 4 : $0 <= 10 ? 3 : 1) }
        let r = StudyAnalytics.examReadiness(bank: .aif, questions: qs) { key in
            switch Int(key)! {
            case 1...4: .wrong
            case 5: .unanswered
            case 6...8, 11...17: .right
            default: .wrong
            }
        }
        #expect(r.weakDomainIds == [3], "four answers and exactly 70% are both excluded")
        #expect(r.weakDomains.first?.answered == 5)
        #expect(r.weakDomains.first?.percent == 60)
        let allWrong = StudyAnalytics.examReadiness(bank: .aif, questions: qs) { _ in .wrong }
        #expect(allWrong.weakDomainIds == [3, 1, 4])
    }

    @Test func srsMaturityForecastAndLeeches() {
        let day0 = cal.startOfDay(for: now)
        let day2 = cal.date(byAdding: .day, value: 2, to: day0)!
        let cards = (1...5).map { Fixtures.card("c\($0)") }
        let states: [String: CardState] = [
            "c2": CardState(phase: .learning, due: now),
            "c3": CardState(phase: .review, interval: 5, lapses: 3, due: day0), // overdue/today + leech
            "c4": CardState(phase: .review, interval: 30, lapses: 2, due: day2), // mature + leech
            "c5": CardState(phase: .review, interval: 10, lapses: 0, due: cal.date(byAdding: .day, value: -1, to: day0)!), // overdue -> day 0
        ]
        let m = StudyAnalytics.srsMaturity(cards: cards, states: states)
        #expect(m == SRSMaturity(fresh: 1, learning: 1, young: 2, mature: 1))

        let forecast = StudyAnalytics.reviewForecast(cards: cards, states: states, days: 4, now: now, calendar: cal)
        #expect(forecast.map(\.dueCount) == [2, 0, 1, 0])

        let leeches = StudyAnalytics.leeches(cards: cards, states: states)
        #expect(leeches.map(\.card.id) == ["c3", "c4"])
    }

    @Test func backupCodecRoundTripsAndRejectsEmpty() throws {
        let bundle = BackupBundle(exportedAt: now, app: AppSave(reminderOn: true, appearance: "dark"),
                                  pmle: QuizSave(order: ["1", "2"], answers: ["1": ["A"]]))
        let data = try BackupCodec.encode(bundle)
        let decoded = try BackupCodec.decode(data)
        #expect(decoded.app?.reminderOn == true)
        #expect(decoded.pmle?.answers["1"] == ["A"])

        let emptyData = try BackupCodec.encode(BackupBundle(exportedAt: now))
        #expect(throws: BackupError.emptyBackup) {
            try BackupCodec.decode(emptyData)
        }
    }

    @Test func backupCodecRejectsHollowNewerAndOutOfRangeBackups() throws {
        func decode(_ json: String) throws -> BackupBundle { try BackupCodec.decode(Data(json.utf8)) }
        let quiz = String(decoding: try JSONEncoder().encode(QuizSave(order: ["1"])), as: UTF8.self)
        #expect(try decode(#"{"version":1,"exportedAt":"2026-01-15T10:00:00Z","pmle":"# + quiz + "}").pmle?.order == ["1"])
        // A section with its core fields missing would decode as empty progress.
        #expect(throws: BackupError.self) { try decode(#"{"version":1,"exportedAt":"2026-01-15T10:00:00Z","pmle":{}}"#) }
        #expect(throws: BackupError.self) {
            try decode(#"{"version":1,"exportedAt":"2026-01-15T10:00:00Z","pmle":{"order":["1"],"answers":null}}"#)
        }
        // Nested fields count too: empty bookmarks would wipe every mode's bookmarks.
        var app = try JSONSerialization.jsonObject(with: JSONEncoder().encode(AppSave())) as! [String: Any]
        #expect(try decode(#"{"version":1,"exportedAt":"2026-01-15T10:00:00Z","app":"#
            + String(decoding: JSONSerialization.data(withJSONObject: app), as: UTF8.self) + "}").app != nil)
        app["bookmarks"] = [String: Any]()
        #expect(throws: BackupError.self) {
            try decode(#"{"version":1,"exportedAt":"2026-01-15T10:00:00Z","app":"#
                + String(decoding: JSONSerialization.data(withJSONObject: app), as: UTF8.self) + "}")
        }
        #expect(throws: BackupError.self) {
            try decode(#"{"version":2,"exportedAt":"2026-01-15T10:00:00Z","pmle":{"order":["1"],"answers":{}}}"#)
        }
        let attempt = MockAttempt(id: UUID(), bankCode: "PMLE", date: now, total: 1, right: 100_000_000_000_000_000,
                                  durationSeconds: 0, timeLimitSeconds: 60, domainScores: [], missedKeys: [])
        let huge = try BackupCodec.encode(BackupBundle(exportedAt: now, mockHistory: MockHistory(attempts: [attempt])))
        #expect(throws: BackupError.self) { try BackupCodec.decode(huge) }
    }

    @MainActor @Test func failedRestoreChangesNothing() throws {
        let app = AppStore(save: Fixtures.tempSave("restore-app"))
        // A plain file where the mock history's folder should be makes its write fail after the app file staged.
        let blocker = FileManager.default.temporaryDirectory.appending(path: "restore-blocker-\(UUID().uuidString)")
        try Data().write(to: blocker)
        let library = Library(app: app, mockHistory: MockHistoryStore(save: SaveFile(name: "m", directory: blocker)))
        let bundle = BackupBundle(exportedAt: now, app: AppSave(appearance: "dark"), mockHistory: MockHistory())

        #expect(throws: (any Error).self) { try library.restoreBackup(bundle) }
        #expect(app.settings.appearance == nil)
        #expect(app.file.load()?.appearance == nil)
        #expect(!FileManager.default.fileExists(atPath: app.file.url.deletingPathExtension().appendingPathExtension("staged.json").path))
    }

    @MainActor @Test func aRestoreThatCantKeepTheOldFilesChangesNothing() throws {
        let appFile: SaveFile<AppSave> = Fixtures.tempSave("commit-app")
        try appFile.save(AppSave(appearance: "light"))
        let app = AppStore(save: appFile)
        let dir = FileManager.default.temporaryDirectory.appending(path: "commit-\(UUID().uuidString)")
        let mockFile = SaveFile<MockHistory>(name: "m", directory: dir)
        try mockFile.save(MockHistory())
        // A non-empty folder where the old mock history would be kept stops the restore before any swap.
        let blocker = dir.appending(path: "m.previous.json")
        try FileManager.default.createDirectory(at: blocker, withIntermediateDirectories: true)
        try Data().write(to: blocker.appending(path: "x"))
        let library = Library(app: app, mockHistory: MockHistoryStore(save: mockFile))

        let bundle = BackupBundle(exportedAt: now, app: AppSave(appearance: "dark"), mockHistory: MockHistory())
        #expect(throws: (any Error).self) { try library.restoreBackup(bundle) }
        #expect(try appFile.read()?.appearance == "light")
        #expect(app.settings.appearance == "light")
    }

    @Test func readingAnUnreadableSaveThrowsAndLeavesItInPlace() throws {
        let file: SaveFile<QuizSave> = Fixtures.tempSave("unreadable")
        try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file.url)
        #expect(throws: (any Error).self) { try file.read() }
        #expect(FileManager.default.fileExists(atPath: file.url.path))
    }

    @Test func launchRecoveryUndoesARestoreKilledMidway() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "journal-\(UUID().uuidString)")
        let a = SaveFile<MockHistory>(name: "a", directory: dir)
        let b = SaveFile<MockHistory>(name: "b", directory: dir)
        let c = SaveFile<MockHistory>(name: "c", directory: dir)
        let old = MockHistory(version: 1, attempts: [])
        let new = MockHistory(version: 7, attempts: [])
        try a.save(old)
        try b.save(old)
        let journal = SaveFile<RestoreJournal>(name: "restore-journal", directory: dir)
        try journal.save(RestoreJournal(files: ["a.json": try SaveSwap.keepPrevious(a.url),
                                                "b.json": try SaveSwap.keepPrevious(b.url),
                                                "c.json": try SaveSwap.keepPrevious(c.url)]))
        // Killed after a and c went in, before b did.
        try SaveSwap.move(a.stage(new), to: a.url)
        try SaveSwap.move(c.stage(new), to: c.url)
        _ = try b.stage(new)

        // A first recovery cut short after putting a back must leave enough to run again in full.
        try SaveSwap.rollback(a.url, hadFile: true)
        #expect(RestoreJournal.recover(journal))
        #expect(try a.read() == old)
        #expect(try b.read() == old)
        #expect(try c.read() == nil)
        #expect(try journal.read() == nil)
    }

    @Test func anUnreadableJournalReportsFailureAndIsKept() throws {
        let journal: SaveFile<RestoreJournal> = Fixtures.tempSave("restore-journal")
        try FileManager.default.createDirectory(at: journal.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: journal.url)
        #expect(!RestoreJournal.recover(journal))
        #expect(FileManager.default.fileExists(atPath: journal.url.path))
    }

    @MainActor @Test func aRestoreWaitsWhileAnEarlierOneIsUndone() throws {
        let app = AppStore(save: Fixtures.tempSave("pending-app"))
        let journal = SaveFile<RestoreJournal>(name: "restore-journal", directory: app.file.url.deletingLastPathComponent())
        try journal.save(RestoreJournal(files: ["pending-app.json": true]))
        let library = Library(app: app)
        #expect(throws: BackupError.restoreInterrupted) {
            try library.restoreBackup(BackupBundle(exportedAt: now, app: AppSave(appearance: "dark")))
        }
        #expect(app.settings.appearance == nil)
        #expect(library.restoreInterrupted, "the app switches to the recovery screen")
    }

    @MainActor @Test func anUnreadableSaveBlocksExportAcrossRelaunches() throws {
        let file: SaveFile<AppSave> = Fixtures.tempSave("unreadable-app")
        try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file.url)
        _ = AppStore(save: file) // sets the unreadable file aside
        try file.save(AppSave()) // the empty stand-in a mode then saves
        let relaunched = AppStore(save: file)
        let mockFile: SaveFile<MockHistory> = Fixtures.tempSave("unreadable-mock")
        try FileManager.default.createDirectory(at: mockFile.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: mockFile.url)
        let library = Library(app: relaunched, mockHistory: MockHistoryStore(save: mockFile))
        // Every unreadable mode is named, so agreeing to leave them out covers what's left out.
        #expect(throws: BackupError.unreadableSave(["App settings", "Mock exam history"])) { try library.makeBackup() }
        let partial = try library.makeBackup(omittingUnreadable: true)
        #expect(partial.app == nil && partial.mockHistory == nil)

        // Restoring that mode replaces what was lost, which ends the block.
        try library.restoreBackup(BackupBundle(exportedAt: now, app: AppSave(appearance: "dark")))
        #expect(throws: BackupError.unreadableSave(["Mock exam history"])) { try library.makeBackup() }
        #expect(try library.makeBackup(omittingUnreadable: true).app?.appearance == "dark")
    }
}
