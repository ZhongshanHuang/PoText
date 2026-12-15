import UIKit

extension PoText {
    public struct Renderer: Sendable {
        public init() {}

        /// Draws in UIKit (top-left) coordinates. Lines already include container insets.
        public func draw(_ layout: Layout, in context: CGContext, at origin: CGPoint = .zero) {
            draw(RenderPlan(layout), in: context, at: origin)
        }

        func draw(_ plan: RenderPlan, in context: CGContext, at origin: CGPoint,
                  highlight: HighlightDrawing? = nil) {
            context.saveGState()
            defer { context.restoreGState() }
            context.translateBy(x: origin.x, y: origin.y)
            let layout = plan.layout
            layout.environment.traits.performAsCurrent {
                var fills = FillRenderer(plan)
                var glyphs = GlyphRenderer()
                let rows = plan.rows(in: context.boundingBoxOfClipPath)
                plan.borders?.draw(rows: rows, in: context)
                if plan.features.contains(.background) {
                    for line in layout.lines[rows] {
                        if Task.isCancelled { return }
                        for fragment in line.fragments {
                            guard let run = layout.run(at: fragment.range.lowerBound), run.attachment == nil,
                                  let fill = run.style.paint.backgroundStyle else { continue }
                            fills.drawBackground(fill, fragment: fragment, line: line, in: context)
                        }
                    }
                }
                highlight?.drawBackground(in: context)
                for line in layout.lines[rows] {
                    if Task.isCancelled { return }
                    for fragment in line.fragments {
                        let offset = fragment.range.lowerBound
                        guard let run = layout.run(at: offset) else { continue }
                        if let attachment = run.attachment {
                            if case .image(let image) = attachment.content {
                                UIGraphicsPushContext(context)
                                image.draw(in: fragment.rect)
                                UIGraphicsPopContext()
                            }
                        } else {
                            let paint = highlight?.paint(run.style.paint, at: offset) ?? run.style.paint
                            glyphs.draw(fragment, line: line, paint: paint, fills: &fills, layout: layout, in: context)
                        }
                    }
                }
            }
        }

        static let maxPixels = 16 * 1024 * 1024

        static func exceedsBitmapLimit(_ size: CGSize, scale: CGFloat) -> Bool {
            ceil(size.width * scale) * ceil(size.height * scale) > CGFloat(maxPixels)
        }

        func image(_ plan: RenderPlan, size: CGSize, origin: CGPoint,
                   highlight: HighlightDrawing? = nil) -> UIImage? {
            let scale = plan.layout.environment.scale
            guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite,
                  !Self.exceedsBitmapLimit(size, scale: scale), !Task.isCancelled else { return nil }
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            format.preferredRange = .standard
            return UIGraphicsImageRenderer(size: size, format: format).image {
                draw(plan, in: $0.cgContext, at: origin, highlight: highlight)
            }
        }
    }
}
