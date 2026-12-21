import Foundation
import Testing
@testable import StudyConsole

struct MockExamTests {
    @Test func samplesProportionallyToOfficialWeights() {
        var pool: [ExamQuestion] = []
        var nextId = 1
        for d in ExamBank.aif.domains {
            for _ in 0..<30 {
                pool.append(Fixtures.examQuestion(nextId, domain: d.id))
                nextId += 1
            }
        }
        var rng = SystemRandomNumberGenerator()
        let sampled = MockExamEngine.sample(questions: pool, bank: .aif, count: 50, using: &rng)
        #expect(sampled.count == 50)
        #expect(Set(sampled.map(\.id)).count == 50)

        // AIF weights are [20, 24, 28, 14, 14] -> for 50 questions, exact allocations are [10, 12, 14, 7, 7].
        let counts = ExamBank.aif.domains.map { d in sampled.filter { $0.domain == d.id }.count }
        #expect(counts == [10, 12, 14, 7, 7])
    }

    @Test func excludesNeedsReviewWhenRequested() {
        let pool = [Fixtures.examQuestion(1, domain: 1, needsReview: true), Fixtures.examQuestion(2, domain: 1), Fixtures.examQuestion(3, domain: 2)]
        var rng = SystemRandomNumberGenerator()
        let sampled = MockExamEngine.sample(questions: pool, bank: .pmle, count: 2, excludeNeedsReview: true, using: &rng)
        #expect(Set(sampled.map(\.id)) == [2, 3])
        // When every question is excluded, nothing is sampled rather than the excluded ones.
        let flagged = [Fixtures.examQuestion(1, domain: 1, needsReview: true)]
        #expect(MockExamEngine.sample(questions: flagged, bank: .pmle, count: 2, excludeNeedsReview: true, using: &rng).isEmpty)
    }

    @Test func gradesPerDomainAndPassMark() {
        let qs = [Fixtures.examQuestion(1, domain: 1), Fixtures.examQuestion(2, domain: 1), Fixtures.examQuestion(3, domain: 2), Fixtures.examQuestion(4, domain: 2)]
        let attempt = MockExamEngine.grade(questions: qs, bank: .aif,
                                           answers: ["1": ["A"], "2": ["A"], "3": ["A"], "4": ["B"]],
                                           durationSeconds: 300, timeLimitSeconds: 1800)
        #expect(attempt.right == 3)
        #expect(attempt.total == 4)
        #expect(attempt.percent == 75)
        #expect(attempt.passed)
        #expect(attempt.missedKeys == ["4"])
        #expect(attempt.domainScores.first(where: { $0.domainId == 1 })?.percent == 100)
        #expect(attempt.domainScores.first(where: { $0.domainId == 2 })?.percent == 50)
    }

    @MainActor @Test func sessionTracksPicksFlagsAndPersistsHistory() {
        let qs = [Fixtures.examQuestion(1, domain: 1), Fixtures.examQuestion(2, domain: 2)]
        let start = ContinuousClock.now
        var clock = start
        let session = MockSession(bank: .pmle, questions: qs, timeLimitSeconds: 60, now: { clock })
        session.select("A")
        session.toggleFlag()
        #expect(session.answeredCount == 1)
        #expect(session.flagged == ["1"])

        session.go(to: 1)
        session.select("B")
        clock = start + .seconds(1)
        session.tick()
        #expect(session.remainingSeconds == 59)
        // Time away (the app suspended) counts in full on the next tick; time paused doesn't.
        session.isPaused = true
        clock = start + .seconds(30)
        session.isPaused = false
        clock = start + .seconds(40)
        session.tick()
        #expect(session.remainingSeconds == 49)
        clock = start + .seconds(120)
        session.select("A")
        #expect(session.answers["2"] == ["B"], "no answers after the deadline")

        let attempt = session.submit()
        #expect(session.isSubmitted)
        #expect(attempt.right == 1)

        let save: SaveFile<MockHistory> = Fixtures.tempSave("mock-history")
        let history = MockHistoryStore(save: save)
        history.record(attempt)
        #expect(MockHistoryStore(save: save).attempts(for: .pmle).count == 1)
    }

    @MainActor @Test func pausingAtExpiryAndSubmittingAgainRecordsOnlyOnce() {
        var clock = ContinuousClock.now
        var attempts: [MockAttempt] = []
        let session = MockSession(bank: .pmle, questions: [Fixtures.examQuestion(1, domain: 1)], timeLimitSeconds: 1,
                                  now: { clock }, onSubmit: { attempts.append($0) })
        clock += .milliseconds(700)
        session.isPaused = true
        #expect(session.remainingSeconds == 1)
        clock += .seconds(10)
        session.isPaused = false
        clock += .milliseconds(300)
        session.isPaused = true
        #expect(session.isSubmitted)
        #expect(!session.isPaused)
        #expect(session.remainingSeconds == 0)
        session.tick()
        let result = session.submit()
        #expect(attempts == [result])
        #expect(result.durationSeconds == 1)
    }

    @MainActor @Test func pausedSessionIgnoresAnswers() {
        let session = MockSession(bank: .pmle, questions: [Fixtures.examQuestion(1, domain: 1)], timeLimitSeconds: 60)
        session.isPaused = true
        session.select("A")
        #expect(session.answers.isEmpty)
        session.isPaused = false
        session.select("A")
        #expect(session.answers["1"] == ["A"])
    }
}
