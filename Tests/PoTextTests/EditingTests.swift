import Testing
import UIKit
@testable import PoText

struct EditingTests {
    @Test func crossRunMatchesPreserveMetadata() throws {
        let source = PoText {
            PoText("aS").font(.headline)
            PoText("wift Swift").foregroundColor(.red)
        }.onTap {}.highlightStyle(.background(.blue))
        let result = source.matching("Swift") { $0.underline() }
        #expect(result.string == source.string)
        #expect(result.runs.map(\.utf16Range) == [0..<1, 1..<2, 2..<6, 6..<7, 7..<12])
        #expect(result.runs.allSatisfy { $0.action == source.runs[0].action && $0.highlightStyle != nil })
        #expect(result.runs[1].style.typography.font == .headline)
        #expect(result.runs[2].style.paint.foreground == .red)
        #expect(source.runs.allSatisfy { $0.style.paint.underline == nil })
        let range = try #require(source.string.range(of: "Swift"))
        #expect(source.subtext(in: range).runs.map(\.utf16Range) == [0..<1, 1..<5])
        #expect(source.applying(in: range) { $0 }.runs == source.runs)
    }

    @Test func editsAreCharacterSafe() {
        let original = PoText("👩🏽‍💻e\u{301}😃")
        for range in [-1..<1, 0..<1, 1..<2, 0..<(original.utf16Count - 3), 0..<100] {
            #expect(original.subtext(in: range).string.isEmpty)
            #expect(original.applying(in: range) { _ in PoText("X") }.string == original.string)
        }
        #expect(original.replacing(in: 0..<0) { "X" }.string == "X" + original.string)
        #expect(original.replacing("") { "X" }.string == original.string)
        #expect(original.replacing("👩") { "X" }.string == original.string)
        #expect(original.replacing("é") { "X" }.string == "👩🏽‍💻X😃")
        #expect(PoText("aaa").replacing("aa") { "b" }.string == "ba")
        #expect(PoText("👩🏽‍💻👩").replacing("👩") { "X" }.string == "👩🏽‍💻X")
        if #available(iOS 16.0, *) {
            #expect(original.replacing(/a*/) { "X" }.string == original.string)
        }
    }

    @available(iOS 16.0, *)
    @Test func replacementsUseOriginalOffsets() {
        let text = PoText("🙂 @ab @cd").matching(/@\w+/) { $0.onTap {} }
        #expect(text.runs.filter { $0.action != nil }.count == 2)
        let result = text.replacing(/@\w+/) {
            PoText.attachment(.init(.placeholder, size: CGSize(width: 20, height: 20)))
        }
        #expect(result.string == "🙂 \u{fffc} \u{fffc}")
        #expect(result.subtext(in: 3..<6).runs.filter { $0.attachment != nil }.count == 2)
        #expect(result.replacing(" ") { "" }.runs.map(\.utf16Range) == [0..<2, 2..<3, 3..<4])
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func paragraphLayout(_ engine: PoText.LayoutEngine) throws {
        let text = PoText("一二三四五六七八九十\n新段").font(.system(size: 16))
            .lineHeight(30).firstLineHeadIndent(20).headIndent(8).tailIndent(-12)
            .lineSpacing(2).paragraphSpacing(6)
        let layout = engine.layout(text, in: .init(width: 100))
        #expect(layout.lines.count >= 3)
        #expect(layout.lines.allSatisfy { $0.rect.height == 30 && $0.rect.maxX <= 88.01 })
        #expect(layout.lines.first?.rect.minX == 20)
        #expect(layout.lines[1].rect.minX == 8)
        #expect(layout.lines.last?.rect.minX == 20)
        #expect(layout.size.height == CGFloat(layout.lines.count * 32 + 4))
        #expect(engine.measure(text, in: .init(width: 100)) == layout.size)
        #expect(engine.layout(PoText(text.nsAttributedString), in: .init(width: 100)).size == layout.size)
        var pages = [PoText.Page]()
        text.enumeratePages(in: CGSize(width: 100, height: 30), engine: engine) {
            pages.append($0)
            return true
        }
        #expect(pages.map(\.utf16Range) == layout.lines.map(\.displayRange))
        #expect(pages.map { text.subtext(in: $0.utf16Range).string }.joined() == text.string)
        let capped = PoText("abc").firstLineHeadIndent(8).tailIndent(80)
        let cappedSize = capped.sizeThatFits(width: .infinity, engine: engine)
        #expect(cappedSize.width <= 80)
        #expect(cappedSize == capped.sizeThatFits(width: 320, engine: engine))
        let mixed = PoText {
            PoText("a").font(.system(size: 12))
            PoText("B").font(.system(size: 26))
            PoText.attachment(.init(.placeholder, size: CGSize(width: 15, height: 16)))
        }.lineHeightMultiple(2).maximumLineHeight(38)
        let line = engine.layout(mixed, in: .init(width: 120))
        #expect(line.lines.first?.rect.height == 38)
        #expect(line.attachments.first?.rect.height == 16)
        #expect(mixed.minimumLineHeight(48).sizeThatFits(width: 120, engine: engine).height == 48)
    }
}

