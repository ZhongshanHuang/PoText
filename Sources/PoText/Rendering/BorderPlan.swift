import UIKit

/// Merge once in visual order. The first and last rows of each series are
/// monotonic, even when a border covers several rows or overhangs the text.
struct BorderPlan: Sendable {
    struct Entry: Sendable {
        let border: PoText.Border
        var rect: CGRect
        let firstRow: Int
        var lastRow: Int
    }

    struct Series: Sendable {
        private var entries = [Entry]()

        mutating func append(_ border: PoText.Border, rect: CGRect, row: Int, block: Bool) {
            if let last = entries.last, last.border == border,
               block ? last.rect.maxY >= rect.minY - 0.01 :
                (last.rect.minY == rect.minY && abs(last.rect.maxX - rect.minX) < 0.01) {
                let index = entries.count - 1
                entries[index].rect = last.rect.union(rect)
                entries[index].lastRow = row
            } else {
                entries.append(Entry(border: border, rect: rect, firstRow: row, lastRow: row))
            }
        }

        func overlapping(_ rows: Range<Int>) -> ArraySlice<Entry> {
            guard !rows.isEmpty else { return [] }
            var low = 0, high = entries.count
            while low < high {
                let mid = (low + high) / 2
                if entries[mid].lastRow < rows.lowerBound { low = mid + 1 } else { high = mid }
            }
            return entries[low...].prefix { $0.firstRow < rows.upperBound }
        }
    }

    private(set) var blocks = Series()
    private(set) var inline = Series()
    private(set) var padding: CGFloat = 0

    mutating func append(_ paint: PoText.Paint, rect: CGRect, row: Int, layout: PoText.Layout) {
        if let border = paint.blockBorder {
            let line = layout.lines[row].rect
            let container = layout.container
            let width = container.width.isFinite ? container.width : layout.size.width
            let block = CGRect(x: container.insets.left, y: line.minY,
                               width: width - container.insets.left - container.insets.right, height: line.height)
            blocks.append(border, rect: block, row: row, block: true)
            includeOverflow(of: border)
        }
        if let border = paint.border {
            inline.append(border, rect: rect, row: row, block: false)
            includeOverflow(of: border)
        }
    }

    private mutating func includeOverflow(of border: PoText.Border) {
        let inset = max(0, -border.insets.top, -border.insets.bottom)
        let shadow = border.shadow.map { abs($0.offset.height) + 4 * max(0, $0.blur) } ?? 0
        // Double borders have an outer stroke and antialiased edges.
        padding = max(padding, inset + 4 * abs(border.strokeWidth) + shadow + 1)
    }

    func draw(rows: Range<Int>, in context: CGContext) {
        for series in [blocks, inline] {
            for entry in series.overlapping(rows) {
                if Task.isCancelled { return }
                BorderRenderer.drawBorderRects(in: context, border: entry.border, rects: [entry.rect])
            }
        }
    }
}
