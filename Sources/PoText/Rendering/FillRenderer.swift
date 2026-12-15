import UIKit

/// Core Graphics gradients stay local to one drawing pass, including concurrent tiles.
struct FillRenderer {
    private let traits: UITraitCollection
    private let plan: GradientPlan?
    private var cache = [[PoText.GradientStop]: CGGradient]()

    init(_ snapshot: RenderPlan) {
        traits = snapshot.layout.environment.traits
        plan = snapshot.gradients
    }

    mutating func region(for fill: PoText.Fill?, at offset: Int, channel: GradientPlan.Channel) -> Region? {
        guard let fill, fill.scope != nil else { return nil }
        guard let bounds = plan?[offset, channel], !bounds.isNull else { return nil }
        func point(_ unit: PoText.UnitPoint) -> CGPoint {
            CGPoint(x: bounds.minX + unit.x * bounds.width, y: bounds.minY + unit.y * bounds.height)
        }

        let stops: [PoText.GradientStop]
        let geometry: Region.Geometry
        switch fill {
        case .color: return nil
        case .linearGradient(let linear):
            let start = point(linear.startPoint)
            let end = point(linear.endPoint)
            guard start != end, start.x.isFinite, start.y.isFinite, end.x.isFinite, end.y.isFinite else { return nil }
            geometry = .linear(start, end)
            stops = linear.stops
        case .radialGradient(let radial):
            let center = point(radial.center)
            let radius = radial.radius * max(bounds.width, bounds.height)
            guard center.x.isFinite, center.y.isFinite, radius.isFinite, radius > 0 else { return nil }
            geometry = .radial(center, radius)
            stops = radial.stops
        }
        if let gradient = cache[stops] { return Region(geometry: geometry, gradient: gradient) }
        guard let gradient = resolve(stops) else { return nil }
        cache[stops] = gradient
        return Region(geometry: geometry, gradient: gradient)
    }

    private func resolve(_ stops: [PoText.GradientStop]) -> CGGradient? {
        guard stops.count > 1, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var colors = [CGColor]()
        for stop in stops {
            let color = stop.color.resolvedColor(with: traits).cgColor
            guard let converted = color.converted(to: space, intent: .defaultIntent, options: nil) else { return nil }
            colors.append(converted)
        }
        return CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops.map(\.location))
    }

    struct Region {
        enum Geometry {
            case linear(CGPoint, CGPoint)
            case radial(CGPoint, CGFloat)
        }
        let geometry: Geometry
        let gradient: CGGradient

        /// Backgrounds use layout coordinates. Glyphs use a positive-up baseline.
        func draw(in context: CGContext, line: PoText.Line? = nil) {
            func local(_ point: CGPoint) -> CGPoint {
                guard let line else { return point }
                return CGPoint(x: point.x - line.rect.minX, y: line.baseline - point.y)
            }
            let options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            switch geometry {
            case .linear(let start, let end):
                context.drawLinearGradient(gradient, start: local(start), end: local(end), options: options)
            case .radial(let center, let radius):
                let origin = local(center)
                context.drawRadialGradient(gradient, startCenter: origin, startRadius: 0,
                                           endCenter: origin, endRadius: radius, options: options)
            }
        }
    }

    mutating func drawBackground(_ fill: PoText.Fill, fragment: GlyphFragment, line: PoText.Line,
                                 in context: CGContext) {
        let rect = fragment.rect.intersection(line.rect)
        guard !rect.isEmpty else { return }
        context.saveGState()
        defer { context.restoreGState() }
        // Use the same pixel edges for solid, fallback and gradient backgrounds.
        context.setShouldAntialias(false)
        guard let region = region(for: fill, at: fragment.range.lowerBound, channel: .background) else {
            context.setFillColor(fill.fallbackColor.cgColor)
            context.fill(rect)
            return
        }
        context.clip(to: rect)
        region.draw(in: context)
    }
}
