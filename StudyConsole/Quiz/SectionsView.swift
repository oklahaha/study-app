import SwiftUI

/// The exam guide's sections: your accuracy in each next to its real exam weight. Selecting sections
/// narrows the run; none selected means all of them.
struct SectionsView: View {
    let store: QuizStore<ExamQuestion>
    let bank: ExamBank

    var body: some View {
        List {
            Section {
                Button {
                    store.setFilter(QuizFilter())
                } label: {
                    row(title: "All sections", detail: nil, selected: store.filter.sections.isEmpty)
                }
            }
            Section {
                ForEach(bank.domains) { domain in
                    Button {
                        toggle(domain.id)
                    } label: {
                        row(title: "§\(domain.id) \(domain.name)", detail: domain, selected: store.filter.sections.contains(domain.id))
                    }
                }
            } footer: {
                Text("Accuracy is over the whole bank. It turns green at \(passMark)% and red below it.")
            }
        }
        .tint(.primary) // row text stays plain; check marks use the asset accent, since Color.accentColor follows the tint
    }

    private func toggle(_ id: Int) {
        var sections = store.filter.sections
        if let i = sections.firstIndex(of: id) { sections.remove(at: i) } else { sections.append(id) }
        store.setFilter(QuizFilter(sections: sections.sorted()))
    }

    private func row(title: String, detail domain: Domain?, selected: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(selected ? AnyShapeStyle(Color(.accent)) : AnyShapeStyle(.tertiary))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let domain {
                    Text(domain.title).font(.subheadline).foregroundStyle(.secondary)
                    Text(domain.blurb).font(.footnote).foregroundStyle(.secondary)
                    Text("Exam weight \(domain.weight)%").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let domain { score(domain) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Green at or above the pass mark, red below it, neutral with no answers yet.
    private func score(_ domain: Domain) -> some View {
        let keys = store.items.filter { $0.domain == domain.id }.map(\.key)
        let t = QuizRun.tally(keys, outcome: store.outcome(for:))
        let percent = QuizStore<ExamQuestion>.percent(t)
        let tone: Color? = t.answered == 0 ? nil : percent >= passMark ? .green : .red
        return Text(t.answered == 0 ? "–" : "\(percent)%")
            .font(.body.monospacedDigit())
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background((tone ?? .clear).opacity(0.25), in: .capsule)
            .accessibilityLabel(t.answered == 0 ? "no answers yet" : "\(percent) percent right")
    }
}
