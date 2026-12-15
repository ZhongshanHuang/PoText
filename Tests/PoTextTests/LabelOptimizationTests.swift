import Testing
import UIKit
@testable import PoText

@MainActor @Suite struct LabelOptimizationTests {
    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func persistentDefaultsPreserveLocalValues(engine: PoText.LayoutEngine) async throws {
        let label = PoLabel("old", engine: engine).font(.system(size: 28)).foregroundColor(.red).alignment(.right)
        label.frame = CGRect(x: 0, y: 0, width: 250, height: 100)
        label.displaysAsynchronously = false
        let text = PoText {
            "New"
            PoText(" local").foregroundColor(.blue).font(.system(size: 12))
        }
        let env = PoText.Environment(traits: label.traitCollection)
        let precomputed = try await text.layout(width: 250, lineLimit: 1, engine: engine, environment: env)
        label.display(precomputed)
        label.layoutIfNeeded()
        let layout = try #require(label.displayedLayout)
        #expect(label.text.runs == text.runs)
        #expect(layout.text.runs[0].style == label.defaultStyle)
        #expect(layout.text.runs[1].style.paint.foreground == .blue)
        #expect(layout.text.runs[1].style.typography.font == .system(size: 12))
        #expect(layout.size.height > precomputed.size.height)
        #expect(layout.size == label.sizeThatFits(label.bounds.size))
        #expect((layout.lines.first?.rect.minX ?? 0) > 100)
        label.text = PoText("reuse")
        label.layoutIfNeeded()
        #expect(label.displayedLayout?.text.runs.first?.style == label.defaultStyle)
        label.defaultStyle.paint.foreground = .green
        label.layoutIfNeeded()
        #expect(label.displayedLayout?.text.runs.first?.style.paint.foreground == .green)
        label.defaultStyle = .init()
        label.layoutIfNeeded()
        #expect(label.displayedLayout?.text.runs == label.text.runs)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func fittedLayoutsReuseGlyphsAndRefreshActions(engine: PoText.LayoutEngine) throws {
        let source = PoText("12345678901234567890").font(.system(size: 24))
        let label = PoLabel(source, engine: engine)
        label.frame = CGRect(x: 0, y: 0, width: 185, height: 48)
        label.displaysAsynchronously = false
        label.adjustsFontSizeToFitWidth = true
        let measured = label.sizeThatFits(label.bounds.size)
        label.layoutIfNeeded()
        let first = try #require(label.snapshot)
        #expect(first.fit != .original && first.layout.size == measured)

        // A proposal for a different width must leave the displayed fit intact.
        _ = label.sizeThatFits(CGSize(width: 640, height: 80))
        var tapped = false
        label.text = source.foregroundColor(.red).onTap { tapped = true }
        label.bounds.size.height = 80
        label.layoutIfNeeded()
        let next = try #require(label.snapshot)
        #expect(first.fit == next.fit)
        #expect(next.layout.container.height == 80)
        #expect(next.layout.text.runs.first?.style.paint.foreground == .red)
        let shared = first.layout.lines.withUnsafeBufferPointer { original in
            next.layout.lines.withUnsafeBufferPointer { $0.baseAddress == original.baseAddress }
        }
        #expect(shared)
        let point = CGPoint(x: 5, y: 40)
        #expect(label.interaction.begin(point, label: label, snapshot: next))
        label.interaction.end()
        #expect(tapped)
        label.bounds.size.width = 640
        label.layoutIfNeeded()
        #expect(label.snapshot?.fit == .original)
        #expect(label.displayedLayout?.text.runs.first?.style.typography.font == .system(size: 24))
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func expansionReusesFitAcrossPaintChanges(engine: PoText.LayoutEngine) throws {
        let label = PoLabel("Line one\nLine two", engine: engine)
        label.displaysAsynchronously = false
        label.frame = CGRect(x: 0, y: 0, width: 180, height: 100)
        label.expansion = .init(expand: PoText("More"), collapse: PoText("Less"))
        label.isExpanded = true
        let measured = label.sizeThatFits(label.bounds.size)
        label.layoutIfNeeded()
        #expect(label.snapshot?.fit == .expanded)
        #expect(label.displayedLayout?.size == measured)
        label.textColor = .blue
        label.layoutIfNeeded()
        #expect(label.displayedString == label.text.string + "Less")
        #expect(label.displayedLayout?.text.runs.last?.style.paint.foreground == .blue)
        label.isExpanded = false
        label.layoutIfNeeded()
        #expect(label.displayedString.hasSuffix("More"))
        label.textColor = .red
        label.layoutIfNeeded()
        #expect(label.displayedLayout?.token.runs.first?.style.paint.foreground == .red)
        label.text = PoText("Short")
        label.isExpanded = true
        label.layoutIfNeeded()
        #expect(label.displayedString == "Short")
        #expect(label.snapshot?.fit == .original)
    }

    @Test func largeCanvasTilesAndRestoresBitmap() throws {
        let label = PoLabel(PoText("Test").foregroundColor(.black).onTap {}).verticalAlignment(.bottom)
        label.displaysAsynchronously = false
        let scale = PoText.Environment(traits: label.traitCollection).scale
        let height = ceil(CGFloat(PoText.Renderer.maxPixels) / (390 * scale * scale)) + 1
        label.frame = CGRect(x: 0, y: 0, width: 390, height: height)
        label.layoutIfNeeded()
        let snapshot = try #require(label.snapshot)
        #expect(snapshot.image == nil)
        #expect(label.accessibilityLabel == "Test")
        let tile = try #require(label.layer.sublayers?.compactMap { $0 as? TiledTextLayer }.first)
        let point = CGPoint(x: 4, y: height - 10)
        #expect(label.hitTestText(at: point)?.action != nil)
        // Simulate a tile at the bottom of the canvas without allocating the whole bitmap.
        let context = try #require(CGContext(data: nil, width: 80, height: 50, bitsPerComponent: 8,
                                            bytesPerRow: 320, space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: height)
        context.scaleBy(x: 1, y: -1)
        tile.draw(in: context)
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let ink = (0..<(80 * 50)).filter { pixels[$0 * 4 + 3] != 0 }
        #expect(ink.count > 20)
        label.bounds.size.height = 60
        label.layoutIfNeeded()
        #expect(tile.superlayer == nil)
        #expect(label.snapshot?.image != nil)
    }

