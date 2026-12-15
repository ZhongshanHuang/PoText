import Testing
import UIKit
@testable import PoText

@MainActor @Suite struct HighlightTests {
    private func label(_ text: PoText, engine: PoText.LayoutEngine = .coreText,
                       width: CGFloat = 260, height: CGFloat = 80) -> PoLabel {
        let label = PoLabel(text, engine: engine, frame: CGRect(x: 0, y: 0, width: width, height: height))
        label.displaysAsynchronously = false
        label.layoutIfNeeded()
        return label
    }

    private func press(_ label: PoLabel, offset: Int = 0, origin: PoText.Position.Origin = .source) throws {
        let snapshot = try #require(label.snapshot)
        let rect = try #require(snapshot.layout.rects(forUTF16Range: offset..<(offset + 1), in: origin).first)
        let point = CGPoint(x: rect.midX + snapshot.origin.x, y: rect.midY + snapshot.origin.y)
        #expect(label.interaction.begin(point, label: label, snapshot: snapshot))
    }

    private func pixels(_ label: PoLabel) throws -> Data {
        let scale = try #require(label.snapshot?.layout.environment.scale)
        let width = Int(label.bounds.width * scale), height = Int(label.bounds.height * scale)
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                            bytesPerRow: 4 * width, space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        label.layer.render(in: context)
        return Data(bytes: try #require(context.data), count: 4 * width * height)
    }

    @Test func stylesAreIndependentOfActionIdentity() throws {
        let base = PoText.HighlightStyle.background(.blue).foregroundColor(.white).padding(horizontal: 4, vertical: 2)
        let other = base.cornerRadius(7).border(.red, width: 2).animation(.none)
        #expect(Set([base, other]).count == 2)
        let url = try #require(URL(string: "https://example.org"))
        let text = PoText {
            PoText("left").highlightStyle(base).link(url)
            PoText("right").link(url).highlightStyle(other)
        }
        #expect(text.runs.count == 2)
        #expect(text.runs[0].action == text.runs[1].action)
        #expect(text.runs[0].highlightStyle == base)
        #expect(text.runs[1].highlightStyle == other)
        #expect(PoText("ok").highlightStyle(base).runs.first?.action == nil)
        #expect(text.hasSameGeometry(as: text.highlightStyle(.none)))
        #expect(PoText(text.nsAttributedString).runs.allSatisfy { $0.highlightStyle == nil })
        var opened: URL?
        let view = label(text)
        view.onOpenURL = { opened = $0 }
        #expect(view.hitTestText(at: CGPoint(x: 5, y: 40))?.utf16Range == 0..<9)
        try press(view, offset: 5)
        view.interaction.end()
        #expect(opened == url)
    }

    @Test func inheritanceLegacyAndDisabledStyles() throws {
        var taps = 0
        let view = label(PoText("Read").onTap { taps += 1 })
        let revision = view.displayRevision
        view.defaultHighlightStyle = .none
        try press(view)
        #expect(view.layer.sublayers?.count == 1)
        view.interaction.end()
        #expect(taps == 1)
        #expect(view.displayRevision == revision)
        view.text = view.text.highlightStyle(.automatic)
        view.layoutIfNeeded()
        try press(view)
        #expect(view.layer.sublayers?.last is CAShapeLayer)
        view.interaction.cancel()
        view.text = PoText("Read").onTap(highlight: .red.withAlphaComponent(0.3)) { taps += 1 }
        view.layoutIfNeeded()
        try press(view)
        let overlay = try #require(view.layer.sublayers?.last as? CAShapeLayer)
        #expect(abs((overlay.fillColor?.alpha ?? 0) - 0.3) < 0.001)
        #expect(view.textSurface.mask == nil)
        view.interaction.move(CGPoint(x: 160, y: 20))
        #expect(overlay.superlayer == nil)
        view.interaction.end()
        #expect(taps == 1)
        view.defaultHighlightStyle = .foreground(.red)
        view.text = PoText("Read").onTap { taps += 1 }.highlightStyle(.none)
        view.layoutIfNeeded()
        try press(view)
        #expect(view.layer.sublayers?.count == 1)
        view.interaction.end()
        #expect(taps == 2)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func localRedrawMatchesFreshPixels(_ engine: PoText.LayoutEngine) throws {
        var selected = ""
        let plain = PoText("MMMM").foregroundColor(.black)
        let style = PoText.HighlightStyle.foreground(.red).underline(.double).strikethrough().animation(.none)
        let text = PoText {
            "Before "
            plain.highlightStyle(style).onTap { selected = $0.selectedString }
            " After"
        }
        let view = label(text, engine: engine)
        let original = try pixels(view)
        let revision = view.displayRevision
        try press(view, offset: 8)
        let patch = try #require(view.layer.sublayers?.last)
        #expect(view.textSurface.mask != nil)
        #expect(patch.frame.width < view.bounds.width)
        #expect(patch.contents != nil)
        let expected = label(PoText {
            "Before "
            plain.foregroundColor(.red).underline(.double).strikethrough()
            " After"
        }, engine: engine)
        let active = try pixels(view)
        let fresh = try pixels(expected)
        #expect(active != original)
        #expect(active == fresh)
        view.interaction.end()
        #expect(selected == "MMMM")
        #expect(view.textSurface.mask == nil)
        #expect(patch.superlayer == nil)
        #expect(view.displayRevision == revision)
        let restored = try pixels(view)
        #expect(restored == original)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func pressedColorReplacesGradient(_ engine: PoText.LayoutEngine) throws {
        let text = PoText("Gradient").font(.bold(size: 28))
        let view = label(text.foregroundStyle(.linearGradient(colors: [.red, .blue]))
            .highlightStyle(.foreground(.green).animation(.none)).onTap {}, engine: engine)
        let original = try pixels(view)
        try press(view)
        let pressed = try pixels(view)
        let green = try pixels(label(text.foregroundColor(.green), engine: engine))
        #expect(pressed == green)
        #expect(pressed != original)
        view.interaction.end()
        let restored = try pixels(view)
        #expect(restored == original)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func highlightCoversGradientBackgroundAndKeepsStroke(_ engine: PoText.LayoutEngine) throws {
        let base = PoText("MMMM").font(.bold(size: 30))
            .stroke(width: -4, style: .linearGradient(colors: [.red, .blue]))
            .highlightStyle(.background(.yellow).padding(horizontal: 4, vertical: 4)
                .foregroundColor(.black).animation(.none)).onTap {}
        let view = label(base.backgroundStyle(.radialGradient(colors: [.green, .purple])), engine: engine)
        let original = try pixels(view)
        let plain = label(base, engine: engine)
        try press(view)
        try press(plain)
        let active = try pixels(view)
        let expected = try pixels(plain)
        #expect(active == expected)
        view.interaction.end()
        let restored = try pixels(view)
        #expect(restored == original && active != original)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func mixedStylesRemainOneAction(_ engine: PoText.LayoutEngine) throws {
        var selected = ""
        let text = PoText {
            PoText("One").highlightStyle(.foreground(.blue))
            PoText("Two").highlightStyle(.none)
            PoText("Three").highlightStyle(.underline())
        }.onTap { selected = $0.selectedString }
        let view = label(text, engine: engine)
        try press(view, offset: 4)
        let expected = label(PoText { PoText("One").foregroundColor(.blue); "Two"; PoText("Three").underline() }, engine: engine)
        let active = try pixels(view)
        let normal = try pixels(expected)
        #expect(active == normal)
        view.interaction.end()
        #expect(selected == "OneTwoThree")
        view.text = PoText("Next")
        #expect(view.textSurface.mask == nil)
        #expect(view.layer.sublayers?.count == 1)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func tokenAndLongPress(_ engine: PoText.LayoutEngine) throws {
        var events = [String]()
        let token = PoText("more").highlightStyle(.background(.blue).foregroundColor(.white).animation(.none))
            .onLongPress { events.append($0.selectedString) }
        let view = label(PoText(String(repeating: "hello ", count: 12)).onTap { events.append("source") },
                         engine: engine, width: 165)
        view.configuration.truncation = .middle(token)
        view.layoutIfNeeded()
        try press(view, origin: .token)
        #expect(view.textSurface.mask != nil)
        view.interaction.fireLongPress()
        view.interaction.end()
        #expect(events == ["more"])
        #expect(view.textSurface.mask == nil)
        try press(view)
        let shape = try #require(view.layer.sublayers?.last as? CAShapeLayer)
        let rect = try #require(view.displayedLayout?.rects(forUTF16Range: 0..<4, in: .token).first)
        #expect(shape.path?.contains(CGPoint(x: rect.midX, y: rect.midY)) == false)
        view.interaction.end()
        #expect(events == ["more", "source"])
    }

    @Test func overlayPaddingBorderAndLongPressOnly() throws {
        var fired = false
        let style = PoText.HighlightStyle.border(.green, width: 2).cornerRadius(5)
            .padding(horizontal: 4, vertical: 2).animation(.none)
        let view = label(PoText("Hello").highlightStyle(style).onLongPress { fired = true })
        let rect = try #require(view.displayedLayout?.rects(forUTF16Range: 0..<5).first)
        try press(view)
        let shape = try #require(view.layer.sublayers?.last as? CAShapeLayer)
        #expect(shape.path?.boundingBoxOfPath == rect.insetBy(dx: -4, dy: -2))
        #expect(shape.lineWidth == 2)
        #expect(shape.fillColor == nil)
        view.interaction.fireLongPress()
        view.interaction.end()
        #expect(fired)
        #expect(shape.superlayer == nil)
    }

    @Test func opaqueFillKeepsOriginalGlyphsVisible() throws {
        let text = PoText("Press").foregroundColor(.black).onTap(highlight: .yellow) {}
        let view = label(text)
        try press(view)
        #expect(view.textSurface.mask != nil)
        let rgba = try pixels(view)
        var yellow = 0, black = 0
        for i in stride(from: 0, to: rgba.count, by: 4) where rgba[i + 3] == 255 {
            if rgba[i] == 255 && rgba[i + 1] == 255 && rgba[i + 2] == 0 { yellow += 1 }
            if rgba[i] < 64 && rgba[i + 1] < 64 && rgba[i + 2] < 64 { black += 1 }
        }
        #expect(yellow > 50)
        #expect(black > 10)
        view.interaction.cancel()
    }

    @Test func tiledSurfaceOnlyReplacesPressedRegion() throws {
        let view = label(PoText("Bottom").onTap {}.highlightStyle(.foreground(.blue).animation(.none)),
                         width: 390, height: 50_000)
        view.verticalAlignment = .bottom
        view.layoutIfNeeded()
        #expect(view.textSurface is TiledTextLayer)
        try press(view)
        let layer = try #require(view.layer.sublayers?.last)
        #expect(layer.frame.minY > 49_900)
        #expect(layer.frame.height <= 100)
        #expect(view.textSurface.mask != nil)
        view.interaction.end()
        #expect(view.textSurface.mask == nil)
        #expect(layer.superlayer == nil)
    }

    @Test(arguments: [PoText.LayoutEngine.coreText, .textKit1])
    func wrappedHighlightKeepsNeighboringLinesIntact(_ engine: PoText.LayoutEngine) throws {
        let before = String(repeating: "Above\n", count: 7)
        let after = String(repeating: "\nBelow", count: 7)
        let middle = PoText("This phrase wraps across lines.")
            .backgroundColor(.yellow).baselineOffset(2)
        let text = PoText {
            before
            middle.onTap {}.highlightStyle(.foreground(.red))
            after
        }
        let view = label(text, engine: engine, width: 150, height: 460)
        view.lineLimit = nil
        view.layoutIfNeeded()
        let expected = label(PoText {
            before
            middle.foregroundColor(.red)
            after
        }, engine: engine, width: 150, height: 460)
        expected.lineLimit = nil
        expected.layoutIfNeeded()
        let layout = try #require(view.displayedLayout)
        let range = before.utf16.count..<(before.utf16.count + middle.utf16Count)
        #expect(layout.rects(forUTF16Range: range).count > 1)
        try press(view, offset: range.lowerBound)
        let patch = try #require(view.layer.sublayers?.last)
        #expect(patch.frame.height < view.bounds.height / 2)
        let matches = try pixels(view) == pixels(expected)
        #expect(matches)
        view.interaction.cancel()
    }

    @Test func releaseDoesNotClearNextPress() async throws {
        let view = label(PoText("Again").onTap {}.highlightStyle(.foreground(.blue).animation(.fade(duration: 0.03))))
        try press(view)
        let old = try #require(view.layer.sublayers?.last)
        view.interaction.end()
        try press(view)
        let mask = try #require(view.textSurface.mask)
        #expect(old.superlayer == nil)
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(view.textSurface.mask === mask)
        view.interaction.end()
        for _ in 0..<50 where view.textSurface.mask != nil {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        #expect(view.textSurface.mask == nil)
        #expect(view.layer.sublayers?.count == 1)
    }

    #if POTEXT_COMPARE_LAYOUT
    @Test func pressCost() throws {
        let view = label(PoText("Read more").onTap {}, width: 350, height: 100)
        let snapshot = try #require(view.snapshot)
        let point = CGPoint(x: 10, y: 50)
        for style in [PoText.HighlightStyle.automatic, .background(.blue).foregroundColor(.white).underline()] {
            view.defaultHighlightStyle = style.animation(.none)
            var samples = [Double]()
            for _ in 0..<101 {
                let start = CACurrentMediaTime()
                let handled = view.interaction.begin(point, label: view, snapshot: snapshot)
                view.interaction.end()
                samples.append((CACurrentMediaTime() - start) * 1_000)
                #expect(handled)
            }
            print("Highlight median (ms), overlay=\(style == .automatic), \(samples.sorted()[50])")
        }
    }
    #endif
}
