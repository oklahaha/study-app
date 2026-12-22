import SwiftUI

/// Entry point for a bank's Timed Mock Exam (setup, active timed exam, score report, and history).
struct MockExamScreen: View {
    let bank: ExamBank
    @Environment(Library.self) private var library

    var body: some View {
        LoadedView(bank.code == ExamBank.pmle.code ? library.pmle : library.aif) { store in
            MockExamFlowView(bank: bank, questions: store.items)
        }
    }
}

private struct MockExamFlowView: View {
    let bank: ExamBank
    let questions: [ExamQuestion]

    @Environment(AppStore.self) private var app
    @Environment(Library.self) private var library
    @State private var preset: MockPreset = .full
    @State private var excludeNeedsReview = true
    @State private var session: MockSession?
    @State private var nothingToSample = false
    @State private var showNavigator = false
    @State private var showSubmitConfirm = false
    @State private var showQuitConfirm = false
    @State private var reviewFilter: ReviewFilter = .missed
    @State private var reviewQuestionIndex: Int?
    @State private var retryAttempt: MockAttempt?
    @State private var confirmDiscard = false
    @State private var attemptToDelete: MockAttempt?

    enum ReviewFilter: String, CaseIterable, Identifiable {
        case missed = "Missed"
        case all = "All"
        case flagged = "Flagged"
        var id: String { rawValue }
    }

    var body: some View {
        Group {
            if let session {
                if let result = session.result {
                    reportView(session: session, result: result)
                } else {
                    activeExamView(session: session)
                }
            } else {
                setupView
            }
        }
        .navigationTitle(session == nil ? "\(bank.code) Mock Exam" : session?.isSubmitted == true ? "Mock Result" : formatClock(session?.remainingSeconds ?? 0))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .sheet(item: $retryAttempt) { attempt in
            MissedQuestionsView(attempt: attempt, bank: bank, questions: questions, app: app)
        }
        .safeAreaInset(edge: .top) {
            if library.mockHistory.saveFailed {
                HStack {
                    Label("Mock changes aren’t saved", systemImage: "exclamationmark.triangle")
                    Spacer()
                    Button("Retry") { library.mockHistory.persist() }
                }
                .font(.subheadline)
                .padding()
                .background(.bar)
            }
        }
    }

    // MARK: - Setup & History

