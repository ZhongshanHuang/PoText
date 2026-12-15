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
}
