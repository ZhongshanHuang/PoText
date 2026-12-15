import Testing
import UIKit
@testable import PoText

@MainActor @Suite struct GradientTests {
    private let fill = PoText.Fill.linearGradient(colors: [.red, .blue])
    private let environment = PoText.Environment(scale: 1)

    @Test func styleAndBridge() {
        let style = PoText.Style.headline.foregroundStyle(fill)
        let text = PoText(style: style) {
            "A"
            PoText("B").foregroundColor(.green)
        }
        #expect(text.runs[0].style.paint.foregroundStyle == fill)
        #expect(text.runs[0].style.paint.foreground == nil)
        #expect(text.runs[1].style.paint.foreground == .green)
        let solid = text.foregroundColor(.blue)
        #expect(solid.runs.allSatisfy { $0.style.paint.foregroundStyle == .color(.blue) })
        #expect(text.hasSameGeometry(as: solid))
        #expect(solid.foregroundStyle(fill).runs.allSatisfy { $0.style.paint.foregroundStyle == fill })
        let exported = text.nsAttributedString
        #expect(exported.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor == .red)
        #expect(PoText(exported).runs == text.runs)
        let gradient = PoText.LinearGradient(stops: [.init(color: .blue, location: 5),
                                                     .init(color: .red, location: -.infinity)])
        #expect(fill == .linearGradient(gradient))
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func scopes(_ engine: PoText.LayoutEngine) throws {
        let body = PoText {
            PoText("MM").font(.bold(size: 24))
            PoText("M").onTap {}
            "\nM"
        }
        func layout(_ scope: PoText.GradientScope) -> PoText.Layout {
            let text = PoText {
                "Before "
                body.foregroundStyle(.linearGradient(colors: [.red, .blue], scope: scope))
                " After"
            }
            return engine.layout(text, in: .init(width: 240), environment: environment)
        }
        for scope in [PoText.GradientScope.span, .line, .text] {
            let value = layout(scope)
            let plan = GradientPlan(value)
            #expect(value.lines.count == 2)
            #expect(plan[0] == nil)
            let first = try #require(plan[7])
            let second = try #require(plan[11])
            #expect(plan[9] == first)
            #expect(plan[12] == nil)
            switch scope {
            case .span:
                #expect(first == second)
                #expect(first.maxX < value.lines[0].rect.maxX + 1)
                #expect(first.maxY == value.lines[1].rect.maxY)
            case .line:
                #expect(first.maxY <= second.minY + 0.01)
                #expect(first.width > second.width)
            case .text:
                #expect(first == second)
                #expect(first == value.lines[0].rect.union(value.lines[1].rect))
            }
        }
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func tokenAndRestyle(_ engine: PoText.LayoutEngine) throws {
        let token = PoText { "…"; PoText("more").foregroundColor(.orange) }
        let label = PoLabel(String(repeating: "Test ", count: 20), engine: engine)
            .foregroundStyle(fill).truncation(.middle(token))
        label.frame = CGRect(x: 0, y: 0, width: 180, height: 60)
        label.displaysAsynchronously = false
        label.layoutIfNeeded()
        let layout = try #require(label.displayedLayout)
        #expect(layout.token.runs[0].style.paint.foregroundStyle == fill)
        #expect(layout.token.runs[1].style.paint.foreground == .orange)
        let plan = GradientPlan(layout)
        let offset = try #require(layout.indexMap.segments.first { $0.start.origin == .token }?.display.lowerBound)
        #expect(plan[offset] != nil)
        #expect(plan[offset] != plan[0])
        #expect(plan[offset + 1] == nil)
        label.textColor = .purple
        label.layoutIfNeeded()
        let next = try #require(label.displayedLayout)
        #expect(next.token.runs[0].style.paint.foreground == .purple)
        #expect(next.token.runs[1].style.paint.foreground == .orange)
        #expect(next.lines.map(\.rect) == layout.lines.map(\.rect))
        #expect(next.displayedString == layout.displayedString)
    }

    private func pixels(_ layout: PoText.Layout, width: Int = 240, height: Int = 80,
                        top: Int = 0, tiled: Bool = false) throws -> [UInt8] {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: 4 * width, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: CGFloat(height + top))
        context.scaleBy(x: 1, y: -1)
        PoText.Renderer().draw(RenderPlan(layout, tiled: tiled), in: context, at: CGPoint(x: 3, y: 5))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: bytes, count: 4 * width * height))
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func glyphsAndFallbacks(_ engine: PoText.LayoutEngine) throws {
        func render(_ string: String, _ style: PoText.Fill) throws -> [UInt8] {
            let text = PoText(string).font(.bold(size: 36)).foregroundStyle(style)
            return try pixels(engine.layout(text, in: .init(width: 230), environment: environment))
        }
        let plain = try render("M汉M", .color(.black))
        let colored = try render("M汉M", fill)
        let indices = stride(from: 0, to: plain.count, by: 4)
        let differences = indices.filter { plain[$0 + 3] != colored[$0 + 3] }.count
        #expect(differences == 0)
        let opaque = indices.filter { colored[$0 + 3] == 255 }
        let left = try #require(opaque.min { $0 % 960 < $1 % 960 })
        let right = try #require(opaque.max { $0 % 960 < $1 % 960 })
        #expect(colored[left] > 200 && colored[left + 2] < 55)
        #expect(colored[right] < 55 && colored[right + 2] > 200)
        let emoji = try render("😀", .color(.black))
        let native = try render("😀", fill)
        #expect(native.elementsEqual(emoji))
        for degenerate in [PoText.Fill.linearGradient(colors: [.red]),
                           .linearGradient(colors: [.red, .blue], startPoint: .top, endPoint: .top)] {
            let actual = try render("M", degenerate)
            let red = try render("M", .color(.red))
            #expect(actual.elementsEqual(red))
        }
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func dynamicStopsAndEffects(_ engine: PoText.LayoutEngine) async throws {
        let dynamic = PoText.dynamicColor { traits in traits.userInterfaceStyle == .dark ? .green : .red }
        let text = PoText("MMMM").font(.bold(size: 32))
        let gradient = text.foregroundStyle(.linearGradient(stops: [
            .init(color: dynamic, location: 0),
            .init(color: dynamic, location: 0.7),
            .init(color: .blue, location: 1)
        ]))
        let light = PoText.Environment(traits: .init(userInterfaceStyle: .light), scale: 1)
        let dark = PoText.Environment(traits: .init(userInterfaceStyle: .dark), scale: 1)
        let layout = engine.layout(gradient, in: .init(width: 230), environment: light)
        let day = try pixels(layout)
        let night = try pixels(layout.restyled(gradient, environment: dark))
        let indices = stride(from: 0, to: day.count, by: 4)
        let first = try #require(indices.first { day[$0 + 3] == 255 })
        #expect(day[first] > 250 && night[first + 1] > 250)
        #expect(indices.contains { night[$0 + 2] > 150 })

        func render(_ value: PoText) throws -> [UInt8] {
            try pixels(layout.restyled(value, environment: light))
        }
        let stroke = try render(gradient.stroke(width: 3, color: .green))
        let solid = try render(text.stroke(width: 3, color: .green))
        let sameStroke = stroke.elementsEqual(solid)
        #expect(sameStroke)
        let both = try render(gradient.stroke(width: -3, color: .green))
        #expect(indices.contains { both[$0] > 200 })
        #expect(indices.contains { both[$0 + 1] > 180 })
        let effects = gradient.underline().shadow(color: .black, offset: CGSize(width: 2, height: 4), blur: 2)
        let shadow = try render(effects)
        #expect(indices.contains { shadow[$0 + 3] > 0 && day[$0 + 3] == 0 })
        let image = try await layout.restyled(effects, environment: dark).render()
        #expect(image != nil)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func verticalTiling(_ engine: PoText.LayoutEngine) throws {
        let text = PoText(String(repeating: "MMMM\n", count: 20) + "MMMM")
            .font(.bold(size: 22))
            .foregroundStyle(.linearGradient(colors: [.red, .blue], startPoint: .top, endPoint: .bottom))
        let layout = engine.layout(text, in: .init(width: 230), environment: environment)
        let height = Int(layout.size.height) + 10
        let full = try pixels(layout, height: height)
        let tile = try pixels(layout, height: 70, top: 157, tiled: true)
        let reference = full[(157 * 960)..<(227 * 960)]
        // Gradient dithering can differ by one level between bitmap origins.
        let delta = zip(tile, reference).map { abs(Int($0) - Int($1)) }.max() ?? 0
        #expect(delta <= 1)
        let opaque = stride(from: 0, to: full.count, by: 4).filter { full[$0 + 3] == 255 }
        let first = try #require(opaque.first)
        let last = try #require(opaque.last)
        #expect(full[first] > 230)
        #expect(full[last + 2] > 230)
    }
}

extension GradientTests {
    @Test func foundationColorEditsOverrideOnlyTheirOwnFallback() {
        let value = PoText("ABC").foregroundStyle(fill).backgroundStyle(fill).stroke(width: -3, style: fill)
        let edited = NSMutableAttributedString(attributedString: value.nsAttributedString)
        edited.addAttribute(.foregroundColor, value: UIColor.green, range: NSRange(0..<1))
        edited.removeAttribute(.backgroundColor, range: NSRange(1..<2))
        edited.addAttribute(.strokeColor, value: UIColor.orange, range: NSRange(2..<3))
        let paints = PoText(edited).runs.map { $0.style.paint }
        #expect(paints.map(\.foregroundStyle) == [.color(.green), fill, fill])
        #expect(paints.map(\.backgroundStyle) == [fill, nil, fill])
        #expect(paints.map(\.strokeStyle) == [fill, fill, .color(.orange)])
        #expect(paints.allSatisfy { $0.strokeWidth == -3 })
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func backgroundsUseIdenticalBoundsAtNewlines(_ engine: PoText.LayoutEngine) throws {
        let text = PoText("AAA\nB").foregroundColor(.clear)
        func alpha(_ fill: PoText.Fill) throws -> Data {
            let layout = engine.layout(text.backgroundStyle(fill), in: .init(width: 220), environment: environment)
            let image = try pixels(layout)
            return Data(stride(from: 3, to: image.count, by: 4).map { image[$0] })
        }
        let solid = try alpha(.color(.red))
        let gradient = try alpha(fill)
        let fallback = try alpha(.radialGradient(colors: [.red]))
        #expect(solid == gradient && solid == fallback)
        #expect(solid[15 * 240 + 180] == 0)
        #expect(solid.contains(255))
    }

    @Test func independentFillDefaultsAndBridge() {
        let radial = PoText.Fill.radialGradient(stops: [.init(color: .purple, location: 1),
                                                       .init(color: .orange, location: 0)],
                                                center: .topLeft, radius: 0.8, scope: .line)
        let style = PoText.Style().foregroundStyle(radial).backgroundStyle(fill).stroke(width: -3, style: radial)
        let text = PoText(style: style) {
            "A"
            PoText("B").backgroundColor(.yellow).stroke(width: 2, color: .green)
        }
        let first = text.runs[0].style.paint
        #expect(first.background == nil && first.strokeColor == nil)
        #expect(first.backgroundStyle == fill && first.strokeStyle == radial)
        let second = text.runs[1].style.paint
        #expect(second.foregroundStyle == radial)
        #expect(second.background == .yellow && second.strokeColor == .green && second.strokeWidth == 2)
        let ns = text.nsAttributedString
        let attrs = ns.attributes(at: 0, effectiveRange: nil)
        #expect(attrs[.strokeColor] as? UIColor == .orange)
        #expect(attrs[.backgroundColor] as? UIColor == .red)
        #expect(attrs[.foregroundColor] as? UIColor == .orange)
        #expect(PoText(ns).runs == text.runs)
        let label = PoLabel("A").foregroundStyle(radial).stroke(width: -3, style: radial).backgroundStyle(fill)
        #expect(label.defaultStyle == style)
        label.backgroundStyle = nil
        #expect(label.defaultStyle.paint.backgroundStyle == nil)
        #expect(label.defaultStyle.paint.strokeStyle == radial)
        var partial = PoText.Style()
        partial.paint.strokeWidth = 4
        let combined = style.overlay(partial)
        #expect(combined.paint.strokeWidth == 4 && combined.paint.strokeStyle == radial)
        partial.paint.strokeWidth = nil
        partial.paint.strokeColor = .blue
        let recolored = style.overlay(partial)
        #expect(recolored.paint.strokeWidth == -3 && recolored.paint.strokeColor == .blue)
        partial.paint.strokeStyle = nil
        #expect(partial == PoText.Style())
        #expect(style.paint.strokeStyle == radial)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func radialBackgroundAcrossRuns(_ engine: PoText.LayoutEngine) throws {
        let gradient = PoText.Fill.radialGradient(colors: [.red, .blue])
        let text = PoText {
            PoText("MM").onTap {}
            PoText("MM").stroke(width: 0, color: .green)
        }.font(.bold(size: 35)).foregroundColor(.clear).backgroundStyle(gradient)
        let layout = engine.layout(text, in: .init(width: 230), environment: environment)
        let plan = GradientPlan(layout)
        let bounds = try #require(plan[0, .background])
        #expect(plan[2, .background] == bounds)
        #expect(plan[0, .stroke] == nil)
        let image = try pixels(layout)
        let y = Int(bounds.midY) + 5
        let center = Int(bounds.midX) + 3
        let left = Int(bounds.minX) + 4
        let right = Int(bounds.maxX) + 1
        func index(_ x: Int) -> Int { (y * 240 + x) * 4 }
        #expect(image[index(center)] > 240)
        #expect(image[index(left) + 2] > 230 && image[index(right) + 2] > 230)
        #expect((left...right).allSatisfy { image[index($0) + 3] == 255 })
        #expect(image[index(right + 5) + 3] == 0)
        let corner = text.backgroundStyle(.radialGradient(colors: [.red, .blue], center: .topLeft, radius: 0.1))
        let shifted = try pixels(layout.restyled(corner, environment: environment))
        #expect(shifted[(5 * 240 + 3) * 4] > 215)
        #expect(shifted[index(center) + 2] > 250)
    }

    @available(iOS 16.0, *)
    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func strokesDoNotTraceOverlappingComponents(_ engine: PoText.LayoutEngine) throws {
        // Look inside the filled glyphs, away from both the exterior and the
        // counters. A stroke on a component seam would leave ink in this area.
        let width = 480
        let height = 148
        for sample in ["PePe", "渐变文字"] {
            let text = PoText(sample).font(.bold(size: 104)).foregroundColor(.black)
            let layout = engine.layout(text, in: .init(width: 470), environment: environment)
            func alpha(_ value: PoText) throws -> [UInt8] {
                let image = try pixels(layout.restyled(value, environment: environment), width: width, height: height)
                return stride(from: 3, to: image.count, by: 4).map { image[$0] }
            }
            let filled = try alpha(text)
            let interior = filled.indices.filter { i in
                guard filled[i] == 255, (3..<(width - 3)).contains(i % width),
                      (3..<(height - 3)).contains(i / width) else { return false }
                return (-3...3).allSatisfy { dy in
                    let center = i + dy * width
                    return filled[(center - 3)...(center + 3)].allSatisfy { $0 == 255 }
                }
            }
            #expect(interior.count > 100)
            for style in [PoText.Fill.color(.black), fill] {
                let outline = try alpha(text.stroke(width: 3, style: style, mode: .outline))
                #expect(outline.contains(255))
                let seams = interior.filter { outline[$0] > 0 }.count
                #expect(seams == 0, "Unexpected interior stroke in \(sample)")
                let combined = try alpha(text.foregroundColor(.clear)
                    .stroke(width: 3, style: style, mode: .fillAndOutline))
                let same = combined.elementsEqual(outline)
                #expect(same)
            }
        }
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func strokeMasks(_ engine: PoText.LayoutEngine) throws {
        let text = PoText("MMMM").font(.bold(size: 42)).foregroundColor(.green)
        let radial = PoText.Fill.radialGradient(colors: [.red, .blue], center: .left, radius: 1)
        func render(_ value: PoText) throws -> [UInt8] {
            try pixels(engine.layout(value, in: .init(width: 230), environment: environment))
        }
        let reference = try render(text.stroke(width: 5, color: .black))
        let indices = stride(from: 0, to: reference.count, by: 4)
        for gradient in [fill, radial] {
            let outline = try render(text.stroke(width: 5, style: gradient))
            let differences = indices.filter { outline[$0 + 3] != reference[$0 + 3] }.count
            #expect(differences == 0)
            #expect(indices.contains { outline[$0] > 210 })
            #expect(indices.contains { outline[$0 + 2] > 210 })
            #expect(!indices.contains { outline[$0 + 1] > 2 })
            let both = try render(text.stroke(width: -5, style: gradient))
            #expect(indices.contains { both[$0 + 1] > 250 })
            #expect(indices.contains { both[$0 + 2] > 210 })
        }
        let mixed = try render(text.foregroundStyle(radial).stroke(width: -4, style: .linearGradient(colors: [.green, .yellow])))
        #expect(indices.contains { mixed[$0 + 1] > 240 })
        #expect(indices.contains { mixed[$0 + 2] > 210 })
        let fallback = try render(text.foregroundStyle(.radialGradient(colors: [.green, .red], radius: .nan)))
        let solid = try render(text)
        let same = fallback.elementsEqual(solid)
        #expect(same)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func independentScopesAndTiles(_ engine: PoText.LayoutEngine) throws {
        let text = PoText {
            for _ in 0..<24 {
                "AA"
                PoText("BB\n").foregroundColor(.green)
            }
        }.font(.bold(size: 24))
            .backgroundStyle(.radialGradient(colors: [.white, .blue], scope: .text))
            .stroke(width: -3, style: .linearGradient(colors: [.orange, .purple], scope: .line))
        let value = PoText(style: PoText.Style().foregroundStyle(.radialGradient(colors: [.red, .blue]))) { text }
        let layout = engine.layout(value, in: .init(width: 230), environment: environment)
        let plan = GradientPlan(layout)
        #expect(plan[0] != nil && plan[2] == nil)
        #expect(plan[0, .background] == plan[5, .background])
        #expect(plan[0, .stroke] == plan[2, .stroke])
        #expect(plan[0, .stroke] != plan[5, .stroke])
        let full = try pixels(layout, height: Int(layout.size.height) + 10)
        let tile = try pixels(layout, height: 70, top: 157, tiled: true)
        let delta = zip(tile, full[(157 * 960)..<(227 * 960)]).map { abs(Int($0) - Int($1)) }.max() ?? 0
        #expect(delta <= 2)
    }
}
