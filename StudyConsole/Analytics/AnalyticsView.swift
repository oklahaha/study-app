import Charts
import SwiftUI

/// Study insights: 30-day activity chart, weighted exam readiness, SRS maturity, 7-day forecast, and leeches.
struct AnalyticsView: View {
    @Environment(AppStore.self) private var app
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var previewCard: Card?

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
                        HStack(spacing: 20) {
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

                if case .ready(let store) = library.flashcards {
                    let maturity = StudyAnalytics.srsMaturity(cards: store.cards, states: store.states)
                    let forecast = StudyAnalytics.reviewForecast(cards: store.cards, states: store.states, days: 7, now: now)
                    let leeches = StudyAnalytics.leeches(cards: store.cards, states: store.states)

                    Section("Flashcard maturity") {
                        HStack(spacing: 12) {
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
    private func readinessRow(bank: ExamBank, state: Loaded<QuizStore<ExamQuestion>>) -> some View {
        switch state {
        case .loading:
            LabeledContent(bank.title) { ProgressView() }
        case .failed(let msg):
            LabeledContent(bank.title, value: msg)
        case .ready(let store):
            let r = StudyAnalytics.examReadiness(bank: bank, questions: store.items, outcome: store.outcome(for:))
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bank.title).font(.headline)
                        Text("\(r.answered) of \(r.total) answered · weighted by exam guide")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let pct = r.weightedPercent {
                        Text("\(pct)%")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background((pct >= passMark ? Color.green : Color.red).opacity(0.2), in: .capsule)
                    } else {
                        Text("–").foregroundStyle(.secondary)
                    }
                }

                ProgressView(value: Double(r.answered), total: Double(max(1, r.total)))
                    .tint(Color(.accent))

                let weak = r.weakDomainIds
                if !weak.isEmpty {
                    let weakNames = weak.compactMap { id in
                        bank.domains.first(where: { $0.id == id }).map { "§\($0.id) \($0.name)" }
                    }
                    HStack {
                        Text("Below \(passMark)%: \(weakNames.joined(separator: ", "))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Drill") {
                            dismiss()
                            library.openExamSections(bank: bank, sections: weak)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }
}