@MainActor @Suite struct PresentationTests {
    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func fittingAndReset(_ engine: PoText.LayoutEngine) throws {
        let label = PoLabel("12345678", engine: engine).font(.system(size: 30))
        label.frame = CGRect(x: 0, y: 0, width: 102, height: 60)
        label.displaysAsynchronously = false
        label.adjustsFontSizeToFitWidth = true
        let measured = label.sizeThatFits(label.bounds.size)
        label.layoutIfNeeded()
        #expect(!label.isTruncated)
        #expect(label.displayedString == label.text.string)
        #expect(label.displayedLayout?.size == measured)
        #expect(label.displayedLayout?.text.runs.first?.style.typography.font != label.font)
        label.minimumScaleFactor = 0.95
        label.layoutIfNeeded()
        #expect(label.isTruncated)
        label.bounds.size.width = 300
        label.layoutIfNeeded()
        #expect(label.displayedLayout?.text.runs.first?.style.typography.font == label.font)
    }

    @Test func onlyCommittedSnapshotsNotify() async throws {
        let label = PoLabel("old")
        label.frame = CGRect(x: 0, y: 0, width: 120, height: 80)
        var displays = [String]()
        label.onDisplay = { [weak label] layout in
            #expect(label?.displayedString == layout.displayedString)
            displays.append(layout.displayedString)
        }
        label.layoutIfNeeded()
        label.text = PoText("latest")
        label.layoutIfNeeded()
        for _ in 0..<200 where displays.isEmpty {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        label.text = PoText()
        #expect(displays == ["latest"])
        #expect(label.numberOfVisibleLines == 0)
    }

    @Test func expansionWithoutCollapseShowsOnlySource() throws {
        let label = PoLabel("First line\nSecond line")
        label.frame = CGRect(x: 0, y: 0, width: 200, height: 100)
        label.displaysAsynchronously = false
        label.expansion = .init(expand: PoText("more"))
        label.layoutIfNeeded()
        let action = try #require(label.accessibilityCustomActions?.first)
        let handler = try #require(action.actionHandler)
        #expect(handler(action))
        label.layoutIfNeeded()
        #expect(label.isExpanded && !label.isTruncated)
        #expect(label.displayedString == label.text.string)
        #expect(label.accessibilityCustomActions == nil)
        label.isExpanded = false
        label.layoutIfNeeded()
        #expect(label.displayedString.hasSuffix("more"))
    }

    @Test func togglingDoesNotMutateSource() throws {
        let source = PoText(String(repeating: "word ", count: 8))
        let label = PoLabel(source)
        label.frame = CGRect(x: 0, y: 0, width: 128, height: 300)
        label.displaysAsynchronously = false
        label.expansion = .init(expand: PoText("more"), collapse: PoText("less"))
        var displays = [String]()
        label.onDisplay = { displays.append($0.displayedString) }
        label.layoutIfNeeded()
        #expect(label.isTruncated && label.displayedString.hasSuffix("more"))
        #expect(label.numberOfVisibleLines == 1)
        func activate() throws {
            let action = try #require(label.accessibilityCustomActions?.first)
            let handler = try #require(action.actionHandler)
            #expect(handler(action))
            label.layoutIfNeeded()
        }
        try activate()
        #expect(label.isExpanded && label.numberOfVisibleLines > 1)
        #expect(label.displayedString == source.string + "less")
        #expect(label.text.string == source.string && label.lineLimit == 1)
        try activate()
        #expect(!label.isExpanded && label.isTruncated)
        #expect(displays.count == 3)
        label.text = PoText("short")
        label.layoutIfNeeded()
        #expect(label.displayedString == "short")
    }
}

@MainActor @Suite struct SelectionTests {
    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func selectDragReuse(_ engine: PoText.LayoutEngine) throws {
        let label = PoLabel("Hello 👩🏽‍💻 world", engine: engine)
        label.frame = CGRect(x: 0, y: 0, width: 240, height: 80)
        label.displaysAsynchronously = false
        label.isSelectable = true
        label.layoutIfNeeded()
        let snapshot = try #require(label.snapshot)
        func point(_ offset: Int) throws -> CGPoint {
            let rect = try #require(snapshot.layout.rects(forUTF16Range: offset..<(offset + 1)).first)
            return CGPoint(x: rect.midX, y: snapshot.origin.y + rect.midY)
        }
        let controller = try #require(label.selection)
        controller.begin(at: try point(2))
        #expect(label.selectedText?.string == "Hello")
        #expect(controller.canSelectAll)
        if #unavailable(iOS 16.0) {
            #expect(label.canBecomeFirstResponder)
        }
        controller.moveHandle(start: false, to: try point(6))
        #expect(label.selectedText?.string == "Hello 👩🏽‍💻")
        controller.moveHandle(start: true, to: try point(6))
        #expect(label.selectedText?.string == "👩🏽‍💻")
        controller.selectAll()
        #expect(label.selectedText?.string == label.text.string)
        #expect(!controller.canSelectAll)
        label.text = PoText("New")
        #expect(label.selectedRange == nil)
        #expect(!label.canBecomeFirstResponder)
        label.isSelectable = false
        #expect(label.selection == nil)
        #expect(label.gestureRecognizers?.isEmpty != false)
    }

    @Test func copyFullSourceAndRespectExplicitActions() throws {
        let label = PoLabel("one two three four five six")
        label.frame = CGRect(x: 0, y: 0, width: 100, height: 50)
        label.displaysAsynchronously = false
        label.isCopyable = true
        label.layoutIfNeeded()
        #expect(label.isTruncated)
        let point = CGPoint(x: 5, y: 25)
        label.selection?.begin(at: point)
        #expect(label.selectedText?.string == label.text.string)
        label.text = label.text.onLongPress {}
        label.layoutIfNeeded()
        label.selection?.begin(at: point)
        #expect(label.selectedText == nil)
    }
}
