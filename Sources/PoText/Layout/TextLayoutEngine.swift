import CoreText
import UIKit

public struct TextLayoutEngine: Sendable {
    public init() {}

    public func measure(_ text: PoText, in container: TextContainer,
                        environment: TextEnvironment = .init()) -> CGSize {
        make(text, container, environment, measuring: true).size
    }

    public func layout(_ text: PoText, in container: TextContainer,
                       environment: TextEnvironment = .init()) -> TextLayout {
        make(text, container, environment, measuring: false)
    }

    // A cancelled worker discards its partial layout. Public synchronous queries
    // always return a complete result, even when the caller task was cancelled.
    func layoutForWorker(_ text: PoText, in container: TextContainer, environment: TextEnvironment) -> TextLayout {
        make(text, container, environment, measuring: false, cancellable: true)
    }

    private struct Row {
        let start: Int
        let slot: CGRect
        let style: PoText.ParagraphStyle
        var shape: ShapedLine

        var height: CGFloat {
            let multiple = style.lineHeightMultiple ?? 1
            return max(1, (shape.ascent + shape.descent) * (multiple > 0 ? multiple : 1))
        }
        var bottom: CGFloat { slot.minY + height }
    }

    private func make(_ text: PoText, _ container: TextContainer,
                      _ environment: TextEnvironment, measuring: Bool, cancellable: Bool = false) -> TextLayout {
        let inset = container.insets
        let width = min(container.width, 1_000_000) - inset.left - inset.right
        let limit = container.height - inset.bottom
        let source = text.typesettingString(environment)
        let string = source.string as NSString
        let typesetter = CTTypesetterCreateWithAttributedString(source)
        var rows = [Row]()
        var y = inset.top
        var cursor = 0
        var paragraph = PoText.ParagraphStyle()
        var newParagraph = true
        let maxLines = max(0, container.lineLimit ?? Int.max)

        while width > 0, width.isFinite, cursor < text.length, rows.count < maxLines, y < limit {
            if cancellable && Task.isCancelled { break }
            if newParagraph { paragraph = text.runs[text.runIndex(at: cursor)].style.paragraph }
            var row = Row(start: cursor, slot: CGRect(x: inset.left, y: y, width: width, height: 1),
                          style: paragraph, shape: shape(typesetter, cursor, width, string))
            if !container.exclusions.isEmpty {
                let band = CGRect(x: inset.left, y: y, width: width, height: row.height)
                guard let slot = freeSlot(band, container.exclusions) else {
                    guard let bottom = container.exclusions.filter({ $0.intersects(band) && $0.maxY > y })
                        .map(\.maxY).min() else { break }
                    y = bottom
                    continue
                }
                row = Row(start: cursor, slot: slot, style: paragraph, shape: shape(typesetter, cursor, slot.width, string))
            }
            guard row.shape.length > 0, row.bottom <= limit + 0.001 else { break }
            rows.append(row)
            // Core Text can force a single oversize cluster into a narrow slot.
            // Keep it as a truncation candidate, never publish an off-screen control.
            if row.shape.width > row.slot.width + 0.001 {
                if case .clip = container.truncation { rows.removeLast() }
                break
            }
            cursor += row.shape.length
            newParagraph = (CharacterSet.newlines as NSCharacterSet).characterIsMember(string.character(at: cursor - 1))
            y = row.bottom + max(0, paragraph.lineSpacing ?? 0)
            if newParagraph { y += max(0, paragraph.paragraphSpacing ?? 0) }
        }

        let truncated = cursor < text.length
        var replacement: Truncator.Result?
        var token = PoText()
        if truncated, case .clip = container.truncation {
            // Preserve the last visible line verbatim.
        } else if truncated && !(cancellable && Task.isCancelled) {
            while var last = rows.popLast() {
                let base = text.runs[text.runIndex(at: last.start)].style
                token = PoText(style: .init(font: base.typography.font, color: base.paint.foreground)) {
                    container.truncation.token
                }
                let result = Truncator(source: source, start: last.start, visibleEnd: last.start + last.shape.length,
                                       width: last.slot.width, displayStart: last.start)
                    .truncate(container.truncation, token: token.typesettingString(environment))
                last.shape = result.line
                guard last.bottom <= limit + 0.001 else { continue }
                if last.shape.length > 0 { rows.append(last); replacement = result }
                break
            }
        }

        var lines = [TextLine]()
        var segments = [TextIndexMap.Segment]()
        var usedWidth: CGFloat = 0
        var sourceEnd = 0
        for (index, row) in rows.enumerated() {
            if cancellable && Task.isCancelled { break }
            let shape = row.shape
            usedWidth = max(usedWidth, row.slot.minX + shape.width)
            guard !measuring else { continue }
            let isReplacement = replacement != nil && index == rows.count - 1
            if !isReplacement { sourceEnd = row.start + shape.length }
            let x = row.slot.minX + shape.offset(alignment: row.style.alignment ?? .natural, available: row.slot.width)
            let rect = CGRect(x: x, y: row.slot.minY, width: shape.width, height: row.height)
            let baseline = rect.midY + (shape.ascent - shape.descent) / 2
            let fragments = shape.fragments(rect: rect, baseline: baseline, start: row.start,
                                            string: isReplacement ? replacement!.string : string)
            lines.append(.init(rect: rect, baseline: baseline, displayRange: row.start..<(row.start + shape.length),
                               fragments: fragments))
        }
        if sourceEnd > 0 {
            segments.append(.init(display: 0..<sourceEnd, start: .init(origin: .source, offset: 0)))
        }
        if let replacement { segments += replacement.segments }
        func ceilPixel(_ value: CGFloat) -> CGFloat { ceil(value * environment.scale) / environment.scale }
        let size = rows.isEmpty ? .zero : CGSize(width: ceilPixel(usedWidth + inset.right),
                                                 height: ceilPixel((rows.last?.bottom ?? 0) + inset.bottom))
        return TextLayout(text: text, container: container, environment: environment, size: size,
                          lines: lines, indexMap: .init(segments: segments), isTruncated: truncated, token: token)
    }

    private func shape(_ typesetter: CTTypesetter, _ start: Int, _ width: CGFloat, _ string: NSString) -> ShapedLine {
        let count = CTTypesetterSuggestLineBreak(typesetter, start, width)
        let length = count > 0 ? count : string.rangeOfComposedCharacterSequence(at: start).length
        return ShapedLine(CTTypesetterCreateLine(typesetter, CFRange(location: start, length: length)))
    }

    private func freeSlot(_ band: CGRect, _ exclusions: [CGRect]) -> CGRect? {
        var cursor = band.minX
        var slots = [CGRect]()
        for rect in exclusions.filter({ $0.intersects(band) }).sorted(by: { $0.minX < $1.minX }) {
            if rect.minX > cursor {
                slots.append(CGRect(x: cursor, y: band.minY, width: rect.minX - cursor, height: band.height))
            }
            cursor = max(cursor, rect.maxX)
        }
        if cursor < band.maxX {
            slots.append(CGRect(x: cursor, y: band.minY, width: band.maxX - cursor, height: band.height))
        }
        return slots.max { $0.width < $1.width }
    }
}
