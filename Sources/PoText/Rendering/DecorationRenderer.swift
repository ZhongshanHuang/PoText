import CoreText
import UIKit

enum DecorationRenderer {
    static func draw(_ fragment: GlyphFragment, line: PoText.Line, paint: PoText.Paint,
                     foreground: UIColor, layout: PoText.Layout, in ctx: CGContext) {
        let x = line.rect.minX
        let font = fragment.font as CTFont
        func decorate(_ decoration: PoText.Decoration?, at y: CGFloat) {
            guard let decoration, decoration.style.rawValue & 0xFF != 0 else { return }
            let style = decoration.style
            let thickness = max(0.75, CTFontGetUnderlineThickness(font)) * (style.contains(.thick) ? 2 : 1)
            ctx.saveGState()
            defer { ctx.restoreGState() }
            ctx.setStrokeColor((decoration.color ?? foreground).cgColor)
            ctx.setLineWidth(thickness)
            ctx.setLineCap(.butt)
            ctx.beginPath()
            let pattern = PoText.LineStyle(rawValue: style.rawValue & PoText.LineStyle.patternMask.rawValue)
            BorderRenderer.setLinePattern(in: ctx, style: pattern, width: thickness, phase: 0)

            func segment(_ rect: CGRect) {
                guard !rect.isNull, rect.width > 0 else { return }
                func rule(_ y: CGFloat) {
                    ctx.move(to: CGPoint(x: rect.minX - x, y: y))
                    ctx.addLine(to: CGPoint(x: rect.maxX - x, y: y))
                }
                rule(y + thickness / 2)
                if style.contains(.double) { rule(y - 1.5 * thickness) }
            }

            if style.contains(.byWord), let start = layout.indexMap[fragment.range.lowerBound] {
                // The typesetter splits fragments at source/token boundaries.
                let string = layout.content(start.origin).string as NSString
                let spaces = CharacterSet.whitespacesAndNewlines as NSCharacterSet
                var span = CGRect.null
                for cluster in fragment.clusters {
                    let offset = start.offset + cluster.range.lowerBound - fragment.range.lowerBound
                    if offset < 0 || offset >= string.length || spaces.characterIsMember(string.character(at: offset)) {
                        segment(span)
                        span = .null
                    } else {
                        span = span.union(cluster.rect)
                    }
                }
                segment(span)
            } else {
                segment(fragment.rect)
            }
            ctx.strokePath()
        }
        decorate(paint.underline, at: CTFontGetUnderlinePosition(font))
        decorate(paint.strikethrough, at: fragment.font.xHeight * 0.5)
    }
}
