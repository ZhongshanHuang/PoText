import UIKit

extension CGContext {
    /// Border strokes and text decorations use the same dash units.
    func setLinePattern(_ style: PoText.LineStyle, width: CGFloat) {
        let dash = width * 12, dot = width * 5, gap = width * 3
        let lengths: [CGFloat]
        switch style.intersection(.patternMask) {
        case .patternDot: lengths = [dot, gap]
        case .patternDash: lengths = [dash, gap]
        case .patternDashDot: lengths = [dash, gap, dot, gap]
        case .patternDashDotDot: lengths = [dash, gap, dot, gap, dot, gap]
        case .patternCircleDot:
            lengths = [0, gap]
            setLineCap(.round)
            setLineJoin(.round)
        default: lengths = []
        }
        setLineDash(phase: 0, lengths: lengths)
    }

    /// Keep the foreground in its original blend mode. Only non-normal shadows
    /// need an isolated pass. The normal path uses Core Graphics directly.
    func drawWithShadow(_ shadow: PoText.Shadow?, grouped: Bool = false, draw: () -> Void) {
        guard let shadow else { draw(); return }
        saveGState()
        if shadow.blendMode != .normal {
            setBlendMode(shadow.blendMode)
            beginTransparencyLayer(auxiliaryInfo: nil)
        }
        saveGState()
        setShadow(offset: shadow.offset, blur: shadow.blur, color: shadow.color.cgColor)
        if grouped { beginTransparencyLayer(auxiliaryInfo: nil) }
        draw()
        if grouped { endTransparencyLayer() }
        restoreGState()
        if shadow.blendMode != .normal {
            // Knock out the casting shape before compositing the shadow.
            setBlendMode(.destinationOut)
            draw()
            endTransparencyLayer()
        }
        restoreGState()
        if shadow.blendMode != .normal { draw() }
    }
}
