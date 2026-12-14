import UIKit
import CoreText

public struct TextContainer: Sendable {
    public enum Truncation: Sendable {
        case head(PoText = PoText("…"))
        case middle(PoText = PoText("…"))
        case tail(PoText = PoText("…"))
        case clip

        var token: PoText {
            switch self {
            case .head(let t), .middle(let t), .tail(let t): t
            case .clip: PoText()
            }
        }
    }

    public var width: CGFloat
    public var height: CGFloat
    public var lineLimit: Int?
    public var truncation: Truncation
    public var insets: UIEdgeInsets
    /// Rectangles in container coordinates. Each row uses the widest free interval.
    public var exclusions: [CGRect]

    public init(width: CGFloat, height: CGFloat = .infinity, lineLimit: Int? = nil,
                truncation: Truncation = .tail(), insets: UIEdgeInsets = .zero, exclusions: [CGRect] = []) {
        self.width = width
        self.height = height
        self.lineLimit = lineLimit
        self.truncation = truncation
        self.insets = insets
        self.exclusions = exclusions
    }
}

public struct TextEnvironment: Sendable {
    public let traits: UITraitCollection
    public let scale: CGFloat

    public init(traits: UITraitCollection = .current, scale: CGFloat? = nil) {
        self.traits = traits
        let value = scale ?? traits.displayScale
        self.scale = value.isFinite && value > 0 ? value : 1
    }
}

public struct TextPosition: Hashable, Sendable {
    public enum Origin: Hashable, Sendable { case source, token }
    public let origin: Origin
    public let offset: Int
}

public struct TextIndexMap: Sendable {
    public struct Segment: Sendable {
        public let display: Range<Int>
        public let start: TextPosition
    }
    public let segments: [Segment]

    public subscript(offset: Int) -> TextPosition? {
        guard let segment = segments.first(where: { $0.display.contains(offset) }) else { return nil }
        return .init(origin: segment.start.origin,
                     offset: segment.start.offset + offset - segment.display.lowerBound)
    }
}

public struct TextLine: Sendable {
    public let rect: CGRect
    public let baseline: CGFloat
    public let displayRange: Range<Int>
    let fragments: [GlyphFragment]
}

struct GlyphFragment: Sendable {
    let font: UIFont
    let glyphs: [CGGlyph]
    let positions: [CGPoint]
    let range: Range<Int>
    let rect: CGRect
    let clusters: [Cluster]

    struct Cluster: Sendable {
        let range: Range<Int>
        let rect: CGRect
    }
}

public struct AttachmentPlacement: Sendable {
    public let attachment: PoText.Attachment
    public let position: TextPosition
    public let rect: CGRect
}

public struct TextHit: Sendable {
    public let position: TextPosition
    public let action: PoText.Action?
    /// Full logical action range in the source or token, including hidden characters.
    public let range: Range<Int>
}

public struct TextLayout: Sendable {
    public let text: PoText
    public let container: TextContainer
    public let environment: TextEnvironment
    public let size: CGSize
    public let lines: [TextLine]
    public let indexMap: TextIndexMap
    public let isTruncated: Bool
    let token: PoText

    func content(_ origin: TextPosition.Origin) -> PoText { origin == .source ? text : token }

    func run(at offset: Int) -> PoText.Run? {
        guard let position = indexMap[offset] else { return nil }
        let value = content(position.origin)
        guard position.offset < value.length else { return nil }
        return value.runs[value.runIndex(at: position.offset)]
    }

    public var displayedString: String {
        indexMap.segments.map { segment in
            let value = content(segment.start.origin).string as NSString
            return value.substring(with: NSRange(location: segment.start.offset, length: segment.display.count))
        }.joined()
    }

    public var attachments: [AttachmentPlacement] {
        lines.flatMap { line in
            line.fragments.compactMap { fragment -> AttachmentPlacement? in
                guard let pos = indexMap[fragment.range.lowerBound],
                      let attachment = run(at: fragment.range.lowerBound)?.attachment else { return nil }
                return AttachmentPlacement(attachment: attachment, position: pos, rect: fragment.rect)
            }
        }
    }

    public func hitTest(_ point: CGPoint) -> TextHit? {
        guard point.x >= 0, point.x < container.width, point.y >= 0, point.y < container.height,
              let line = lines.first(where: { $0.rect.minY <= point.y && point.y < $0.rect.maxY }) else { return nil }
        for fragment in line.fragments where fragment.rect.contains(point) {
            guard let cluster = fragment.clusters.first(where: { $0.rect.contains(point) }),
                  let position = indexMap[cluster.range.lowerBound] else { continue }
            let value = content(position.origin)
            let index = value.runIndex(at: position.offset)
            let run = value.runs[index]
            var start = index, end = index
            if let action = run.action {
                while start > 0, value.runs[start - 1].action == action { start -= 1 }
                while end + 1 < value.runs.count, value.runs[end + 1].action == action { end += 1 }
            }
            return TextHit(position: position, action: run.action,
                           range: value.runs[start].range.lowerBound..<value.runs[end].range.upperBound)
        }
        return nil
    }

    /// Returns only visible clusters. A middle truncation can yield two disjoint rects.
    public func rects(for range: Range<Int>, in origin: TextPosition.Origin = .source) -> [CGRect] {
        var result = [CGRect]()
        for line in lines {
            var current = CGRect.null
            for fragment in line.fragments {
                for cluster in fragment.clusters {
                    guard let start = indexMap[cluster.range.lowerBound], start.origin == origin,
                          range.overlaps(start.offset..<(start.offset + cluster.range.count)) else { continue }
                    if !current.isNull && cluster.rect.minX > current.maxX + 0.01 {
                        result.append(current)
                        current = .null
                    }
                    current = current.union(cluster.rect)
                }
            }
            if !current.isNull { result.append(current) }
        }
        return result
    }

    /// Reuse glyphs only with identical shaping inputs and run boundaries.
    func restyled(_ value: PoText, environment: TextEnvironment) -> TextLayout {
        var newToken = token
        if let start = lines.last?.displayRange.lowerBound, !token.runs.isEmpty {
            let base = value.runs[value.runIndex(at: start)].style
            newToken = PoText(style: .init(font: base.typography.font, color: base.paint.foreground)) {
                container.truncation.token
            }
        }
        return TextLayout(text: value, container: container, environment: environment, size: size,
                          lines: lines, indexMap: indexMap, isTruncated: isTruncated, token: newToken)
    }
}
