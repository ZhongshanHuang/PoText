import Testing
import UIKit
@testable import PoText

@MainActor @Suite struct RenderPlanTests {
    private let gradient = PoText.Fill.linearGradient(colors: [.red, .blue])
    private let environment = PoText.Environment(scale: 1)

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func visibleFeaturesAndRestyle(_ engine: PoText.LayoutEngine) throws {
        let hidden = PoText("Hidden").foregroundStyle(gradient).backgroundColor(.yellow)
            .textBorder(.init(fillColor: .blue)).onTap {}
        let text = PoText { "Visible\n"; hidden }
        let layout = engine.layout(text, in: .init(width: 160, lineLimit: 1, truncation: .clip))
        let plain = RenderPlan(layout)
        #expect(plain.features.isEmpty)
        #expect(plain.gradients == nil && plain.borders == nil && plain.tileMetrics == nil)

        let restyled = layout.restyled(text.backgroundStyle(gradient), environment: environment)
        let updated = RenderPlan(restyled)
        #expect(updated.features == [.background, .gradient])
        #expect(updated.gradients?[0, .background] != nil)
        #expect(updated.borders == nil && updated.tileMetrics == nil)

        let token = PoText("More").backgroundStyle(gradient).onTap {}
        let truncated = engine.layout(text, in: .init(width: 160, lineLimit: 1, truncation: .tail(token)))
        let plan = RenderPlan(truncated)
        let offset = try #require(truncated.indexMap.segments.first { $0.start.origin == .token }?.display.lowerBound)
        #expect(plan.gradients?[offset, .background] != nil)
        #expect(plan.features.contains(.interaction))
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func indexedBordersKeepClippedShadows(_ engine: PoText.LayoutEngine) throws {
        let border = PoText.Border(fillColor: .yellow, cornerRadius: 3,
                                   insets: .init(top: -3, left: 0, bottom: -4, right: -2),
                                   shadow: .init(color: .red, offset: .init(width: 1, height: 45), blur: 3))
        let text = PoText {
            for _ in 0..<90 {
                PoText("Test").textBorder(border)
                " row\n"
            }
        }.textBlockBorder(.init(fillColor: .lightGray, cornerRadius: 8))
        let layout = engine.layout(text, in: .init(width: 160), environment: environment)
        let tiled = RenderPlan(layout, tiled: true)
        let borders = try #require(tiled.borders)
        let rows = tiled.rows(in: CGRect(x: 0, y: 800, width: 160, height: 60))
        #expect(rows.lowerBound > 0 && rows.upperBound < layout.lines.count)
        let block = try #require(borders.blocks.overlapping(rows).first)
        #expect(block.firstRow == 0 && block.lastRow >= 89)
        #expect(borders.inline.overlapping(rows).count == rows.count)
        #expect(borders.inline.overlapping(40..<41).first?.firstRow == 40)
        let renderer = PoText.Renderer()
        let size = CGSize(width: 160, height: 60)
        let origin = CGPoint(x: 0, y: -800)
        let expected = try #require(renderer.image(RenderPlan(layout), size: size, origin: origin)?.pngData())
        let actual = try #require(renderer.image(tiled, size: size, origin: origin)?.pngData())
        #expect(actual == expected)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func explicitStrokeModesMatchSignedWidths(_ engine: PoText.LayoutEngine) throws {
        let renderer = PoText.Renderer()
        let text = PoText("Outline").font(.bold(size: 30)).foregroundColor(.green)
        for mode in [PoText.Stroke.Mode.outline, .fillAndOutline] {
            let value = PoText.Stroke(width: 3, fill: gradient, mode: mode)
            let modern = text.stroke(value)
            let old = text.stroke(width: mode == .outline ? 3 : -3, style: gradient)
            #expect(modern.runs == old.runs)
            #expect(modern.runs == text.stroke(width: 3, style: gradient, mode: mode).runs)
            #expect(PoText(modern.nsAttributedString).runs.first?.style.paint.stroke == value)
            func render(_ content: PoText) throws -> Data {
                let layout = engine.layout(content, in: .init(width: 180), environment: environment)
                return try #require(renderer.image(RenderPlan(layout), size: layout.size, origin: .zero)?.pngData())
            }
            let reference = try render(old)
            let current = try render(modern)
            #expect(current == reference)
        }
    }

    @Test func labelStyleEntryPoints() throws {
        let stroke = PoText.Stroke(width: 2, fill: gradient, mode: .outline)
        let style = PoText.Style.headline.stroke(stroke)
        let label = PoLabel(defaultStyle: style, engine: .textKit1) {
            "A"
            PoText("B").stroke(width: 1, color: .blue)
        }
        label.frame = CGRect(x: 0, y: 0, width: 180, height: 50)
        label.displaysAsynchronously = false
        label.layoutIfNeeded()
        let layout = try #require(label.displayedLayout)
        #expect(layout.engine == .textKit1)
        #expect(layout.text.runs[0].style.paint.stroke == stroke)
        #expect(layout.text.runs[1].style.paint.strokeColor == .blue)
        #expect(label.text.runs[0].style.paint.stroke == nil)
        #expect(PoLabel("A", defaultStyle: style).stroke == stroke)
        #expect(PoLabel(PoText("A")).defaultStyle(style).stroke == stroke)
        label.stroke = nil
        #expect(label.defaultStyle == .headline)
        label.stroke(width: 2, style: gradient, mode: .outline)
        #expect(label.defaultStyle == style)
        label.defaultStyle(.body).stroke(stroke)
        #expect(label.defaultStyle == .body.stroke(stroke))
    }
}
