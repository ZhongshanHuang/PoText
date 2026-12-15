import UIKit

enum BorderRenderer {
    static func draw(_ border: PoText.Border, rect: CGRect, in context: CGContext) {
        let style = border.lineStyle.intersection(.styleMask)
        let width = border.strokeWidth
        let stroke = !style.isEmpty && width > 0 ? border.strokeColor : nil
        guard border.fillColor != nil || stroke != nil else { return }
        let box = rect.inset(by: border.insets)
        let radius = border.cornerRadius

        func addPath(_ rect: CGRect, radius: CGFloat) {
            if radius > 0 {
                context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            } else {
                context.addRect(rect)
            }
        }

        // Clip to the outside of each ring. The second ring of a double
        // border starts two stroke widths beyond the original edge.
        func ring(color: UIColor, offset: CGFloat, thickness: CGFloat) {
            context.saveGState()
            defer { context.restoreGState() }
            let inner = box.insetBy(dx: -offset, dy: -offset)
            context.addRect(inner.insetBy(dx: -2 * width, dy: -2 * width))
            addPath(inner, radius: radius + offset)
            context.clip(using: .evenOdd)
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(thickness)
            context.setLineCap(.butt)
            context.setLinePattern(border.lineStyle, width: width)
            context.setLineJoin(border.lineJoin)
            let outset = offset + thickness / 2
            let corner = radius > 0 ? radius + (offset > 0 ? offset : outset) : 0
            addPath(box.insetBy(dx: -outset, dy: -outset), radius: corner)
            context.strokePath()
        }

        context.drawWithShadow(border.shadow, grouped: true) {
            if let fill = border.fillColor {
                context.setFillColor(fill.cgColor)
                addPath(box, radius: radius)
                context.fillPath()
            }
            guard let stroke else { return }
            ring(color: stroke, offset: 0, thickness: style == .thick ? 2 * width : width)
            if style == .double { ring(color: stroke, offset: 2 * width, thickness: width) }
        }
    }
}