    @Test func accessibleContentFollowsTheCommittedSnapshot() throws {
        let label = PoLabel("plain")
        label.displaysAsynchronously = false
        label.frame = CGRect(x: 0, y: 0, width: 150, height: 70)
        label.layoutIfNeeded()
        #expect(label.isAccessibilityElement)
        #expect(label.accessibilityTraits.contains(.staticText))
        var selected: String?
        let more = PoText("more").onTap { selected = $0.selectedString }
        label.configuration.truncation = .tail(more)
        label.text = PoText {
            String(repeating: "Word ", count: 30)
            PoText("hidden").onTap {}
        }
        label.layoutIfNeeded()
        #expect(label.accessibilityCustomActions?.map(\.name) == ["more"])
        let action = try #require(label.accessibilityCustomActions?.first)
        let activate = try #require(action.actionHandler)
        #expect(activate(action))
        #expect(selected == "more")
        label.text = PoText {
            "Settings"
            PoText.attachment(size: CGSize(width: 51, height: 31)) { UISwitch() }
        }
        label.layoutIfNeeded()
        #expect(!activate(action))
        #expect(!label.isAccessibilityElement)
        let elements = try #require(label.accessibilityElements)
        #expect(elements.contains { $0 is UISwitch })
        #expect((elements.first as? UIAccessibilityElement)?.accessibilityLabel == "Settings")
        label.text = PoText("again")
        label.layoutIfNeeded()
        #expect(label.isAccessibilityElement)
        #expect(label.accessibilityCustomActions == nil)
        label.isAccessibilityElement = false
        label.text = PoText("changed")
        label.layoutIfNeeded()
        #expect(!label.isAccessibilityElement)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func preferredMaxLayoutWidthDrivesSelfSizingWithoutExtraPass(engine: PoText.LayoutEngine) throws {
        let longText = PoText(String(repeating: "Auto Layout sizing across multiple lines. ", count: 8))
        let label = PoLabel(longText, engine: engine).lineLimit(nil).preferredMaxLayoutWidth(180)
        label.displaysAsynchronously = false
        label.translatesAutoresizingMaskIntoConstraints = false

        let container = UIView()
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            label.topAnchor.constraint(equalTo: container.topAnchor),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])

        let expected180 = label.sizeThatFits(CGSize(width: 180, height: CGFloat.infinity))
        let fitted = container.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        #expect(label.bounds == .zero)
        #expect(abs(fitted.height - expected180.height) < 0.01)

        let narrow90 = label.sizeThatFits(CGSize(width: 90, height: 500))
        #expect(narrow90.height > expected180.height)

        let invalidationsBeforeLayout = label.intrinsicInvalidationCount
        container.frame = CGRect(x: 0, y: 0, width: 180, height: fitted.height)
        container.layoutIfNeeded()
        #expect(label.intrinsicInvalidationCount == invalidationsBeforeLayout)
        let snapshot = try #require(label.snapshot)
        let revision = label.displayRevision

        label.preferredMaxLayoutWidth = 180
        #expect(label.intrinsicInvalidationCount == invalidationsBeforeLayout)
        label.preferredMaxLayoutWidth = 160
        #expect(label.intrinsicInvalidationCount == invalidationsBeforeLayout + 1)
        #expect(label.displayRevision == revision)
        #expect(label.snapshot != nil && label.snapshot?.layout.size == snapshot.layout.size)

        label.preferredMaxLayoutWidth = -10
        #expect(label.preferredMaxLayoutWidth == 0)
        let afterZero = label.intrinsicInvalidationCount
        label.preferredMaxLayoutWidth = .nan
        #expect(label.preferredMaxLayoutWidth == 0)
        label.preferredMaxLayoutWidth = .infinity
        #expect(label.preferredMaxLayoutWidth == 0)
        #expect(label.intrinsicInvalidationCount == afterZero)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func singleLineIntrinsicSizeExpandsAndSkipsWidthInvalidation(engine: PoText.LayoutEngine) {
        let label = PoLabel("Hi", engine: engine)
        label.displaysAsynchronously = false
        label.translatesAutoresizingMaskIntoConstraints = false

        let container = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 200))
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            label.topAnchor.constraint(equalTo: container.topAnchor),
        ])

        let invalidationsBefore = label.intrinsicInvalidationCount
        container.layoutIfNeeded()
        let shortWidth = label.sizeThatFits(CGSize(width: CGFloat.infinity, height: CGFloat.infinity)).width
        #expect(abs(label.bounds.width - shortWidth) < 0.5)
        #expect(label.intrinsicInvalidationCount == invalidationsBefore)

        let longText = "Hello World, this single line must expand past its old bounds"
        label.text = PoText(longText)
        let invalidationsAfterText = label.intrinsicInvalidationCount
        container.setNeedsLayout()
        container.layoutIfNeeded()
        let fullWidth = label.sizeThatFits(CGSize(width: CGFloat.infinity, height: CGFloat.infinity)).width
        #expect(fullWidth > shortWidth * 3)
        #expect(abs(label.bounds.width - fullWidth) < 0.5)
        #expect(!label.isTruncated)
        #expect(label.intrinsicInvalidationCount == invalidationsAfterText)

        let expandable = PoLabel(PoText(String(repeating: "Expandable content ", count: 6)), engine: engine)
            .lineLimit(1)
            .preferredMaxLayoutWidth(140)
        expandable.expansion = .init(expand: PoText("More"), collapse: PoText("Less"))
        let collapsedSize = expandable.intrinsicContentSize
        expandable.isExpanded = true
        let expandedSize = expandable.intrinsicContentSize
        #expect(expandedSize.width <= 140)
        #expect(expandedSize.height > collapsedSize.height)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func multilineAutoLayoutPrunesShortTextAndReflowsLongText(engine: PoText.LayoutEngine) {
        let shortLabel = PoLabel("Hi", engine: engine).lineLimit(nil)
        shortLabel.displaysAsynchronously = false
        shortLabel.translatesAutoresizingMaskIntoConstraints = false

        let shortContainer = UIView(frame: CGRect(x: 0, y: 0, width: 240, height: 200))
        shortContainer.addSubview(shortLabel)
        NSLayoutConstraint.activate([
            shortLabel.leadingAnchor.constraint(equalTo: shortContainer.leadingAnchor),
            shortLabel.trailingAnchor.constraint(equalTo: shortContainer.trailingAnchor),
            shortLabel.topAnchor.constraint(equalTo: shortContainer.topAnchor),
        ])

        _ = shortLabel.intrinsicContentSize
        let shortInvalidations = shortLabel.intrinsicInvalidationCount
        shortContainer.layoutIfNeeded()
        #expect(shortLabel.intrinsicInvalidationCount == shortInvalidations)

        let longLabel = PoLabel(PoText(String(repeating: "Long paragraph wrapping across lines. ", count: 6)), engine: engine)
            .lineLimit(nil)
        longLabel.displaysAsynchronously = false
        longLabel.translatesAutoresizingMaskIntoConstraints = false

        let longContainer = UIView(frame: CGRect(x: 0, y: 0, width: 180, height: 500))
        longContainer.addSubview(longLabel)
        NSLayoutConstraint.activate([
            longLabel.leadingAnchor.constraint(equalTo: longContainer.leadingAnchor),
            longLabel.trailingAnchor.constraint(equalTo: longContainer.trailingAnchor),
            longLabel.topAnchor.constraint(equalTo: longContainer.topAnchor),
        ])

        longContainer.setNeedsLayout()
        longContainer.layoutIfNeeded()
        longContainer.layoutIfNeeded()
        let expected180 = longLabel.sizeThatFits(CGSize(width: 180, height: CGFloat.infinity))
        #expect(abs(longLabel.bounds.height - expected180.height) < 0.01)

        longContainer.frame.size.width = 320
        longContainer.setNeedsLayout()
        longContainer.layoutIfNeeded()
        longContainer.layoutIfNeeded()
        let expected320 = longLabel.sizeThatFits(CGSize(width: 320, height: CGFloat.infinity))
        #expect(expected320.height < expected180.height)
        #expect(abs(longLabel.bounds.height - expected320.height) < 0.01)

        let frameLabel = PoLabel(PoText(String(repeating: "Frame layout ", count: 6)), engine: engine).lineLimit(nil)
        frameLabel.displaysAsynchronously = false
        let initialInvalidations = frameLabel.intrinsicInvalidationCount
        for width: CGFloat in [0, 200, 120] {
            frameLabel.frame = CGRect(x: 0, y: 0, width: width, height: 120)
            frameLabel.layoutIfNeeded()
        }
        #expect(frameLabel.measurementCount == 0)
        #expect(frameLabel.intrinsicInvalidationCount == initialInvalidations)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func measurementCacheAvoidsThrashingAcrossMultipleWidths(engine: PoText.LayoutEngine) {
        let label = PoLabel(PoText(String(repeating: "Cache width probes efficiently. ", count: 8)), engine: engine)
            .lineLimit(nil)

        for width: CGFloat in [120, 180, 240, 300] {
            _ = label.sizeThatFits(CGSize(width: width, height: 1_000))
        }
        #expect(label.measurementCount == 4)

        for width: CGFloat in [300, 120, 240, 180, 120] {
            _ = label.sizeThatFits(CGSize(width: width, height: 1_000))
        }
        #expect(label.measurementCount == 4)

        _ = label.sizeThatFits(CGSize(width: 360, height: 1_000))
        #expect(label.measurementCount == 5)

        _ = label.sizeThatFits(CGSize(width: 120, height: 1_000))
        #expect(label.measurementCount == 5)

        _ = label.sizeThatFits(CGSize(width: 300, height: 1_000))
        #expect(label.measurementCount == 6)
    }
}
