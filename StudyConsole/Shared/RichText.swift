import SwiftUI

/// DSAI text with inline `code` and $math$ as one `Text`, so it wraps like prose. Formulas are drawn as
/// template masks at the current text size, so they inherit `.foregroundStyle` (including `.secondary` and
/// Light/Dark). Any formula shrunk to fit a narrow screen gets an optional zoom button.
struct RichText: View {
    let text: String
    var style: Font.TextStyle = .body
    var allowFormulaZoom = true

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.displayScale) private var displayScale
    @State private var width: CGFloat = .infinity // the width the text is offered
    @State private var showZoom = false

    init(_ text: String, style: Font.TextStyle = .body, allowFormulaZoom: Bool = true) {
        self.text = text
        self.style = style
        self.allowFormulaZoom = allowFormulaZoom
    }

    var body: some View {
        let runs = Rich.splitInline(text)
        let rendered = runs.map { run -> (run: TextRun, math: RenderedMath?) in
            guard run.kind == .math else { return (run, nil) }
            return (run, MathImage.render(run.content, fontSize: fontSize, color: .black, scale: displayScale))
        }
        let wideFormulas: [String] = width.isFinite && width > 0
            ? rendered.compactMap { item in
                guard let m = item.math, width / m.image.size.width < 0.85 else { return nil }
                return item.run.content
            }
            : []

        VStack(alignment: .leading, spacing: 6) {
            rendered.reduce(Text(verbatim: "")) { Self.join($0, piece($1.run, math: $1.math)) }
                .font(.system(style))
                // Images inside Text drop out of its accessibility label, so VoiceOver gets the source.
                .accessibilityLabel(Text(verbatim: runs.map(\.content).joined()))
                // Takes the offered width whatever the text draws, so measuring it can't feed back into the formulas.
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }

            if allowFormulaZoom && !wideFormulas.isEmpty {
                Button {
                    showZoom = true
                } label: {
                    Label(wideFormulas.count == 1 ? "Zoom wide formula" : "Zoom \(wideFormulas.count) wide formulas",
                          systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .sheet(isPresented: $showZoom) {
                    FormulaZoomSheet(formulas: wideFormulas)
                }
            }
        }
    }

    /// Typed parameters keep the interpolation on Text's own overload (preview instrumentation can rewrap values).
    private static func join(_ a: Text, _ b: Text) -> Text { Text("\(a)\(b)") }

    private func piece(_ run: TextRun, math: RenderedMath?) -> Text {
        switch run.kind {
        case .text:
            return Text(verbatim: run.content)
        case .code:
            var code = AttributedString(run.content)
            code.font = .system(style, design: .monospaced)
            code.backgroundColor = Color.secondary.opacity(0.15)
            return Text(code)
        case .math:
            guard let math, let cgImage = math.image.cgImage else {
                return Text(verbatim: run.content).font(.system(style, design: .monospaced))
            }
            // A formula wider than the text shrinks to fit rather than running off the screen.
            let fit = width > 0 ? min(1, width / math.image.size.width) : 1
            let image = Image(decorative: cgImage, scale: math.image.scale / fit).renderingMode(.template)
            return Text(image).baselineOffset(-math.descent * fit)
        }
    }

    private var traits: UITraitCollection {
        UITraitCollection { traits in
            traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            traits.displayScale = displayScale
        }
    }

    /// A little larger than the text, as KaTeX does: Latin Modern looks small next to SF.
    private var fontSize: CGFloat {
        (UIFont.preferredFont(forTextStyle: UIFont.TextStyle(style), compatibleWith: traits).pointSize * 1.15).rounded()
    }
}

/// Shows wide DSAI formulas at full legible size in a horizontally scrollable sheet.
private struct FormulaZoomSheet: View {
    let formulas: [String]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(Array(formulas.enumerated()), id: \.offset) { _, tex in
                        ScrollView(.horizontal, showsIndicators: true) {
                            if let rendered = MathImage.render(tex, fontSize: 24, color: .black, scale: displayScale),
                               let cg = rendered.image.cgImage {
                                Image(decorative: cg, scale: rendered.image.scale)
                                    .renderingMode(.template)
                                    .foregroundStyle(.primary)
                                    .padding()
                            } else {
                                Text(tex).font(.callout.monospaced()).padding()
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.fill.quinary, in: .rect(cornerRadius: 12))
                        .accessibilityLabel(Text(verbatim: tex))
                    }
                }
                .padding()
            }
            .navigationTitle(formulas.count == 1 ? "Formula" : "Formulas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

private extension UIFont.TextStyle {
    init(_ style: Font.TextStyle) {
        self = switch style {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}

#Preview {
    VStack(alignment: .leading, spacing: 16) {
        RichText("The CI is $\\bar{x} \\pm z \\frac{\\sigma}{\\sqrt{n}}$ using `df.mean()`.")
        RichText("Secondary explanation with $\\sigma^2 / n$.", style: .subheadline).foregroundStyle(.secondary)
        RichText("Wider than the screen: $score = \\beta_0 + \\beta_1 W_2 + \\beta_2 W_3 + \\beta_3 W_4 + \\beta_4 W_5 + \\beta_5 W_6 + \\beta_6 M_B + \\beta_7 M_C + \\text{error}$.")
    }
    .padding()
}
