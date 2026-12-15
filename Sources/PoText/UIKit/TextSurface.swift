import UIKit

struct DisplaySnapshot: Sendable {
    let source: PoText
    let fit: LabelPresentation.Fit
    let plan: RenderPlan
    var layout: PoText.Layout { plan.layout }
    enum Surface: Sendable {
        case bitmap(UIImage)
        case tiled
    }

    let surface: Surface
    var image: UIImage? {
        if case .bitmap(let image) = surface { return image }
        return nil
    }
    let origin: CGPoint
    let attachments: [PoText.AttachmentPlacement]

    func hitTest(_ point: CGPoint) -> PoText.Hit? {
        layout.hitTest(CGPoint(x: point.x - origin.x, y: point.y - origin.y))
    }

    func patch(in rect: CGRect, highlight: HighlightDrawing?) -> CGImage? {
        if highlight == nil, let image {
            let pixels = rect.applying(.init(scaleX: image.scale, y: image.scale))
            return image.cgImage?.cropping(to: pixels)
        }
        let offset = CGPoint(x: origin.x - rect.minX, y: origin.y - rect.minY)
        return PoText.Renderer().image(plan, size: rect.size, origin: offset, highlight: highlight)?.cgImage
    }
}

/// Owns the text layers only. The label commits the surface and hosted attachments
/// in one transaction so hit testing always corresponds to the visible content.
@MainActor
struct TextSurface {
    private let bitmap = CALayer()
    private var tiles: TiledTextLayer?

    var layer: CALayer { tiles ?? bitmap }

    mutating func display(_ snapshot: DisplaySnapshot?, in bounds: CGRect) {
        tiles?.removeFromSuperlayer()
        tiles = nil
        bitmap.frame = bounds
        bitmap.contentsScale = snapshot?.image?.scale ?? 1
        bitmap.contents = snapshot?.image?.cgImage
        guard let snapshot, case .tiled = snapshot.surface else { return }
        let tiled = TiledTextLayer(snapshot: snapshot)
        tiled.frame = bounds
        bitmap.superlayer?.insertSublayer(tiled, above: bitmap)
        tiles = tiled
        tiled.setNeedsDisplay()
    }
}
