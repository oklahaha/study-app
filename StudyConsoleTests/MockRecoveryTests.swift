import Foundation
import Testing
import UserNotifications
@testable import StudyConsole

@MainActor
struct MockRecoveryTests {
    let file: SaveFile<MockHistory> = Fixtures.tempSave("mocks")
    let start = Fixtures.now

    func item(_ id: Int, stem: String = "Question", answers: [String] = ["A"]) -> ExamQuestion {
        ExamQuestion(id: id, question: stem, options: ["A", "B", "C"].map { ExamOption(label: $0, text: $0) },
                     answers: answers, domain: 1, explanation: "Explanation", reference: nil,
                     needsReview: false, flags: [], source: nil, reviewNote: nil)
    }

    @Test func pausedMockSurvivesRelaunchBackupAndBankReordering() throws {
        let items = [item(42), item(7, answers: ["B", "C"])]
        let draft = MockDraft.start(bank: .aif, questions: items, timeLimitSeconds: 60, at: start)
        var now = ContinuousClock.now
        let history = MockHistoryStore(save: file)
        let active = try #require(history.open(draft, bank: .aif, questions: items, now: { now },
                                               wallNow: { start }, onComplete: { _ in }))
        active.select("A")
        active.go(to: 1)
        active.select("C")
        active.toggleFlag()
        now += .milliseconds(2750)
        active.isPaused = true
        let reopened = MockHistoryStore(save: file)
        let checkpoint = try #require(reopened.draft(forCode: "AWS"))
        #expect(checkpoint.isPaused)
        #expect(checkpoint.statusLabel(at: start.addingTimeInterval(90)) == "Paused")
        #expect(checkpoint.remaining == 57.25)
        let backup = try BackupCodec.encode(BackupBundle(exportedAt: start, mockHistory: reopened.history))
        #expect(try BackupCodec.decode(backup).mockHistory == reopened.history)

        let nextDay = start.addingTimeInterval(86_400)
        let resumed = try #require(reopened.open(checkpoint, bank: .aif, questions: [item(88), items[1], items[0]],
                                                 now: { now }, wallNow: { nextDay }, onComplete: { _ in }))
        #expect(resumed.questions.map(\.key) == ["42", "7"])
        #expect(resumed.current?.key == "7")
        #expect(resumed.optSeed == active.optSeed)
        #expect(resumed.flagged == ["7"])
        #expect(resumed.isPaused)
        #expect(resumed.remainingSeconds == 58)
        #expect(resumed.answers == ["42": ["A"], "7": ["C"]])
        resumed.isPaused = false
        resumed.select("B")
        now += .milliseconds(250)
        resumed.tick()
        #expect(resumed.remainingSeconds == 57)
        #expect(resumed.submit().right == 2)
        let final = MockHistoryStore(save: file)
        #expect(final.draft(forCode: "AWS") == nil)
        #expect(final.attempts(for: .aif).map(\.id) == [draft.id])
    }

    @Test func runningMockCountsTimeAwayAndExpiresExactlyOnce() throws {
        let items = [item(1), item(2)]
        var wall = start
        let clock = ContinuousClock.now
        var completions = 0
        let draft = MockDraft.start(bank: .pmle, questions: items, timeLimitSeconds: 60, at: wall)
        #expect(draft.statusLabel(at: start.addingTimeInterval(59.99)) == "Running")
        #expect(draft.statusLabel(at: start.addingTimeInterval(60)) == "Time’s up")
        let history = MockHistoryStore(save: file)
        let active = try #require(history.open(draft, bank: .pmle, questions: items, now: { clock },
                                               wallNow: { wall }, onComplete: { _ in completions += 1 }))
        active.select("A")
        wall = start.addingTimeInterval(20)
        let again = MockHistoryStore(save: file)
        let snapshot = try #require(again.draft(forCode: "PMLE"))
        let resumed = try #require(again.open(snapshot, bank: .pmle, questions: items, now: { clock },
                                              wallNow: { wall }, onComplete: { _ in completions += 1 }))
        #expect(resumed.remainingSeconds == 40)
        wall = start.addingTimeInterval(75)
        let expired = MockHistoryStore(save: file)
        let finalDraft = try #require(expired.draft(forCode: "PMLE"))
        let session = try #require(expired.open(finalDraft, bank: .pmle, questions: items, now: { clock },
                                                wallNow: { wall }, onComplete: { _ in completions += 1 }))
        #expect(session.isSubmitted)
        #expect(session.result?.right == 1)
        #expect(session.result?.durationSeconds == 60)
        session.tick()
        session.submit()
        #expect(completions == 1)
        let saved = MockHistoryStore(save: file)
        #expect(saved.open(finalDraft, bank: .pmle, questions: items, onComplete: { _ in }) == nil)
        #expect(saved.history.attempts.count == 1)
        #expect(saved.draft(forCode: "PMLE") == nil)
    }

    @Test func mockAlertsRespectPermissionAndTheOriginalDeadline() throws {
        let draft = MockDraft.start(bank: .aif, questions: [item(1)], timeLimitSeconds: 60, at: start)
        let plan = try #require(MockTimerPlan(draft, at: start.addingTimeInterval(12)))
        #expect(plan.deadline == start.addingTimeInterval(60))
        #expect(plan.notification(authorization: .notDetermined, at: start) == nil)
        #expect(plan.notification(authorization: .denied, at: start) == nil)
        #expect(plan.notification(authorization: .authorized, at: plan.deadline) == nil)
        #expect(MockTimerPlan(draft, at: plan.deadline) == nil)
        let request = try #require(plan.notification(authorization: .authorized, at: start.addingTimeInterval(20)))
        #expect(request.content.userInfo["mockID"] as? String == draft.id.uuidString)
        #expect(request.identifier != MockTimerPlan.identifier(for: ExamBank.pmle.code))
        #expect(!request.identifier.hasPrefix("reminder-"))
        let trigger = try #require(request.trigger as? UNTimeIntervalNotificationTrigger)
        #expect(trigger.timeInterval == 40)
        #expect(!trigger.repeats)
    }

    @Test func timersFollowPauseResumeSubmitRestoreAndDiscardAcrossBanks() throws {
        var wall = start
        var instant = ContinuousClock.now
        var updates: [[String: MockTimerPlan]] = []
        let store = MockHistoryStore(save: file) { drafts in
            updates.append(drafts.compactMapValues { MockTimerPlan($0, at: wall) })
        }
        let questions = [item(2)]
        let first = MockDraft.start(bank: .pmle, questions: questions, timeLimitSeconds: 60, at: wall)
        let second = MockDraft.start(bank: .aif, questions: questions, timeLimitSeconds: 90, at: wall)
        let session = try #require(store.open(first, bank: .pmle, questions: questions, now: { instant },
                                              wallNow: { wall }, onComplete: { _ in }))
        session.select("A")
        session.toggleFlag()
        #expect(updates.count == 1, "answer checkpoints don't reschedule the clock")
        instant += .seconds(10)
        wall += 10
        session.isPaused = true
        #expect(updates.last?.isEmpty == true)
        wall += 20
        instant += .seconds(20)
        session.isPaused = false
        #expect(updates.last?["PMLE"]?.deadline == start.addingTimeInterval(80))
        session.submit()
        #expect(updates.last?.isEmpty == true)
        store.replaceHistory(MockHistory(drafts: ["PMLE": first, "AWS": second]))
        #expect(updates.last?.count == 2)
        store.discard(first)
        #expect(updates.last?.count == 1)
        #expect(updates.last?["AWS"]?.deadline == start.addingTimeInterval(90))
        wall += 60
        store.refreshTimers()
        #expect(updates.last?.isEmpty == true)
    }

    @Test func bookmarkAllMissedPreservesExistingIDsAndFeedsOnlyTheMatchingPracticeBank() throws {
        let save: SaveFile<AppSave> = Fixtures.tempSave("bookmarks")
        let app = AppStore(save: save)
        app.toggleBookmark(.aif, key: "missing")
        app.toggleBookmark(.aif, key: "7")
        app.toggleBookmark(.pmle, key: "4")
        let questions = [item(4), item(7), item(9)]
        let bank = ExamBank.aif
        let attempt = MockExamEngine.grade(questions: questions, bank: bank, answers: ["4": ["A"], "7": ["B"]],
                                           durationSeconds: 30, timeLimitSeconds: 90)
        app.addBookmarks(bank.bookmarkKind, keys: attempt.missedKeys)
        app.addBookmarks(bank.bookmarkKind, keys: attempt.missedKeys)
        let reopened = AppStore(save: save)
        #expect(reopened.settings.bookmarks.aif == ["missing", "7", "9"])
        #expect(reopened.settings.bookmarks.pmle == ["4"])
        let quiz = QuizStore(items: questions, save: Fixtures.tempSave("practice"), cut: { _ in nil },
                             isBookmarked: { reopened.isBookmarked(bank.bookmarkKind, key: $0) })
        quiz.setBookmarkedOnly(true)
        #expect(Set(quiz.run) == ["7", "9"])
        #expect(quiz.bankTally.answered == 0)
    }

    @Test func changedContentNeverDropsOrRegradesADraftAndBanksAreIndependent() throws {
        let qs = [item(9), item(3)]
        let h = MockHistoryStore(save: file)
        let d = MockDraft.start(bank: .pmle, questions: qs, timeLimitSeconds: 60)
        let live = try #require(h.open(d, bank: .pmle, questions: qs, onComplete: { _ in }))
        live.select("A")
        let saved = try #require(h.draft(forCode: "PMLE"))
        #expect(saved.resolve(in: [item(9)]) == nil)
        #expect(saved.resolve(in: [item(9, stem: "Different"), item(3)]) == nil)
        #expect(saved.resolve(in: [item(9, answers: ["C"]), item(3)]) == nil)
        #expect(h.open(saved, bank: .pmle, questions: [item(9)], onComplete: { _ in }) == nil)
        #expect(h.open(saved, bank: .aif, questions: qs, onComplete: { _ in }) == nil)
        let other = MockDraft.start(bank: .aif, questions: qs, timeLimitSeconds: 60)
        #expect(h.open(other, bank: .aif, questions: qs, onComplete: { _ in }) != nil)
        #expect(h.draft(forCode: "PMLE") == saved)
        h.discard(saved)
        live.select("B")
        live.submit()
        let loaded = MockHistoryStore(save: file)
        #expect(loaded.draft(forCode: "AWS")?.id == other.id)
        #expect(loaded.draft(forCode: "PMLE") == nil)
        #expect(loaded.history.attempts.isEmpty)
    }

    @Test func retryAfterAWriteFailureSavesTheLatestPicks() throws {
        let folder = file.url.deletingLastPathComponent()
        try Data().write(to: folder)
        let history = MockHistoryStore(save: file)
        let items = [item(7)]
        let draft = MockDraft.start(bank: .aif, questions: items, timeLimitSeconds: 60)
        let session = try #require(history.open(draft, bank: .aif, questions: items, onComplete: { _ in }))
        session.select("B")
        #expect(history.saveFailed)
        try FileManager.default.removeItem(at: folder)
        history.persist()
        #expect(!history.saveFailed)
        #expect(try file.read()?.drafts?["AWS"]?.answers == ["7": ["B"]])
    }

    @Test func oldBackupsStillWorkAndInvalidDraftIsRejected() throws {
        let legacy = Data(#"{"version":1,"exportedAt":"2026-01-15T10:00:00Z","mockHistory":{"version":1,"attempts":[]}}"#.utf8)
        #expect(try BackupCodec.decode(legacy).mockHistory == MockHistory())
        let bad = MockDraft.start(bank: .pmle, questions: [item(1), item(1)], timeLimitSeconds: 60)
        let data = try BackupCodec.encode(BackupBundle(mockHistory: MockHistory(drafts: ["PMLE": bad])))
        #expect(throws: BackupError.self) { try BackupCodec.decode(data) }
    }

    @Test func retryIsUntimedIndependentAndSkipsMissingQuestions() throws {
        let qs = [item(4), item(7), item(9)]
        let attempt = MockExamEngine.grade(questions: qs, bank: .aif, answers: ["4": ["A"], "7": ["B"]],
                                           durationSeconds: 30, timeLimitSeconds: 90)
        let history = MockHistoryStore(save: file)
        history.record(attempt)
        var actions = 0
        let practice = QuizStore(items: qs, save: Fixtures.tempSave("practice"), cut: { _ in nil })
        let original = practice.snapshot()
        let retry = MissedQuestions(attempt: attempt, bank: .aif, questions: [item(4), item(7), item(10)]) { actions += 1 }
        #expect(retry.unavailable == 1)
        #expect(retry.store.run == ["7"])
        #expect(!retry.store.isRevealed)
        retry.store.select("A")
        retry.store.check()
        #expect(actions == 1)
        #expect(retry.store.runTally.right == 1)
        #expect(practice.snapshot() == original)
        #expect(MockHistoryStore(save: file).history.attempts == [attempt])
        let missing = MissedQuestions(attempt: attempt, bank: .aif, questions: [item(4)]) {}
        #expect(missing.store.run.isEmpty)
        #expect(missing.unavailable == 2)
    }
}
