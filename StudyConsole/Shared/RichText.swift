import SwiftUI

/// DSAI text with inline `code` and $math$ as one `Text`, so it wraps like prose. Formulas are drawn at
/// the current text size and colour; one SwiftMath can't parse shows as its source.
struct RichText: View {
    let text: String
    var style: Font.TextStyle = .body

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    init(_ text: String, style: Font.TextStyle = .body) {
        self.text = text
        self.style = style
    }

    var body: some View {
        let runs = Rich.splitInline(text)
        runs.reduce(Text(verbatim: "")) { Self.join($0, piece($1)) }
            .font(.system(style))
            // Images inside Text drop out of its accessibility label, so VoiceOver gets the source.
            .accessibilityLabel(Text(verbatim: runs.map(\.content).joined()))
    }

    /// Typed parameters keep the interpolation on Text's own overload (preview instrumentation can rewrap values).
    private static func join(_ a: Text, _ b: Text) -> Text { Text("\(a)\(b)") }

    private func piece(_ run: TextRun) -> Text {
        switch run.kind {
        case .text:
            return Text(verbatim: run.content)
        case .code:
            var code = AttributedString(run.content)
            code.font = .system(style, design: .monospaced)
            code.backgroundColor = Color.secondary.opacity(0.15)
            return Text(code)
        case .math:
            guard let math = MathImage.render(run.content, fontSize: fontSize, color: color),
                  let cgImage = math.image.cgImage else {
                return Text(verbatim: run.content).font(.system(style, design: .monospaced))
            }
            return Text(Image(decorative: cgImage, scale: math.image.scale)).baselineOffset(-math.descent)
        }
    }

    private var traits: UITraitCollection {
        UITraitCollection { traits in
            traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            traits.userInterfaceStyle = colorScheme == .dark ? .dark : .light
            traits.displayScale = displayScale
        }
    }

    private var fontSize: CGFloat {
        UIFont.preferredFont(forTextStyle: UIFont.TextStyle(style), compatibleWith: traits).pointSize
    }

    private var color: UIColor { UIColor.label.resolvedColor(with: traits) }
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
        RichText("A matrix $\\begin{bmatrix} 1 & 0 \\\\ 0 & 1 \\end{bmatrix}$ and a broken one $\\frac{a}{$ here.",
                 style: .callout)
    }
    .padding()
}
