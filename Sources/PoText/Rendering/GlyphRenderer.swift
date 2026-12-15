import CoreText
import UIKit

/// Reuse unpositioned contours within a draw, never across concurrent tiles.
struct GlyphRenderer {
    private struct Key: Hashable {
        let font: UIFont
        let glyph: CGGlyph
    }

    private var contours = [Key: CGPath]()

    private mutating func outline(for batches: [GlyphBatch]) -> CGPath {
        let result = CGMutablePath()
        for batch in batches {
            for (glyph, position) in zip(batch.glyphs, batch.positions) {
                let key = Key(font: batch.font, glyph: glyph)
                let contour: CGPath
                if let cached = contours[key] {
                    contour = cached
                } else {
                    guard let path = CTFontCreatePathForGlyph(batch.font as CTFont, glyph, nil) else { continue }
                    if #available(iOS 16.0, *) {
                        // Remove component seams while preserving counters such as the hole in P.
                        contour = path.normalized(using: .winding)
                    } else {
                        contour = path
                    }
                    if contours.count < 512 { contours[key] = contour }
                }
                result.addPath(contour, transform: .init(translationX: position.x, y: position.y))
            }
        }
        return result
    }

    mutating func draw(_ fragment: GlyphFragment, line: PoText.Line, paint: PoText.Paint,
                       fills: inout FillRenderer, layout: PoText.Layout, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let width = paint.strokeWidth ?? 0
        let offset = fragment.range.lowerBound
        let fill = width <= 0 ? fills.region(for: paint.foregroundStyle, at: offset, channel: .foreground) : nil
        let stroke = width != 0 ? fills.region(for: paint.strokeStyle, at: offset, channel: .stroke) : nil
        let foreground = paint.foregroundStyle?.fallbackColor ?? .label
        ctx.setFillColor(foreground.cgColor)
        ctx.setTextDrawingMode(.fill)
        ctx.translateBy(x: line.rect.minX, y: line.baseline)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity

        // Ordinary solid text needs no path extraction or batch filtering.
        var monochrome = fragment.batches
        var native = [GlyphBatch]()
        if width != 0 || fill != nil {
            monochrome = fragment.batches.filter { batch in
                if CTFontGetSymbolicTraits(batch.font as CTFont).contains(.traitColorGlyphs) {
                    native.append(batch)
                    return false
                }
                return true
            }
        }

        let path = width != 0 ? outline(for: monochrome) : nil
        let lineWidth = abs(width) * fragment.font.pointSize / 100
        if path != nil {
            ctx.setStrokeColor((paint.strokeStyle?.fallbackColor ?? foreground).cgColor)
            ctx.setLineWidth(lineWidth)
            ctx.setLineJoin(.round)
        }
        var ink = CGRect.null
        if fill != nil {
            for batch in monochrome {
                let box = CTFontGetBoundingBox(batch.font as CTFont)
                for position in batch.positions {
                    ink = ink.union(box.offsetBy(dx: position.x, dy: position.y))
                }
            }
        }

        func paintMask(_ region: FillRenderer.Region?, bounds: CGRect, draw: () -> Void) {
            guard let region else { draw(); return }
            guard !bounds.isEmpty else { return }
            ctx.saveGState()
            ctx.beginTransparencyLayer(in: bounds.insetBy(dx: -1, dy: -1), auxiliaryInfo: nil)
            ctx.setFillColor(UIColor.black.cgColor)
            ctx.setStrokeColor(UIColor.black.cgColor)
            draw()
            ctx.setBlendMode(.sourceIn)
            region.draw(in: ctx, line: line)
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }

        ctx.drawWithShadow(paint.shadow, grouped: width < 0) {
            for batch in native { batch.draw(in: ctx) }
            if width <= 0 {
                paintMask(fill, bounds: ink) {
                    for batch in monochrome { batch.draw(in: ctx) }
                }
            }
            if let path, !path.isEmpty {
                let bounds = path.boundingBox.insetBy(dx: -lineWidth, dy: -lineWidth)
                paintMask(stroke, bounds: bounds) {
                    ctx.beginPath()
                    ctx.addPath(path)
                    ctx.strokePath()
                }
            }
            if paint.underline != nil || paint.strikethrough != nil {
                DecorationRenderer.draw(fragment, line: line, paint: paint, foreground: foreground,
                                        layout: layout, in: ctx)
            }
        }
    }
}

extension GlyphBatch {
    func draw(in context: CGContext) {
        CTFontDrawGlyphs(font as CTFont, glyphs, positions, glyphs.count, context)
    }
}
