import CoreText
import UIKit

/// The delegate owns only scalar metrics. Its lifetime ends with the local typesetter.
private final class Metrics {
    let width: CGFloat
    let ascent: CGFloat
    let descent: CGFloat

    init(_ attachment: PoText.Attachment, font: UIFont) {
        width = attachment.size.width
        let height = attachment.size.height
        let top: CGFloat
        switch attachment.alignment {
        case .top: top = font.ascender
        case .center: top = (height + font.ascender + font.descender) / 2
        case .bottom: top = height + font.descender
        }
        ascent = max(0, min(height, top))
        descent = height - ascent
    }

    func delegate() -> CTRunDelegate {
        var callbacks = CTRunDelegateCallbacks(
            version: kCTRunDelegateCurrentVersion,
            dealloc: { Unmanaged<Metrics>.fromOpaque($0).release() },
            getAscent: { Unmanaged<Metrics>.fromOpaque($0).takeUnretainedValue().ascent },
            getDescent: { Unmanaged<Metrics>.fromOpaque($0).takeUnretainedValue().descent },
            getWidth: { Unmanaged<Metrics>.fromOpaque($0).takeUnretainedValue().width })
        return CTRunDelegateCreate(&callbacks, Unmanaged.passRetained(self).toOpaque())!
    }
}

extension PoText {
    func typesettingString(_ environment: TextEnvironment) -> NSAttributedString {
        let result = NSMutableAttributedString(string: string)
        for (index, run) in runs.enumerated() {
            let type = run.style.typography
            let font = (type.font ?? .system(size: 17)).resolve(in: environment.traits)
            // Keep paint and action boundaries even when adjacent fonts match.
            var attrs: [NSAttributedString.Key: Any] = [.font: font, .init("PoText.Run"): index]
            attrs[.kern] = type.kern
            attrs[.baselineOffset] = type.baselineOffset
            if let direction = run.style.paragraph.writingDirection {
                let p = NSMutableParagraphStyle()
                p.baseWritingDirection = direction
                attrs[.paragraphStyle] = p
            }
            if let attachment = run.attachment {
                attrs[.init(kCTRunDelegateAttributeName as String)] = Metrics(attachment, font: font).delegate()
            }
            result.setAttributes(attrs, range: NSRange(run.range))
        }
        return result
    }
}

struct ShapedLine {
    let line: CTLine
    let width: CGFloat
    let ascent: CGFloat
    let descent: CGFloat
    let length: Int
    let base: Int

    init(_ line: CTLine) {
        self.line = line
        var a: CGFloat = 0, d: CGFloat = 0
        let total = CTLineGetTypographicBounds(line, &a, &d, nil)
        width = max(0, total - CTLineGetTrailingWhitespaceWidth(line))
        ascent = a
        descent = d
        let range = CTLineGetStringRange(line)
        length = range.length
        base = range.location
    }

    func offset(alignment: NSTextAlignment, available: CGFloat) -> CGFloat {
        let extra = max(0, available - width)
        switch alignment {
        case .center: return extra / 2
        case .right: return extra
        case .natural:
            let runs = CTLineGetGlyphRuns(line) as! [CTRun]
            let first = runs.min { CTRunGetStringRange($0).location < CTRunGetStringRange($1).location }
            return first.map { CTRunGetStatus($0).contains(.rightToLeft) } == true ? extra : 0
        default: return 0
        }
    }

    /// Copy glyphs instead of publishing CTLine/CTRun across isolation boundaries.
    func fragments(rect: CGRect, baseline: CGFloat, start: Int, string: NSString) -> [GlyphFragment] {
        let delta = start - base
        return (CTLineGetGlyphRuns(line) as! [CTRun]).compactMap { run in
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { return nil }
            let all = CFRange(location: 0, length: 0)
            let attrs = CTRunGetAttributes(run) as NSDictionary
            let font = attrs[kCTFontAttributeName] as! UIFont
            let range = CTRunGetStringRange(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            var advances = [CGSize](repeating: .zero, count: count)
            var indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, all, &glyphs)
            CTRunGetPositions(run, all, &positions)
            CTRunGetAdvances(run, all, &advances)
            CTRunGetStringIndices(run, all, &indices)
            var bounds = CGRect.null
            var clusters: [GlyphFragment.Cluster] = []
            let isAttachment = attrs[kCTRunDelegateAttributeName] != nil
            var ascent: CGFloat = 0, descent: CGFloat = 0
            CTRunGetTypographicBounds(run, all, &ascent, &descent, nil)
            let y = isAttachment ? baseline - ascent : rect.minY
            let h = isAttachment ? ascent + descent : rect.height
            let end = range.location + range.length
            let rtl = CTRunGetStatus(run).contains(.rightToLeft)
            for i in 0..<count {
                let box = CGRect(x: rect.minX + positions[i].x, y: y, width: advances[i].width, height: h)
                bounds = bounds.union(box)
                let index = indices[i]
                guard index >= 0, index < string.length else { continue }
                let composed = string.rangeOfComposedCharacterSequence(at: index)
                let next = rtl ? i - 1 : i + 1
                let upper = max(composed.upperBound, indices.indices.contains(next) ? indices[next] : end)
                let logical = (composed.location + delta)..<(upper + delta)
                if let last = clusters.last, last.range.lowerBound == logical.lowerBound {
                    clusters[clusters.count - 1] = .init(range: logical.lowerBound..<max(logical.upperBound, last.range.upperBound),
                                                        rect: last.rect.union(box))
                } else {
                    clusters.append(.init(range: logical, rect: box))
                }
            }
            return GlyphFragment(font: font, glyphs: glyphs, positions: positions,
                                 range: (range.location + delta)..<(end + delta), rect: bounds, clusters: clusters)
        }
    }
}
