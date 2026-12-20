import Foundation
import Observation

enum Loaded<T> {
    case loading
    case ready(T)
    case failed(String)
}

enum ExamRoute: Hashable { case pmle, aif }

enum DSAIRoute: Hashable { case flashcards, quiz, notes, note(String) }

/// Loads the bundled data and owns one store per mode. A file that fails to load fails only its own mode.
@MainActor @Observable final class Library {
    private(set) var pmle: Loaded<QuizStore<ExamQuestion>> = .loading
    private(set) var aif: Loaded<QuizStore<ExamQuestion>> = .loading
    private(set) var dsaiQuiz: Loaded<QuizStore<Mcq>> = .loading
    private(set) var flashcards: Loaded<FlashcardStore> = .loading
    private(set) var notes: Loaded<[Note]> = .loading

    private let app: AppStore
    private var started = false

    init(app: AppStore) {
        self.app = app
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
            return QuizStore(items: mcqs, save: SaveFile(name: "dsai-quiz"),
                             cut: { Set(Deck.filter(mcqs, $0.deck).map(\.id)) },
                             prune: { QuizFilter(sections: $0.sections, deck: Deck.prune($0.deck, for: mcqs)) },
                             onStudyAction: { app.recordStudyAction() })
        }
        flashcards = Self.loaded(await cardFile) { [app] cards in
            FlashcardStore(cards: cards, save: SaveFile(name: "flashcards"), onStudyAction: { app.recordStudyAction() })
        }
    }

    func loadNotes() async {
        notes = Self.loaded(await Self.decode([Note].self, "notes.json")) { $0 }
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

    private func examStore(_ file: Result<[ExamQuestion], ContentError>, _ bank: ExamBank) -> Loaded<QuizStore<ExamQuestion>> {
        Self.loaded(file) { [app] all in
            let questions = all.filter(\.isUsable)
            return QuizStore(items: questions, save: SaveFile(name: bank.saveName),
                             cut: { Sections.cut(questions, sections: $0.sections) },
                             onStudyAction: { app.recordStudyAction() })
        }
    }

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