    private var setupView: some View {
        let attempts = library.mockHistory.attempts(for: bank)
        return Form {
            if let draft = library.mockHistory.draft(forCode: bank.code) {
                savedExam(draft)
            } else {
                newExam
            }

            if !attempts.isEmpty {
                Section("Past attempts") {
                    ForEach(attempts) { attempt in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(attempt.right) / \(attempt.total) correct")
                                        .font(.body.monospacedDigit())
                                    Text("\(attempt.date.formatted(date: .abbreviated, time: .shortened)) · \(formatDuration(attempt.durationSeconds))")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(attempt.percent)%")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 3)
                                    .background((attempt.passed ? Color.green : Color.red).opacity(0.2), in: .capsule)
                            }
                            missedActions(attempt)
                        }
                        .padding(.vertical, 3)
                        .swipeActions(allowsFullSwipe: false) {
                            // No destructive role: the row would slide away before the alert is answered.
                            Button("Delete", systemImage: "trash") { attemptToDelete = attempt }
                                .tint(.red)
                        }
                    }
                }
                .alert("Delete this attempt?", isPresented: Binding(get: { attemptToDelete != nil },
                                                                    set: { if !$0 { attemptToDelete = nil } }),
                       presenting: attemptToDelete) { attempt in
                    Button("Delete", role: .destructive) { library.mockHistory.delete(id: attempt.id) }
                    Button("Cancel", role: .cancel) {}
                } message: { attempt in
                    Text("The \(attempt.percent)% result from \(attempt.date.formatted(date: .abbreviated, time: .shortened)) is erased. You can't undo this.")
                }
            }
        }
    }

    @ViewBuilder private var newExam: some View {
        Section {
            Picker("Length", selection: $preset) {
                ForEach(MockPreset.allCases) { p in
                    Text(p.title(for: bank)).tag(p)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Toggle("Hide “Needs review”", isOn: $excludeNeedsReview)
                .tint(Color(.accent))
        } header: {
            Text("New mock exam")
        } footer: {
            Text("Questions follow the \(bank.code) exam section weights. Answers stay hidden until you submit. The passing score is \(passMark)%.")
        }

        Section {
            Button {
                startMock()
            } label: {
                Text("Start Mock Exam")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .alert("No questions to use", isPresented: $nothingToSample) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(excludeNeedsReview
                     ? "Every question in this bank is marked Needs review. Turn off the exclusion to use them anyway."
                     : "This bank has no questions yet.")
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .disabled(questions.isEmpty)
        }
    }

    private func savedExam(_ draft: MockDraft) -> some View {
        let ordered = draft.resolve(in: questions)
        let answered = ordered?.count { draft.answers[$0.key]?.count == $0.answers.count } ?? 0
        return Section {
            if ordered != nil {
                VStack(alignment: .leading, spacing: 10) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let seconds = Int(ceil(draft.secondsLeft(at: context.date)))
                        Label("\(draft.statusLabel(at: context.date)) · \(formatClock(seconds)) left",
                              systemImage: draft.isPaused ? "pause.circle" : "timer")
                            .font(.headline.monospacedDigit())
                    }
                    ProgressView(value: Double(answered), total: Double(draft.keys.count)) {
                        Text("\(answered) of \(draft.keys.count) answered · \(draft.flagged.count) flagged")
                            .font(.subheadline)
                    }
                    Button {
                        openMock(draft)
                    } label: {
                        Label("Resume exam", systemImage: "play.fill")
                            .labelStyle(.titleAndIcon) // a list row's own style tints the icon the button's colour
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.vertical, 6)
                .task(id: draft.id) {
                    // Finalize a running mock even if the deadline passed while the app was closed.
                    guard !draft.isPaused else { return }
                    do {
                        try await Task.sleep(for: .seconds(draft.secondsLeft(at: .now)))
                        guard !Task.isCancelled, session == nil else { return }
                        openMock(draft)
                    } catch { return }
                }
            } else {
                Label("Some questions changed or are missing. Your exam is saved. Restore the original question bank to continue.", systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
            }
            Button("Discard saved exam", role: .destructive) { confirmDiscard = true }
                .alert("Discard this exam?", isPresented: $confirmDiscard) {
                    Button("Discard", role: .destructive) { library.mockHistory.discard(draft) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("The unfinished exam and its answers are erased. You can't undo this.")
                }
        } header: {
            Text("In progress")
        } footer: {
            Text("Resume or discard this exam before starting another \(bank.code) mock.")
        }
    }

    @ViewBuilder private func missedActions(_ attempt: MockAttempt) -> some View {
        if !attempt.missedKeys.isEmpty {
            let saved = attempt.missedKeys.allSatisfy { app.isBookmarked(bank.bookmarkKind, key: $0) }
            Button(saved ? "All missed bookmarked" : "Bookmark all missed",
                   systemImage: saved ? "bookmark.fill" : "bookmark") {
                app.addBookmarks(bank.bookmarkKind, keys: attempt.missedKeys)
                Haptics.select()
            }
            .buttonStyle(.borderless)
            .font(.subheadline.weight(.medium))
            .disabled(saved)
            .accessibilityHint("Find these questions in practice with Bookmarked only.")

            Button("Retry missed (\(attempt.missedKeys.count))", systemImage: "arrow.clockwise") {
                retryAttempt = attempt
            }
            .buttonStyle(.borderless)
            .font(.subheadline.weight(.medium))
        }
    }

    // MARK: - Active Timed Exam

    private func activeExamView(session: MockSession) -> some View {
        Group {
            if let q = session.current {
                let shuffle = Presenter.shuffle(labels: q.optionLabels,
                                                key: Presenter.examKey(id: q.id, seed: session.optSeed))
                let picked = session.answers[q.key] ?? []
                let isMulti = q.answers.count > 1
                let isFlagged = session.flagged.contains(q.key)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(session.pos + 1) / \(session.questions.count)")
                                .font(.headline.monospacedDigit())
                            if isFlagged {
                                Label("Flagged", systemImage: "flag.fill")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(.orange)
                            }
                            Spacer()
                            Text("\(session.answeredCount) answered")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        // Paused hides the question, so the clock can't be stopped to keep working.
                        if session.isPaused {
                            ContentUnavailableView("Timer paused", systemImage: "pause.circle",
                                                   description: Text("Resume to see the question."))
                        } else {
                            ExamQuestionBadges(question: q, bank: bank)
                            ExamStemView(text: q.question)
                            if isMulti {
                                Text("Choose \(q.answers.count)")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            VStack(spacing: 10) {
                                ForEach(Array(shuffle.order.enumerated()), id: \.offset) { position, original in
                                    let opt = q.options[original]
                                    OptionButton(letter: optionLetter(position), isMulti: isMulti,
                                                 isPicked: picked.contains(opt.label), isAnswer: false, revealed: false,
                                                 action: {
                                                     Haptics.select()
                                                     session.select(opt.label)
                                                 }) {
                                        ExamOptionText(text: opt.text)
                                    }
                                }
                            }
                        }
                    }
                    .padding()
                }
                .id(q.key)
                .safeAreaInset(edge: .bottom) {
                    activeBottomBar(session: session)
                }
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Exit") { showQuitConfirm = true }
                    .confirmationDialog("Leave this mock exam?", isPresented: $showQuitConfirm, titleVisibility: .visible) {
                        Button("Pause and save for later") {
                            session.isPaused = true
                            if !session.isSubmitted { self.session = nil }
                        }
                        Button("Discard mock", role: .destructive) { confirmDiscard = true }
                        Button("Submit instead") { session.submit() }
                        Button("Keep going", role: .cancel) {}
                    }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let q = session.current {
                    let flagged = session.flagged.contains(q.key)
                    Button(flagged ? "Unflag" : "Flag", systemImage: flagged ? "flag.fill" : "flag") {
                        session.toggleFlag()
                        Haptics.select()
                    }
                    .tint(flagged ? .orange : nil)
                }
                Button(session.isPaused ? "Resume" : "Pause",
                       systemImage: session.isPaused ? "play.fill" : "pause") {
                    session.isPaused.toggle()
                }
                Button("Navigator", systemImage: "square.grid.3x3") {
                    showNavigator = true
                }
            }
        }
        .sheet(isPresented: $showNavigator) {
            MockNavigatorSheet(session: session)
        }
        .alert("Discard this exam?", isPresented: $confirmDiscard) {
            Button("Discard", role: .destructive) {
                if let draft = library.mockHistory.draft(forCode: bank.code), draft.id == session.id {
                    library.mockHistory.discard(draft)
                }
                self.session = nil
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The unfinished exam and its answers are erased. You can't undo this.")
        }
        .task(id: session.isSubmitted) {
            while !session.isSubmitted && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                session.tick()
            }
        }
    }

    private func activeBottomBar(session: MockSession) -> some View {
        ViewThatFits(in: .horizontal) {
            navigationRow(session: session, iconOnly: false)
            navigationRow(session: session, iconOnly: true)
        }
        .lineLimit(1)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func navigationRow(session: MockSession, iconOnly: Bool) -> some View {
        HStack {
            Button { session.go(to: session.pos - 1) } label: {
                NavLabel(title: "Previous", systemImage: "chevron.backward", iconOnly: iconOnly)
            }
            .buttonStyle(.bordered)
            .disabled(session.pos == 0)

            Spacer()

            let submit = Button("Submit") { showSubmitConfirm = true }
                .confirmationDialog("Submit mock exam now?", isPresented: $showSubmitConfirm, titleVisibility: .visible) {
                    Button("Submit exam") { session.submit() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    let unanswered = session.questions.count - session.answeredCount
                    let flagged = session.flagged.count
                    Text("\(session.answeredCount) of \(session.questions.count) answered"
                         + (unanswered > 0 ? " · \(unanswered) unanswered" : "")
                         + (flagged > 0 ? " · \(flagged) flagged" : "") + ".")
                }
            if session.pos >= session.questions.count - 1 {
                submit.buttonStyle(.borderedProminent)
            } else {
                submit.buttonStyle(.bordered)
                Spacer()
                Button { session.go(to: session.pos + 1) } label: {
                    NavLabel(title: "Next", systemImage: "chevron.forward", iconOnly: iconOnly, trailingIcon: true)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    // MARK: - Score Report & Review

    private func reportView(session: MockSession, result: MockAttempt) -> some View {
        let filteredIndices: [Int] = session.questions.indices.filter { i in
            let q = session.questions[i]
            switch reviewFilter {
            case .missed: return result.missedKeys.contains(q.key)
            case .all: return true
            case .flagged: return session.flagged.contains(q.key)
            }
        }

        return List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: result.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.title)
                            .foregroundStyle(result.passed ? .green : .red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.passed ? "Passed (\(result.percent)%)" : "Below pass mark (\(result.percent)%)")
                                .font(.title3.weight(.semibold))
                            Text("\(result.right) of \(result.total) correct · Pass mark \(passMark)% · \(formatDuration(result.durationSeconds))")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    ProgressView(value: Double(result.right), total: Double(max(1, result.total)))
                        .tint(result.passed ? .green : .red)
                }
                .padding(.vertical, 4)
            }

            Section {
                missedActions(result)
            }

            Section("Section breakdown") {
                ForEach(result.domainScores) { score in
                    if let domain = bank.domains.first(where: { $0.id == score.domainId }) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("§\(domain.id) \(domain.name)")
                                Text("\(score.right) / \(score.total) · Exam weight \(domain.weight)%")
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(score.percent)%")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background((score.percent >= passMark ? Color.green : Color.red).opacity(0.2), in: .capsule)
                        }
                    }
                }
            }

            Section {
                Picker("Questions", selection: $reviewFilter) {
                    ForEach(ReviewFilter.allCases) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)

                if filteredIndices.isEmpty {
                    Text(reviewFilter == .missed ? "No missed questions!" : "No questions in this filter.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredIndices, id: \.self) { index in
                        let q = session.questions[index]
                        let isRight = !result.missedKeys.contains(q.key)
                        Button {
                            reviewQuestionIndex = index
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: isRight ? "checkmark.circle.fill" : "xmark.circle.fill")
                                    .foregroundStyle(isRight ? .green : .red)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Q\(index + 1) · ID \(q.id)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text(q.question)
                                        .lineLimit(2)
                                        .font(.subheadline)
                                }
                                Spacer()
                                if session.flagged.contains(q.key) {
                                    Image(systemName: "flag.fill").font(.caption).foregroundStyle(.orange)
                                }
                                Image(systemName: "chevron.forward").foregroundStyle(.tertiary)
                            }
                        }
                        .tint(.primary)
                    }
                }
            } header: {
                Text("Review answers")
            }

            Section {
                Button("Take another mock") {
                    self.session = nil
                }
            }
        }
        .sheet(item: Binding(get: { reviewQuestionIndex.map { ReviewItem(index: $0) } },
                             set: { reviewQuestionIndex = $0?.index })) { item in
            MockReviewSheet(session: session, bank: bank, index: item.index)
        }
    }

    // MARK: - Helpers

    private func startMock() {
        var rng = SystemRandomNumberGenerator()
        let sampled = MockExamEngine.sample(questions: questions, bank: bank,
                                            count: preset.questionCount(for: bank),
                                            excludeNeedsReview: excludeNeedsReview, using: &rng)
        guard !sampled.isEmpty else {
            nothingToSample = true
            return
        }
        openMock(.start(bank: bank, questions: sampled, timeLimitSeconds: preset.durationMinutes(for: bank) * 60))
    }

    private func openMock(_ draft: MockDraft) {
        guard session == nil else { return }
        reviewFilter = .missed
        showNavigator = false
        showSubmitConfirm = false
        showQuitConfirm = false
        confirmDiscard = false
        session = library.mockHistory.open(draft, bank: bank, questions: questions) { [app] attempt in
            app.recordStudyAction()
            Haptics.verdict(correct: attempt.passed)
        }
        session?.isPaused = false
    }

    private func formatClock(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    private func formatDuration(_ seconds: Int) -> String {
        let m = max(1, (seconds + 30) / 60)
        return "\(m) min"
    }
}

