import SwiftUI

/// The Exams tab: Practice and Timed Mock Exam for both certification banks, plus recent mock history.
struct ExamsView: View {
    @Environment(Library.self) private var library
    @State private var showSearch = false

    var body: some View {
        List {
            bankSection(.pmle, library.pmle, practice: .pmle, mock: .mockPMLE)
            bankSection(.aif, library.aif, practice: .aif, mock: .mockAIF)
        }
        .navigationTitle("Exams")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Search", systemImage: "magnifyingglass") { showSearch = true }
            }
        }
        .sheet(isPresented: $showSearch) { SearchView() }
    }

    private func bankSection(_ bank: ExamBank, _ state: Loaded<QuizStore<ExamQuestion>>,
                             practice: ExamRoute, mock: ExamRoute) -> some View {
        let recentMocks = library.mockHistory.attempts(for: bank)
        return Section {
            NavigationLink(value: practice) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(bank.title).font(.headline)
                    Text(bank.subtitle).font(.subheadline).foregroundStyle(.secondary)
                    switch state {
                    case .loading:
                        ProgressView()
                    case .failed(let message):
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    case .ready(let store):
                        Text(store.summary).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        if !store.items.isEmpty {
                            ProgressView(value: Double(store.bankTally.answered), total: Double(store.items.count))
                                .tint(Color(.accent))
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            NavigationLink(value: mock) {
                LabeledContent {
                    if let draft = library.mockHistory.draft(forCode: bank.code) {
                        MockDraftStatus(draft: draft)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color(.accent))
                    } else if let latest = recentMocks.first {
                        Text("\(latest.percent)%")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background((latest.passed ? Color.green : Color.red).opacity(0.2), in: .capsule)
                    } else {
                        Text("Not taken yet")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } label: {
                    Label("Timed Mock Exam", systemImage: "timer")
                }
            }
        } header: {
            Text(bank.code)
        }
    }
}

/// Refresh just the status when a saved mock reaches its deadline.
struct MockDraftStatus: View {
    let draft: MockDraft

    var body: some View {
        let now = Date.now
        let seconds = ceil(draft.secondsLeft(at: now))
        let dates = draft.isPaused || seconds == 0 ? [now] : [now, now.addingTimeInterval(seconds)]
        TimelineView(.explicit(dates)) { context in
            Text(draft.statusLabel(at: context.date))
        }
    }
}

/// An exam bank's quiz, once its file has loaded.
struct ExamQuizScreen: View {
    let route: ExamRoute
    @Environment(Library.self) private var library

    var body: some View {
        switch route {
        case .pmle:
            examQuiz(bank: .pmle, state: library.pmle)
        case .aif:
            examQuiz(bank: .aif, state: library.aif)
        case .mockPMLE:
            MockExamScreen(bank: .pmle)
        case .mockAIF:
            MockExamScreen(bank: .aif)
        }
    }

    private func examQuiz(bank: ExamBank, state: Loaded<QuizStore<ExamQuestion>>) -> some View {
        LoadedView(state) { store in
            QuizView(store: store, title: bank.code, bookmarkKind: bank.bookmarkKind,
                     supportsNeedsReviewFilter: true, supportsExamIDJump: true,
                     filterDescription: sectionDescription(store.filter.sections, bank: bank)) {
                SectionsView(store: store, bank: bank)
            } card: { question in
                ExamCardView(question: question, store: store, bank: bank)
            }
        }
    }

    private func sectionDescription(_ sections: [Int], bank: ExamBank) -> String? {
        guard !sections.isEmpty else { return nil }
        if sections.count == 1, let id = sections.first, let domain = bank.domains.first(where: { $0.id == id }) {
            return "§\(domain.id) \(domain.name)"
        }
        return "\(sections.count) sections"
    }
}
