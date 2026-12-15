import UIKit

/// One press owns its layers. Nothing here mutates the layout or its bitmap.
@MainActor
final class HighlightRenderer {
    private weak var surface: CALayer?
    private var layers = [CALayer]()
    private var mask: CAShapeLayer?
    private var duration: TimeInterval = 0
    private var patch: CGRect?

    init(hit: PoText.Hit, label: PoLabel, snapshot: DisplaySnapshot, point: CGPoint) {
        let surface = label.textSurface
        self.surface = surface
        let origin = snapshot.origin
        var viewport = label.bounds
        if let window = label.window {
            viewport = viewport.intersection(label.convert(window.bounds, from: window))
        }
        let drawing = HighlightDrawing(layout: snapshot.layout, hit: hit, fallback: label.defaultHighlightStyle,
                                       viewport: viewport.offsetBy(dx: -origin.x, dy: -origin.y))
        guard !drawing.groups.isEmpty else { return }
        let content = snapshot.layout.content(hit.position.origin)
        let style = content.runs[content.runIndex(at: hit.position.offset)].highlightStyle ?? label.defaultHighlightStyle
        if case .fade(let seconds) = style.animation, seconds.isFinite, seconds > 0 {
            duration = seconds
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        if drawing.groups.contains(where: \.needsRedraw) {
            // Align the cutout with the original bitmap's pixel grid. Never allocate
            // a document-sized image for a press on a large tiled label.
            let scale = snapshot.layout.environment.scale
            var box = drawing.bounds.offsetBy(dx: origin.x, dy: origin.y).intersection(viewport)
            if PoText.Renderer.exceedsBitmapLimit(box.size, scale: scale) {
                let radius = 1024 / scale
                box = box.intersection(CGRect(x: point.x - radius, y: point.y - radius,
                                              width: 2 * radius, height: 2 * radius))
            }
            guard !box.isEmpty else { return }
            box = box.applying(.init(scaleX: scale, y: scale)).integral
                .applying(.init(scaleX: 1 / scale, y: 1 / scale))
            guard let image = snapshot.patch(in: box, highlight: drawing) else { return }

            let path = CGMutablePath()
            path.addRect(surface.bounds)
            path.addRect(box.intersection(surface.bounds))
            let cutout = CAShapeLayer()
            cutout.frame = surface.bounds
            cutout.contentsScale = scale
            cutout.fillRule = .evenOdd
            cutout.path = path
            surface.mask = cutout
            mask = cutout
            patch = box
            let layer = CALayer()
            layer.frame = box
            layer.contentsScale = scale
            layer.contents = image
            layers.append(layer)
        } else {
            for group in drawing.groups {
                let layer = CAShapeLayer()
                layer.position = origin
                layer.path = group.path
                layer.fillColor = group.fill
                layer.strokeColor = group.stroke
                layer.lineWidth = group.lineWidth
                layers.append(layer)
            }
        }
        for layer in layers { label.layer.insertSublayer(layer, above: surface) }
    }

    func release(snapshot: DisplaySnapshot?) {
        guard duration > 0, !layers.isEmpty, !UIAccessibility.isReduceMotionEnabled,
              let snapshot else { remove(); return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            Task { @MainActor in self?.remove() }
        }
        defer { CATransaction.commit() }
        for layer in layers {
            // Cross-fade replacement pixels to the original patch while the
            // underlying text is masked. Fading to clear would flash a hole.
            let animation: CABasicAnimation
            if let patch {
                guard let original = snapshot.patch(in: patch, highlight: nil) else { remove(); return }
                animation = CABasicAnimation(keyPath: "contents")
                animation.fromValue = layer.contents
                animation.toValue = original
                layer.contents = original
            } else {
                animation = CABasicAnimation(keyPath: "opacity")
                animation.fromValue = 1
                animation.toValue = 0
                layer.opacity = 0
            }
            animation.duration = duration
            layer.add(animation, forKey: "release")
        }
    }

    func remove() {
        guard !layers.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let mask, surface?.mask === mask { surface?.mask = nil }
        mask = nil
        for layer in layers {
            layer.removeAllAnimations()
            layer.removeFromSuperlayer()
        }
        layers.removeAll()
        CATransaction.commit()
    }
}

private extension DisplaySnapshot {
    func patch(in rect: CGRect, highlight: HighlightDrawing?) -> CGImage? {
        if highlight == nil, let image {
            let pixels = rect.applying(.init(scaleX: image.scale, y: image.scale))
            return image.cgImage?.cropping(to: pixels)
        }
        let metrics: PoText.Renderer.TileMetrics? = switch surface {
        case .tiled(let tile): tile
        case .bitmap(_, let tile): tile
        }
        let offset = CGPoint(x: origin.x - rect.minX, y: origin.y - rect.minY)
        return PoText.Renderer().image(layout, size: rect.size, origin: offset, tile: metrics,
                                       highlight: highlight)?.cgImage
    }
}