private struct ReviewItem: Identifiable {
    let index: Int
    var id: Int { index }
}

private struct MockNavigatorSheet: View {
    let session: MockSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 8)], spacing: 8) {
                        ForEach(session.questions.indices, id: \.self) { index in
                            let q = session.questions[index]
                            let answered = (session.answers[q.key]?.count ?? 0) == q.answers.count
                            let flagged = session.flagged.contains(q.key)
                            Button {
                                session.go(to: index)
                                dismiss()
                            } label: {
                                Text("\(index + 1)")
                                    .font(.footnote.monospacedDigit())
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(answered ? AnyShapeStyle(Color(.accent).opacity(0.22)) : AnyShapeStyle(.fill.tertiary),
                                                in: .rect(cornerRadius: 8))
                                    .overlay(alignment: .topTrailing) {
                                        if flagged {
                                            Image(systemName: "flag.fill")
                                                .font(.system(size: 8))
                                                .foregroundStyle(.orange)
                                                .padding(3)
                                        }
                                    }
                                    .overlay {
                                        if index == session.pos {
                                            RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 3)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Question \(index + 1)")
                            .accessibilityValue((answered ? "answered" : "not answered") + (flagged ? ", flagged" : ""))
                            .accessibilityAddTraits(index == session.pos ? .isSelected : [])
                            .id(index)
                        }
                    }
                    .padding()
                }
                .onAppear { proxy.scrollTo(session.pos, anchor: .center) }
            }
            .navigationTitle("Questions (\(session.answeredCount)/\(session.questions.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

private struct MockReviewSheet: View {
    let session: MockSession
    let bank: ExamBank
    let index: Int
    @Environment(\.dismiss) private var dismiss
    @State private var safariDestination: SafariDestination?

    var body: some View {
        let q = session.questions[index]
        let shuffle = Presenter.shuffle(labels: q.optionLabels,
                                        key: Presenter.examKey(id: q.id, seed: session.optSeed))
        let picked = session.answers[q.key] ?? []
        let right = QuizRun.isCorrect(picked, q.answers)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ExamQuestionBadges(question: q, bank: bank)
                    ExamStemView(text: q.question)
                    VStack(spacing: 10) {
                        ForEach(Array(shuffle.order.enumerated()), id: \.offset) { position, original in
                            let opt = q.options[original]
                            OptionButton(letter: optionLetter(position), isMulti: q.answers.count > 1,
                                         isPicked: picked.contains(opt.label),
                                         isAnswer: q.answers.contains(opt.label), revealed: true, action: {}) {
                                ExamOptionText(text: opt.text)
                            }
                        }
                    }
                    Verdict(right: right,
                            answer: q.answers.compactMap { shuffle.origToDisplay[$0] }.sorted().joined(separator: ", "))
                    ExamExplanationView(question: q, shuffle: shuffle) { url in
                        safariDestination = SafariDestination(url: url)
                    }
                }
                .padding()
            }
            .navigationTitle("Question \(index + 1) of \(session.questions.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(item: $safariDestination) { destination in
                SafariView(url: destination.url)
                    .ignoresSafeArea()
            }
        }
    }
}
