import SwiftUI

/// The chrome both quizzes share: position and score, Previous / Next, and the toolbar
/// (Wrong only, filter, map, jump, reset). The card and the filter are the caller's.
struct QuizView<Item: Quizzable, Card: View, Filter: View>: View {
    let store: QuizStore<Item>
    let title: String
    let filter: () -> Filter
    let card: (Item) -> Card

    @State private var showFilter = false
    @State private var showMap = false
    @State private var showJump = false
    @State private var showReset = false
    @State private var jumpText = ""
    @State private var opened = false

    init(store: QuizStore<Item>, title: String, @ViewBuilder filter: @escaping () -> Filter,
         @ViewBuilder card: @escaping (Item) -> Card) {
        self.store = store
        self.title = title
        self.filter = filter
        self.card = card
    }

    var body: some View {
        Group {
            if let item = store.current {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        card(item)
                    }
                    .padding()
                }
                .id("\(item.key)|\(store.wrongOnly)") // each question, and each rebuilt run, starts at the top
                .safeAreaInset(edge: .bottom) { navigation }
            } else if store.wrongOnly {
                ContentUnavailableView {
                    Label("No wrong answers here", systemImage: "checkmark.circle")
                } description: {
                    Text("No question in this filter has a wrong answer.")
                } actions: {
                    Button("Show all questions") { store.setWrongOnly(false) }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                ContentUnavailableView("No questions", systemImage: "questionmark.circle",
                                       description: Text("This file has no usable questions."))
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Only a fresh visit rebuilds Wrong only; coming back from another tab or a sheet keeps the run.
            if !opened {
                opened = true
                store.reopen()
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Map", systemImage: "square.grid.3x3") { showMap = true }
                    .disabled(store.run.isEmpty)
                Menu("More", systemImage: "ellipsis") {
                    Toggle("Wrong only (\(store.wrongCount))", isOn: Binding(get: { store.wrongOnly },
                                                                             set: { store.setWrongOnly($0) }))
                    Button("Filter", systemImage: "line.3.horizontal.decrease") { showFilter = true }
                    Button("Jump to question", systemImage: "arrow.right.to.line") {
                        jumpText = ""
                        showJump = true
                    }
                    .disabled(store.run.isEmpty)
                    Divider()
                    Button("Reset", systemImage: "arrow.counterclockwise", role: .destructive) { showReset = true }
                }
            }
        }
        .sheet(isPresented: $showFilter) {
            NavigationStack {
                filter()
                    .navigationTitle("Filter")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showFilter = false } }
                    }
            }
        }
        .sheet(isPresented: $showMap) { MapView(store: store) }
        .alert("Jump to question", isPresented: $showJump) {
            TextField("1–\(store.run.count)", text: $jumpText)
                .keyboardType(.numberPad)
            Button("Go") {
                if let n = Int(jumpText), (1...store.run.count).contains(n) { store.go(to: n - 1) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Reset all progress and answers, and reshuffle?", isPresented: $showReset,
                            titleVisibility: .visible) {
            Button("Reset", role: .destructive) { store.reset() }
        }
    }

    private var header: some View {
        let t = store.runTally
        return HStack(alignment: .firstTextBaseline) {
            Text("\(store.pos + 1) / \(store.run.count)")
                .font(.headline.monospacedDigit())
            Spacer()
            Text(t.answered == 0 ? "No answers yet" : "\(QuizStore<Item>.percent(t))% · \(t.right) right · \(t.wrong) wrong")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var navigation: some View {
        HStack {
            Button { store.go(to: store.pos - 1) } label: { NavLabel(title: "Previous", systemImage: "chevron.backward") }
                .disabled(store.pos == 0)
            Spacer()
            Button { store.go(to: store.pos + 1) } label: {
                NavLabel(title: "Next", systemImage: "chevron.forward", trailingIcon: true)
            }
            .disabled(store.pos >= store.run.count - 1)
        }
        .buttonStyle(.bordered)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

/// "‹ Previous" or "Next ›", and only the icon at accessibility text sizes, where the words would break
/// across lines (`.iconOnly` keeps the title for VoiceOver).
struct NavLabel: View {
    let title: String
    let systemImage: String
    var trailingIcon = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let label = Label(title, systemImage: systemImage)
        if dynamicTypeSize.isAccessibilitySize {
            label.labelStyle(.iconOnly)
        } else if trailingIcon {
            label.labelStyle(TrailingIconLabelStyle())
        } else {
            label
        }
    }
}

/// "Next >" rather than "> Next".
struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon
        }
    }
}

