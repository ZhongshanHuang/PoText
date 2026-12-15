import Testing
import UIKit
@testable import PoText

@Suite struct BoundedLayoutTests {
    let engine = TextLayoutEngine.textKit1
    let environment = TextEnvironment(scale: 2)

    private func checkAgainstFullInput(_ text: PoText, in container: TextContainer, using engine: TextLayoutEngine = .textKit1) {
        // An exclusion completely outside the column keeps every line's width
        // unchanged and makes the backend retain the full native input.
        var full = container
        full.exclusions = [CGRect(x: -100, y: -100, width: 1, height: 1)]
        let expected = engine.layout(text, in: full, environment: environment)
        let actual = engine.layout(text, in: container, environment: environment)
        #expect(actual.isTruncated == expected.isTruncated)
        #expect(actual.size == expected.size)
        #expect(actual.lines.map(\.rect) == expected.lines.map(\.rect))
        #expect(actual.lines.map(\.displayRange) == expected.lines.map(\.displayRange))
        #expect(actual.displayedString == expected.displayedString)
        #expect(actual.attachments.map(\.rect) == expected.attachments.map(\.rect))
        #expect(actual.size == engine.measure(text, in: container, environment: environment))
        #expect(actual.indexMap.segments.map(\.start) == expected.indexMap.segments.map(\.start))
    }

    @Test(arguments: ["Long paragraphs wrap at word boundaries. ", "中文排版测试行高和字形位置", "ABC مرحبا 👩🏽‍💻 e\u{301}\r\n"])
    func boundedTextMatchesFullInput(_ sample: String) throws {
        let text = PoText {
            PoText(String(repeating: sample, count: 160)).lineSpacing(3)
            PoText("END").onTap {}
        }
        let marker = PoText("more").font(.bold(size: 19)).onTap {}
        let c = TextContainer(width: 160, height: 200, insets: .init(top: 3, left: 5, bottom: 7, right: 4))
        let source = text.typesettingString(environment, using: TextKit1Typesetter.self)
        let prefix = try #require(TextKit1Typesetter.prefixLength(for: source, in: c))
        #expect(prefix < source.length)
        for mode in [TextContainer.Truncation.tail(marker), .head(marker), .middle(marker), .clip] {
            var container = c
            container.truncation = mode
            checkAgainstFullInput(text, in: container)
            container.lineLimit = 2
            container.height = .infinity
            checkAgainstFullInput(text, in: container)
            container.lineLimit = 1
            checkAgainstFullInput(text, in: container, using: .coreText)
            checkAgainstFullInput(text, in: container)
        }
        let layout = engine.layout(text, in: .init(width: 170, lineLimit: 1, truncation: .middle(marker)))
        let end = try #require(layout.rects(for: (text.length - 3)..<text.length).first)
        #expect(layout.hitTest(.init(x: end.midX, y: end.midY))?.action == text.runs.last?.action)
    }

    @Test(arguments: [TextLayoutEngine.coreText, .textKit1])
    func middleTruncationRetainsAttachmentOrigins(engine: TextLayoutEngine) throws {
        let text = PoText {
            String(repeating: "Widget description ", count: 160)
            PoText.attachment(size: CGSize(width: 30, height: 20)) { UIView() }.onTap {}
        }
        let marker = PoText.attachment(size: CGSize(width: 26, height: 20)) { UIView() }.onTap {}
        let container = TextContainer(width: 200, lineLimit: 1, truncation: .middle(marker))
        checkAgainstFullInput(text, in: container, using: engine)
        let layout = engine.layout(text, in: container, environment: environment)
        let items = layout.attachments
        #expect(items.map(\.position) == [
            TextPosition(origin: .token, offset: 0),
            TextPosition(origin: .source, offset: text.length - 1)
        ])
        for item in items {
            let hit = try #require(layout.hitTest(.init(x: item.rect.midX, y: item.rect.midY)))
            #expect(hit.position == item.position)
            #expect(hit.action == (item.position.origin == .token ? marker.runs.first?.action : text.runs.last?.action))
        }
    }

    @Test func compressedRowsRetryWithFullSource() throws {
        let text = PoText(String(repeating: "i i i i ", count: 500))
            .updatingStyle { $0.paragraph.lineHeightMultiple = 0.25 }
        let container = TextContainer(width: 200, height: 120)
        let source = text.typesettingString(environment, using: TextKit1Typesetter.self)
        let prefix = try #require(TextKit1Typesetter.prefixLength(for: source, in: container))
        let layout = engine.layout(text, in: container)
        #expect(layout.displayedString.utf16.count > prefix)
        checkAgainstFullInput(text, in: container)
    }

    @Test func complexParagraphKeepsEntireContext() {
        let text = PoText(String(repeating: "مرحبا 👨‍👩‍👧 中文 e\u{301} ", count: 120))
        let container = TextContainer(width: 190, lineLimit: 3)
        let source = text.typesettingString(environment, using: TextKit1Typesetter.self)
        #expect(TextKit1Typesetter.prefixLength(for: source, in: container) == nil)
        checkAgainstFullInput(text, in: container)
    }
}
