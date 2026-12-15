import CoreText
import UIKit

/// A paint-specific snapshot. A restyled layout must get a new plan, even when
/// it shares every line and glyph with the previous layout.
struct RenderPlan: Sendable {
    struct Features: OptionSet, Sendable {
        let rawValue: UInt8
        static let background = Self(rawValue: 1 << 0)
        static let gradient = Self(rawValue: 1 << 1)
        static let border = Self(rawValue: 1 << 2)
        static let interaction = Self(rawValue: 1 << 3)

        /// Only inspect visible source and token ranges. A long truncated
        /// document can have thousands of hidden runs.
        static func collect(_ layout: PoText.Layout) -> Self {
            var result = Self()
            for segment in layout.indexMap.segments where !segment.display.isEmpty {
                let content = layout.content(segment.start.origin)
                let start = content.runIndex(at: segment.start.offset)
                let end = segment.start.offset + segment.display.count
                for run in content.runs[start...] {
                    if run.utf16Range.lowerBound >= end || Task.isCancelled { break }
                    let paint = run.style.paint
                    if run.action != nil { result.insert(.interaction) }
                    if paint.border != nil || paint.blockBorder != nil { result.insert(.border) }
                    guard run.attachment == nil else { continue }
                    if paint.backgroundStyle != nil { result.insert(.background) }
                    if paint.foregroundStyle?.scope != nil || paint.backgroundStyle?.scope != nil ||
                        (paint.strokeStyle?.scope != nil && (paint.strokeWidth ?? 0) != 0) {
                        result.insert(.gradient)
                    }
                }
            }
            return result
        }
    }

    let layout: PoText.Layout
    let features: Features
    let gradients: GradientPlan?
    let borders: BorderPlan?
    let tileMetrics: TileMetrics?

    init(_ layout: PoText.Layout, tiled: Bool = false) {
        self.layout = layout
        let features = Features.collect(layout)
        self.features = features
        gradients = features.contains(.gradient) ? GradientPlan(layout) : nil
        var borders = features.contains(.border) ? BorderPlan() : nil
        let needsClipping = tiled || (layout.lines.count > 8 && features.contains(.interaction))
        var metrics = needsClipping ? TileMetrics() : nil
        if borders != nil || metrics != nil {
            for (row, line) in layout.lines.enumerated() {
                if Task.isCancelled { break }
                for fragment in line.fragments {
                    guard let paint = layout.run(at: fragment.range.lowerBound)?.style.paint else { continue }
                    borders?.append(paint, rect: fragment.rect, row: row, layout: layout)
                    metrics?.include(fragment, line: line, paint: paint)
                }
            }
        }
        self.borders = borders
        tileMetrics = metrics
    }

    /// Allow for the combination of a shifted fragment and an outward border.
    func rows(in clip: CGRect) -> Range<Int> {
        guard let metrics = tileMetrics else { return layout.lines.indices }
        let padding = metrics.padding + (borders?.padding ?? 0)
        let start = layout.firstLine(endingAfter: clip.minY - padding)
        let bottom = clip.maxY + padding
        var end = layout.firstLine(endingAfter: bottom)
        if end < layout.lines.count, layout.lines[end].rect.minY < bottom { end += 1 }
        return start..<max(start, end)
    }

    struct TileMetrics: Sendable {
        private(set) var padding: CGFloat = 0

        mutating func include(_ fragment: GlyphFragment, line: PoText.Line, paint: PoText.Paint) {
            let stroke = abs(paint.strokeWidth ?? 0) * fragment.font.pointSize / 100
            let shadow = paint.shadow.map { abs($0.offset.height) + 4 * $0.blur } ?? 0
            padding = max(padding, line.rect.minY - fragment.rect.minY, fragment.rect.maxY - line.rect.maxY)
            for batch in fragment.batches {
                let box = CTFontGetBoundingBox(batch.font as CTFont)
                let extent = max(batch.font.pointSize, abs(box.minY), abs(box.maxY))
                let shift = batch.positions.reduce(CGFloat.zero) { max($0, abs($1.y)) }
                padding = max(padding, extent + shift + stroke + shadow)
            }
        }
    }
}
