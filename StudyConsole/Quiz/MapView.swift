import SwiftUI

private enum MapScope: String, CaseIterable, Identifiable {
    case all = "All"
    case unanswered = "Left"
    case wrong = "Wrong"
    case saved = "Saved"

    var id: String { rawValue }
}

/// Every question in the run, marked unanswered, right or wrong; auto-scrolls to the current question
/// and filters by status or bookmark.
struct MapView<Item: Quizzable>: View {
    let store: QuizStore<Item>
    @Environment(\.dismiss) private var dismiss
    @State private var scope: MapScope = .all

    private var entries: [(index: Int, key: String, outcome: Outcome)] {
        store.run.enumerated().compactMap { index, key in
            let outcome = store.outcome(for: key)
            switch scope {
            case .all: return (index, key, outcome)
            case .unanswered: return outcome == .unanswered ? (index, key, outcome) : nil
            case .wrong: return outcome == .wrong ? (index, key, outcome) : nil
            case .saved: return store.isBookmarked(key: key) ? (index, key, outcome) : nil
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Show", selection: $scope) {
                    ForEach(MapScope.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                if entries.isEmpty {
                    ContentUnavailableView("No matching questions", systemImage: "square.grid.3x3",
                                           description: Text("No question in this run matches \"\(scope.rawValue)\"."))
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 8)], spacing: 8) {
                                ForEach(entries, id: \.index) { entry in
                                    cell(entry.index, key: entry.key, outcome: entry.outcome)
                                        .id(entry.index)
                                }
                            }
                            .padding()
                        }
                        .onAppear {
                            if scope == .all {
                                proxy.scrollTo(store.pos, anchor: .center)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Map (\(entries.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func cell(_ index: Int, key: String, outcome: Outcome) -> some View {
        let bookmarked = store.isBookmarked(key: key)
        return Button {
            store.go(to: index)
            dismiss()
        } label: {
            Text("\(index + 1)")
                .font(.footnote.monospacedDigit())
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(fill(outcome), in: .rect(cornerRadius: 8))
                .overlay(alignment: .topTrailing) {
                    if bookmarked {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(Color(.accent))
                            .padding(3)
                    }
                }
                .overlay {
                    if index == store.pos { RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 3) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Question \(index + 1)")
        .accessibilityValue((outcome == .right ? "right" : outcome == .wrong ? "wrong" : "not answered")
                            + (bookmarked ? ", bookmarked" : ""))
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
