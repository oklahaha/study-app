import SwiftMath
import UIKit

struct RenderedMath {
    let image: UIImage
    /// How far the formula's baseline sits above the image's bottom edge.
    let descent: CGFloat
}

/// Inline LaTeX drawn by SwiftMath into an image, so it can sit inside a SwiftUI `Text`.
@MainActor enum MathImage {
    private final class Box {
        let value: RenderedMath
        init(_ value: RenderedMath) { self.value = value }
    }
    private static let cache: NSCache<NSString, Box> = {
        let c = NSCache<NSString, Box>()
        c.countLimit = 1000
        return c
    }()

    /// nil when SwiftMath can't parse the formula; the caller then shows its source.
    /// When rendered with `.black` and displayed with `.renderingMode(.template)`, SwiftUI tints the
    /// formula with whatever `.foregroundStyle` is active (including `.secondary` and Light/Dark).
    static func render(_ tex: String, fontSize: CGFloat, color: UIColor = .black, scale: CGFloat = 0) -> RenderedMath? {
        let colorKey = color === UIColor.black ? "tpl" : "\(color)"
        let key = "\(fontSize)|\(scale)|\(colorKey)|\(tex)" as NSString
        if let hit = cache.object(forKey: key) { return hit.value }

        let label = MTMathUILabel()
        label.labelMode = .text
        label.textAlignment = .left
        label.fontSize = fontSize
        label.textColor = color
        label.latex = LaTeXCompat.rewrite(tex)
        guard label.error == nil else { return nil }
        let fit = label.sizeThatFits(.zero)
        guard fit.width > 0, fit.height > 0 else { return nil }

        // The label centres a formula shorter than half the font size, so give it at least that height.
        let size = CGSize(width: ceil(fit.width), height: ceil(max(fit.height, fontSize / 2)))
        label.frame = CGRect(origin: .zero, size: size)
        label.setNeedsLayout()
        label.layoutIfNeeded()
        guard let display = label.displayList else { return nil }
        let baseline = (size.height - max(display.ascent + display.descent, fontSize / 2)) / 2 + display.descent

        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        if scale > 0 { format.scale = scale }
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            cg.translateBy(x: 0, y: size.height) // SwiftMath draws with y pointing up
            cg.scaleBy(x: 1, y: -1)
            display.draw(cg)
        }
        let result = RenderedMath(image: image, descent: baseline)
        cache.setObject(Box(result), forKey: key)
        return result
    }

    static func parses(_ tex: String) -> Bool {
        var error: NSError?
        return MTMathListBuilder.build(fromString: LaTeXCompat.rewrite(tex), error: &error) != nil && error == nil
    }
}