extension QuizStore {
    static func percent(_ t: (answered: Int, right: Int, wrong: Int)) -> Int {
        t.answered == 0 ? 0 : Int((Double(t.right) / Double(t.answered) * 100).rounded())
    }

    /// "12/416 · 75% · 3 wrong" over the whole bank, or "Not started · 416 questions".
    var summary: String {
        let t = bankTally
        guard t.answered > 0 else { return "Not started · \(items.count) questions" }
        return "\(t.answered)/\(items.count) · \(Self.percent(t))% · \(t.wrong) wrong"
    }
}

// MARK: - Parts both cards share

/// One option: its letter and content. After checking, the answer is green and a wrong pick red.
struct OptionButton<Content: View>: View {
    let letter: String
    let isMulti: Bool
    let isPicked: Bool
    let isAnswer: Bool
    let revealed: Bool
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var tone: Color? { revealed ? (isAnswer ? .green : isPicked ? .red : nil) : nil }
    private var accent: Color { tone ?? (isPicked ? .accentColor : .secondary) }

    var body: some View {
        // At accessibility sizes the mark and letter sit above the text, which then gets the full width.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        Button(action: action) {
            layout {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: symbol).foregroundStyle(accent)
                    Text(letter).font(.body.weight(.semibold).monospaced())
                }
                VStack(alignment: .leading, spacing: 6) { content() }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tone?.opacity(0.12) ?? (isPicked ? Color.accentColor.opacity(0.12) : .clear), in: .rect(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(tone ?? (isPicked ? .accentColor : Color(.separator)), lineWidth: isPicked || tone != nil ? 2 : 1)
            }
            .opacity(revealed && tone == nil ? 0.6 : 1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityValue(revealed ? (isAnswer ? "correct answer" : isPicked ? "your answer" : "") : "")
    }

    private var symbol: String {
        if revealed && isAnswer { return "checkmark.circle.fill" }
        if revealed && isPicked { return "xmark.circle.fill" }
        if isMulti { return isPicked ? "checkmark.square.fill" : "square" }
        return isPicked ? "largecircle.fill.circle" : "circle"
    }
}

/// Check, and why it isn't ready yet.
struct CheckRow<Item: Quizzable>: View {
    let store: QuizStore<Item>
    let needed: Int
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Button("Check") { store.check() }
                .buttonStyle(.borderedProminent)
                .disabled(!store.canCheck)
            if !store.canCheck {
                Text(needed == 1 ? "Pick an answer to check it"
                     : store.pending.count < needed ? "Pick \(needed - store.pending.count) more to check"
                     : "Pick only \(needed) to check")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// "Correct", or "Incorrect. The answer is B, D" in the shown letters.
struct Verdict: View {
    let right: Bool
    let answer: String

    var body: some View {
        Label {
            Text(right ? "Correct" : "Incorrect. The answer is \(answer)")
        } icon: {
            Image(systemName: right ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(right ? .green : .red)
        }
        .font(.headline)
    }
}

/// Try again, and Next unless this is the last question.
struct CardActions<Item: Quizzable>: View {
    let store: QuizStore<Item>

    var body: some View {
        HStack {
            Button("Try again") { store.tryAgain() }
                .buttonStyle(.bordered)
            Spacer()
            if store.pos < store.run.count - 1 {
                Button { store.go(to: store.pos + 1) } label: {
                    NavLabel(title: "Next", systemImage: "arrow.right", trailingIcon: true)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}

/// The shown letter for an option position: "A", "B", …
func optionLetter(_ position: Int) -> String { String(UnicodeScalar(UInt8(65 + position))) }
