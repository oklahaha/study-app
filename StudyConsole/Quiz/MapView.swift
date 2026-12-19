import SwiftUI

/// Every question in the run, marked unanswered, right or wrong; tap one to jump to it.
struct MapView<Item: Quizzable>: View {
    let store: QuizStore<Item>
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 8)], spacing: 8) {
                    ForEach(Array(store.run.enumerated()), id: \.offset) { index, key in
                        cell(index, store.outcome(for: key))
                    }
                }
                .padding()
            }
            .navigationTitle("Map")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func cell(_ index: Int, _ outcome: Outcome) -> some View {
        Button {
            store.go(to: index)
            dismiss()
        } label: {
            Text("\(index + 1)")
                .font(.footnote.monospacedDigit())
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(fill(outcome), in: .rect(cornerRadius: 8))
                .overlay {
                    if index == store.pos { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary, lineWidth: 2) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Question \(index + 1)")
        .accessibilityValue(outcome == .right ? "right" : outcome == .wrong ? "wrong" : "not answered")
        .accessibilityAddTraits(index == store.pos ? .isSelected : [])
    }

    private func fill(_ outcome: Outcome) -> AnyShapeStyle {
        switch outcome {
        case .right: AnyShapeStyle(.green.opacity(0.3))
        case .wrong: AnyShapeStyle(.red.opacity(0.3))
        case .unanswered: AnyShapeStyle(.fill.tertiary)
        }
    }
}
