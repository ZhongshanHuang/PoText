import UIKit

/// Each fill has its own spans. All bounds stay in layout coordinates, including
/// when a tile or a pressed patch draws only part of the text.
struct GradientPlan: Sendable {
    enum Channel: CaseIterable, Sendable {
        case foreground, background, stroke

        func fill(in paint: PoText.Paint) -> PoText.Fill? {
            switch self {
            case .foreground: paint.foregroundStyle
            case .background: paint.backgroundStyle
            case .stroke: (paint.strokeWidth ?? 0) == 0 ? nil : paint.strokeStyle
            }
        }
    }

    private struct Key: Hashable, Sendable {
        let offset: Int
        let channel: Channel
    }

    // Index zero is shared by every fill whose scope is the entire text.
    private var regions = [CGRect.null]
    private var indices = [Key: Int]()

    subscript(offset: Int, channel: Channel = .foreground) -> CGRect? {
        indices[Key(offset: offset, channel: channel)].map { regions[$0] }
    }

    init(_ layout: PoText.Layout) {
        var active = [Channel: (fill: PoText.Fill, index: Int)]()
        var previousEnd: PoText.Position?
        var displayEnd = 0
        for line in layout.lines {
            if Task.isCancelled { return }
            regions[0] = regions[0].union(line.rect)
            for channel in Channel.allCases where active[channel]?.fill.scope == .line {
                active[channel] = nil
            }
            // Visual order may differ from the logical order of a bidirectional span.
            for fragment in line.fragments.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
                let offset = fragment.range.lowerBound
                guard let position = layout.indexMap[offset],
                      let run = layout.run(at: offset), run.attachment == nil else {
                    active.removeAll(keepingCapacity: true)
                    continue
                }
                if let end = previousEnd {
                    if end.origin != position.origin || end.offset > position.offset ||
                        position.offset - end.offset != offset - displayEnd {
                        // Truncation can skip source text and insert a separate token.
                        active.removeAll(keepingCapacity: true)
                    } else if end.offset < position.offset {
                        // Some backends omit line breaks from the glyph array.
                        let content = layout.content(position.origin)
                        let first = content.runIndex(at: end.offset)
                        let last = content.runIndex(at: position.offset)
                        for channel in Channel.allCases {
                            guard let previous = active[channel] else { continue }
                            if content.runs[first...last].contains(where: {
                                $0.attachment != nil || channel.fill(in: $0.style.paint) != previous.fill
                            }) { active[channel] = nil }
                        }
                    }
                }
                displayEnd = fragment.range.upperBound
                previousEnd = .init(origin: position.origin, offset: position.offset + fragment.range.count)
                // TextKit can extend the newline's selection rect to the container edge.
                let rect = fragment.rect.intersection(line.rect)
                for channel in Channel.allCases {
                    guard let fill = channel.fill(in: run.style.paint), let scope = fill.scope else {
                        active[channel] = nil
                        continue
                    }
                    let index: Int
                    if scope == .text {
                        index = 0
                    } else if let previous = active[channel], previous.fill == fill {
                        index = previous.index
                    } else {
                        index = regions.count
                        regions.append(.null)
                    }
                    if index != 0, !rect.isEmpty { regions[index] = regions[index].union(rect) }
                    indices[Key(offset: offset, channel: channel)] = index
                    active[channel] = (fill, index)
                }
            }
        }
    }
}
