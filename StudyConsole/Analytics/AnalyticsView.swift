import Charts
import SwiftUI

/// Offline study activity, exam readiness, mock score trends, and flashcard progress.
struct AnalyticsView: View {
    @Environment(AppStore.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var previewCard: Card?
    @State private var expandedBanks: Set<String> = []

    var body: some View {
        let now = Date.now
        let activity30 = Streak.lastDays(app.settings.activity, count: 30, now: now)
        let total30 = activity30.reduce(0) { $0 + $1.count }
        let currentStreak = app.streak(at: now)
        let longestStreak = Streak.longest(app.settings.activity)

        NavigationStack {
            List {
                Section("Study activity · 30 days") {
                    VStack(alignment: .leading, spacing: 12) {
                        metricGrid(columns: 3) {
                            metric("Current streak", "\(currentStreak)d")
                            metric("Best streak", "\(longestStreak)d")
                            metric("30-day actions", total30.formatted())
                        }
                        Chart(activity30) { day in
                            BarMark(x: .value("Day", day.date, unit: .day),
                                    y: .value("Actions", day.count))
                                .foregroundStyle(Color(.accent))
                                .cornerRadius(3)
                        }
                        .frame(height: 120)
                        .chartXAxis {
                            AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Exam readiness") {
                    readinessRow(bank: .pmle, state: library.pmle)
                    readinessRow(bank: .aif, state: library.aif)
                }

                if !library.mockHistory.history.attempts.isEmpty {
                    Section {
                        scoreTrend(for: .pmle)
                        scoreTrend(for: .aif)
                    } header: {
                        Text("Mock scores")
                    } footer: {
                        Text("Each point is a completed mock, oldest to newest. The dashed line marks the \(passMark)% pass score.")
                    }
                }

                if case .ready(let store) = library.flashcards {
                    let maturity = StudyAnalytics.srsMaturity(cards: store.cards, states: store.states)
                    let forecast = StudyAnalytics.reviewForecast(cards: store.cards, states: store.states, days: 7, now: now)
                    let leeches = StudyAnalytics.leeches(cards: store.cards, states: store.states)

                    Section("Flashcard maturity") {
                        metricGrid(columns: 4) {
                            metric("New", maturity.fresh.formatted())
                            metric("Learning", maturity.learning.formatted())
                            metric("Young", maturity.young.formatted())
                            metric("Mature", maturity.mature.formatted())
                        }
                        .padding(.vertical, 4)
                    }

                    Section("Upcoming reviews · 7 days") {
                        Chart(forecast) { day in
                            BarMark(x: .value("Day", day.date, unit: .day),
                                    y: .value("Due", day.dueCount))
                                .foregroundStyle(Color(.accent))
                                .cornerRadius(4)
                        }
                        .frame(height: 120)
                        .chartXAxis {
                            AxisMarks(values: .stride(by: .day)) { _ in
                                AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    if !leeches.isEmpty {
                        Section("Hardest cards (2+ lapses)") {
                            ForEach(leeches) { leech in
                                Button {
                                    previewCard = leech.card
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("\(leech.card.course) · \(store.unitLabel(for: leech.card))")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Text(leech.card.front)
                                                .font(.subheadline)
                                                .lineLimit(2)
                                        }
                                        Spacer()
                                        Text("\(leech.lapses)×")
                                            .font(.footnote.weight(.semibold).monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .tint(.primary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Stats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $previewCard) { card in
                CardPreviewSheet(card: card) { slug in
                    previewCard = nil
                    dismiss()
                    library.openNote(slug: slug)
                }
            }
        }
    }

    private func metricGrid(columns: Int, @ViewBuilder content: () -> some View) -> some View {
        let count = dynamicTypeSize.isAccessibilitySize ? 2 : columns
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading), count: count),
                         spacing: 12, content: content)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.headline.monospacedDigit())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func scoreTrend(for bank: ExamBank) -> some View {
        let attempts = library.mockHistory.attempts(for: bank)
        if let latest = attempts.first {
            VStack(alignment: .leading, spacing: 8) {
                LabeledContent(bank.code, value: "Latest \(latest.percent)%")
                    .font(.headline.monospacedDigit())
                Text(attempts.count == 1 ? "1 attempt" : "\(attempts.count) attempts")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                // The ordinal keeps even two mocks taken in the same minute distinct.
                Chart {
                    RuleMark(y: .value("Pass mark", passMark))
                        .foregroundStyle(.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .accessibilityLabel("Pass mark")
                        .accessibilityValue("\(passMark)%")
                    ForEach(attempts.reversed().enumerated(), id: \.element.id) { index, attempt in
                        LineMark(x: .value("Attempt", index + 1), y: .value("Score", attempt.percent))
                            .foregroundStyle(Color(.accent))
                            .symbol(.circle)
                            .symbolSize(attempts.count > 20 ? 12 : 32)
                            .accessibilityLabel("Attempt \(index + 1), \(attempt.date.formatted(date: .abbreviated, time: .shortened))")
                            .accessibilityValue("\(attempt.percent)%, \(attempt.passed ? "passed" : "below pass mark")")
                    }
                }
                .chartXAxis(.hidden)
                .chartXScale(domain: 0.5...(Double(attempts.count) + 0.5))
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(values: [0, 35, passMark, 100]) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let score = value.as(Int.self) { Text("\(score)%") }
                        }
                    }
                }
                .frame(height: 132)
                .accessibilityLabel("\(bank.code) mock scores")
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func readinessRow(bank: ExamBank, state: Loaded<QuizStore<ExamQuestion>>) -> some View {
        switch state {
        case .loading:
            LabeledContent(bank.title) { ProgressView() }
        case .failed(let msg):
            LabeledContent(bank.title, value: msg)
        case .ready(let store):
            let r = StudyAnalytics.examReadiness(bank: bank, questions: store.items, outcome: store.outcome(for:))
            VStack(alignment: .leading, spacing: 8) {
                Text(bank.title).font(.headline)
                Text("\(r.answered) of \(r.total) questions · \(r.attemptedSections) of \(r.domains.count) sections attempted")
                    .font(.subheadline.monospacedDigit())
                ProgressView(value: Double(r.answered), total: Double(max(1, r.total)))
                    .tint(Color(.accent))
                    .accessibilityLabel("Questions answered")
                if let weighted = r.weightedPercent, let raw = r.rawPercent {
                    LabeledContent("Weighted accuracy", value: "\(weighted)%")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                    Text("\(raw)% correct overall. Weighted accuracy uses exam weights for attempted sections only.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Answer a practice question to see your accuracy.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                DisclosureGroup("Section breakdown", isExpanded: Binding(get: {
                    expandedBanks.contains(bank.code)
                }, set: { expanded in
                    if expanded { expandedBanks.insert(bank.code) } else { expandedBanks.remove(bank.code) }
                })) {
                    ForEach(r.domains) { domain in
                        LabeledContent {
                            Text(domain.percent.map { "\($0)%" } ?? (domain.total == 0 ? "Unavailable" : "Untried"))
                        } label: {
                            Text(domain.name)
                            Text("\(domain.answered) of \(domain.total) answered · \(domain.weight)% weight")
                        }
                        .font(.subheadline.monospacedDigit())
                        .padding(.vertical, 4)
                    }
                }
                if !r.unattemptedDomainIds.isEmpty {
                    Button("Practice untried sections", systemImage: "circle.dashed") {
                        dismiss()
                        library.openExamSections(bank: bank, sections: r.unattemptedDomainIds)
                    }
                    .buttonStyle(.borderless)
                    .font(.subheadline)
                }

                let weak = r.weakDomains
                if !weak.isEmpty {
                    Divider()
                    Text("Below \(passMark)%").font(.subheadline.weight(.semibold))
                    ForEach(weak) { domain in
                        LabeledContent("§\(domain.id) \(domain.name)",
                                       value: "\(domain.percent ?? 0)% · \(domain.answered) answered")
                            .font(.footnote.monospacedDigit())
                    }
                    Button("Drill these sections", systemImage: "target") {
                        dismiss()
                        library.openExamSections(bank: bank, sections: r.weakDomainIds)
                    }
                    .buttonStyle(.bordered)
                    .font(.subheadline)
                }
            }
            .padding(.vertical, 4)
        }
    }
}
