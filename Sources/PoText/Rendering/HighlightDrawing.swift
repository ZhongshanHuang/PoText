import UIKit

/// Paths are in layout coordinates. Fragment offsets are display offsets, so
/// a token and a source range with the same UTF-16 indices stay independent.
struct HighlightDrawing {
    struct Group {
        let style: PoText.HighlightStyle
        let fill: CGColor?
        let stroke: CGColor?
        let path = CGMutablePath()

        var lineWidth: CGFloat { stroke == nil ? 0 : style.borderWidth }
        var needsRedraw: Bool {
            style.foregroundColor != nil || style.underline != nil || style.strikethrough != nil ||
            fill?.alpha == 1
        }

        func append(_ rect: CGRect) {
            let inset = style.padding
            let box = CGRect(x: rect.minX - inset.left, y: rect.minY - inset.top,
                             width: rect.width + inset.left + inset.right,
                             height: rect.height + inset.top + inset.bottom)
            guard box.width > 0, box.height > 0, box.minX.isFinite, box.maxX.isFinite,
                  box.minY.isFinite, box.maxY.isFinite else { return }
            let radius = max(0, min(style.cornerRadius, box.width / 2, box.height / 2))
            path.addRoundedRect(in: box, cornerWidth: radius, cornerHeight: radius)
        }
    }

    private(set) var groups = [Group]()
    private(set) var bounds = CGRect.null
    private(set) var hasBackground = false
    private var paintOverrides = [Int: Int]()

    init(layout: PoText.Layout, hit: PoText.Hit, fallback: PoText.HighlightStyle, viewport: CGRect) {
        let traits = layout.environment.traits
        let start = layout.firstLine(endingAfter: viewport.minY)
        var indices = [PoText.HighlightStyle: Int]()
        for line in layout.lines[start...] {
            if line.rect.minY >= viewport.maxY { break }
            var previous: Int?
            var span = CGRect.null
            for fragment in line.fragments {
                let offset = fragment.range.lowerBound
                guard let position = layout.indexMap[offset], position.origin == hit.position.origin,
                      hit.utf16Range.contains(position.offset), let run = layout.run(at: offset) else { continue }
                let style = run.highlightStyle ?? fallback
                let index: Int
                if let existing = indices[style] {
                    index = existing
                } else {
                    let fill = style.backgroundColor?.resolvedColor(with: traits).cgColor
                    let stroke = style.borderWidth.isFinite && style.borderWidth > 0
                        ? style.borderColor?.resolvedColor(with: traits).cgColor : nil
                    let group = Group(style: style, fill: fill, stroke: stroke)
                    guard group.needsRedraw || fill != nil || stroke != nil else { continue }
                    if fill != nil || stroke != nil { hasBackground = true }
                    index = groups.count
                    indices[style] = index
                    groups.append(group)
                }
                if groups[index].needsRedraw {
                    paintOverrides[offset] = index
                    // Include overhanging ink, including a shifted baseline and shadows.
                    let paint = run.style.paint
                    let shadow = paint.shadow.map { max(abs($0.offset.width), abs($0.offset.height)) + 4 * $0.blur } ?? 0
                    let outset = fragment.font.pointSize * (1 + abs(paint.strokeWidth ?? 0) / 100)
                        + abs(run.style.typography.baselineOffset ?? 0) + shadow
                    bounds = bounds.union(fragment.rect.insetBy(dx: -outset, dy: -outset))
                }
                guard groups[index].fill != nil || groups[index].stroke != nil else { continue }
                for cluster in fragment.clusters where !cluster.rect.isEmpty {
                    if let previous, previous != index || cluster.rect.minX > span.maxX + 0.01 ||
                        cluster.rect.maxX < span.minX - 0.01 {
                        groups[previous].append(span)
                        span = .null
                    }
                    previous = index
                    span = span.union(cluster.rect)
                }
            }
            if let previous { groups[previous].append(span) }
        }
        for group in groups where !group.path.isEmpty {
            let outset = group.lineWidth / 2 + 1
            bounds = bounds.union(group.path.boundingBoxOfPath.insetBy(dx: -outset, dy: -outset))
        }
    }

    func drawBackground(in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        for group in groups {
            if let fill = group.fill {
                context.setFillColor(fill)
                context.addPath(group.path)
                context.fillPath()
            }
            if let stroke = group.stroke {
                context.setLineWidth(group.lineWidth)
                context.setStrokeColor(stroke)
                context.addPath(group.path)
                context.strokePath()
            }
        }
    }

    func paint(_ original: PoText.Paint, at offset: Int) -> PoText.Paint {
        var value = original
        // Only fills and borders need a separate background pass.
        if hasBackground { value.background = nil }
        if let index = paintOverrides[offset] {
            let style = groups[index].style
            if let color = style.foregroundColor { value.foreground = color }
            if let underline = style.underline { value.underline = underline }
            if let strike = style.strikethrough { value.strikethrough = strike }
        }
        return value
    }
}
