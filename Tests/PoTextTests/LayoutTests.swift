import Testing
import UIKit
@testable import PoText

@Suite struct LayoutTests {
    let engine = TextLayoutEngine()

    @Test func builderPreservesLocalValuesAndOnlyMergesCompatibleRuns() {
        let base = PoText("A").foregroundColor(.red).action("tap")
        let optional: String? = nil
        let text = PoText(style: .init(font: .bold(size: 22), color: .blue)) {
            base
            optional
            for _ in 0..<2 { "B" }
            if true { "👩🏽‍💻" }
        }
        #expect(text.string == "ABB👩🏽‍💻")
        #expect(text.runs.count == 2)
        #expect(text.length == text.string.utf16.count)
        #expect(text.runs[0].style.paint.foreground == .red)
        #expect(text.runs[1].style.paint.foreground == .blue)
        #expect(text.runs[1].action == nil)
        #expect(base.runs[0].style.typography.font == nil)
    }

    @Test func bridgeCopiesParagraphAndIgnoresUnknownReferences() {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 8
        let source = NSMutableAttributedString(string: "Hello", attributes: [
            .paragraphStyle: p, .init("unsafe"): NSMutableString(string: "mutable"), .kern: 2.0
        ])
        let value = PoText(source)
        p.lineSpacing = 24
        source.mutableString.setString("World")
        #expect(value.string == "Hello")
        #expect(value.runs.first?.style.paragraph.lineSpacing == 8)
        #expect(value.runs.first?.style.typography.kern == 2)
        #expect(value.nsAttributedString.attribute(.init("unsafe"), at: 0, effectiveRange: nil) == nil)
        let link = PoText("Read").font(.body).action("read")
        #expect(PoText(link.nsAttributedString).runs == link.runs)
    }

    @Test func suffixAndTokenUseDifferentDomains() throws {
        let text = PoText {
            "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
            PoText("END").action("end")
        }
        let token = PoText("…").action("more")
        for mode in [TextContainer.Truncation.middle(token), .head(token)] {
            let layout = engine.layout(text, in: .init(width: 128, lineLimit: 1, truncation: mode))
            #expect(layout.isTruncated)
            #expect(layout.text.string == text.string)
            let suffix = try #require(layout.rects(for: 26..<29).first)
            let hit = try #require(layout.hitTest(.init(x: suffix.midX, y: suffix.midY)))
            #expect(hit.action == "end")
            #expect(hit.range == 26..<29)
            #expect(hit.position.origin == .source)
            let rect = try #require(layout.rects(for: 0..<1, in: .token).first)
            let more = try #require(layout.hitTest(.init(x: rect.midX, y: rect.midY)))
            #expect(more.action == "more")
            #expect(more.position.origin == .token)
            #expect(layout.rects(for: 12..<14).isEmpty)
        }
    }

    @Test func graphemeBoundariesAndMeasurement() {
        let text = PoText(String(repeating: "中文🇨🇳e\u{301}👨‍👩‍👦♥️אבג", count: 12))
        let boundaries = Set(text.string.indices.map { $0.utf16Offset(in: text.string) } + [text.length])
        for width in stride(from: 4, to: 202, by: 11) {
            for mode in [TextContainer.Truncation.head(), .middle(), .tail()] {
                let container = TextContainer(width: CGFloat(width), lineLimit: 2, truncation: mode)
                let layout = engine.layout(text, in: container)
                #expect(layout.size == engine.measure(text, in: container))
                for segment in layout.indexMap.segments where segment.start.origin == .source {
                    #expect(boundaries.contains(segment.start.offset))
                    #expect(boundaries.contains(segment.start.offset + segment.display.count))
                }
            }
        }
    }

    @Test func repeatedAttachmentPlacement() throws {
        let item = PoText.attachment(id: "switch", size: CGSize(width: 52, height: 32))
        let layout = engine.layout(PoText { "A"; item; item; "Z" }, in: .init(width: 210))
        let a = try #require(layout.attachments.first)
        let b = try #require(layout.attachments.last)
        #expect(layout.attachments.count == 2)
        #expect(a.rect.width == 52)
        #expect(a.rect.height == 32)
        #expect(a.rect.maxX <= b.rect.minX)
        #expect(a.position != b.position)
    }

    @Test func RTLHitTesting() throws {
        let text = PoText("مرحبا بالعالم").action("rtl")
        let layout = engine.layout(text, in: .init(width: 240))
        let rect = try #require(layout.rects(for: 0..<1).first)
        #expect(rect.midX > 200)
        #expect(layout.hitTest(CGPoint(x: rect.midX, y: rect.midY))?.position.offset == 0)
        #expect(layout.hitTest(CGPoint(x: 1, y: rect.midY)) == nil)
    }

    @Test func oversizeAttachmentDoesNotEscapeContainer() {
        let control = PoText.attachment(id: "control", size: CGSize(width: 100, height: 24))
        for mode in [TextContainer.Truncation.clip, .tail(), .middle(), .head()] {
            let layout = engine.layout(control, in: .init(width: 40, truncation: mode))
            #expect(layout.isTruncated)
            #expect(layout.attachments.isEmpty)
            #expect(layout.size.width <= 40)
        }
    }

    @Test func wideTokenClipsOnlyAtCharacterBoundaries() {
        let text = PoText("ABCDEFGH")
        let token = PoText("👨‍👩‍👦more").action("expand")
        let layout = engine.layout(text, in: .init(width: 30, lineLimit: 1, truncation: .tail(token)))
        #expect(layout.displayedString == "👨‍👩‍👦")
        #expect(layout.indexMap.segments.allSatisfy { $0.start.origin == .token })
    }

    @Test func lineBreaksInsetsAndExclusions() throws {
        let text = PoText("first\nsecond").lineSpacing(8)
        let container = TextContainer(width: 150, insets: .init(top: 2, left: 5, bottom: 5, right: 2),
                                      exclusions: [CGRect(x: 0, y: 0, width: 42, height: 15)])
        let layout = engine.layout(text, in: container)
        let first = try #require(layout.lines.first)
        let last = try #require(layout.lines.last)
        #expect(layout.lines.count == 2)
        #expect(first.rect.minX == 42)
        #expect(last.rect.minX == 5)
        #expect(last.rect.minY >= first.rect.maxY + 7.99)
        #expect(layout.hitTest(.init(x: 39, y: first.rect.midY)) == nil)
        #expect(layout.displayedString == text.string)
        #expect(engine.measure(text, in: container) == layout.size)
    }

    @Test func dynamicFontResolvesAtLayoutTime() {
        let text = PoText("Read").font(.body)
        let container = TextContainer(width: 300)
        let small = TextEnvironment(traits: .init(preferredContentSizeCategory: .small))
        let large = TextEnvironment(traits: .init(preferredContentSizeCategory: .accessibilityExtraLarge))
        #expect(engine.measure(text, in: container, environment: small).height <
                engine.measure(text, in: container, environment: large).height)
    }

    @Test func tokenMayForceAnEarlierBreak() {
        let text = PoText(String(repeating: "0123456789", count: 10)).font(.system(size: 14))
        let token = PoText("more").font(.bold(size: 26))
        let c = TextContainer(width: 145, height: 39, truncation: .tail(token))
        let layout = engine.layout(text, in: c)
        #expect(layout.lines.count == 1)
        #expect(layout.size.height <= c.height)
        #expect(layout.displayedString.hasSuffix("more"))
        #expect(layout.size == engine.measure(text, in: c))
    }
}
