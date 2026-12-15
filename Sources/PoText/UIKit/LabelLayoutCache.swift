import UIKit

/// A constrained layout can answer an unconstrained size query only when
/// the height did not hide content. Measurement never replaces a snapshot.
struct LabelLayoutCache {
    private var layout: PoText.Layout?
    private var layoutFit: LabelPresentation.Fit = .original
    var measurement: (width: CGFloat, size: CGSize, fit: LabelPresentation.Fit)?

    // Fit probes ignore height. Keep the decision with each width even when
    // Auto Layout asks about another width while rendering is in flight.
    func fit(for width: CGFloat) -> LabelPresentation.Fit? {
        if let measurement, measurement.width == width { return measurement.fit }
        return layout?.container.width == width ? layoutFit : nil
    }

    mutating func record(_ snapshot: DisplaySnapshot?) {
        layout = snapshot?.layout
        layoutFit = snapshot?.fit ?? .original
    }

    func measuredSize(for width: CGFloat) -> CGSize? {
        if let measurement, measurement.width == width { return measurement.size }
        guard let layout, layout.container.width == width,
              !layout.isTruncated || layout.container.height.isInfinite else { return nil }
        return layout.size
    }

    func reusableLayout(for size: CGSize) -> PoText.Layout? {
        guard let layout, layout.container.width == size.width,
              layout.container.height == size.height ||
              (layout.size.height <= size.height && (layout.container.height.isInfinite || !layout.isTruncated))
        else { return nil }
        return layout
    }

    mutating func adopt(_ value: PoText.Layout, engine: PoText.LayoutEngine,
                        defaults: PoText.Style, environment: PoText.Environment) {
        let previous = value.environment
        guard value.engine == engine, previous.scale == environment.scale,
              previous.traits.preferredContentSizeCategory == environment.traits.preferredContentSizeCategory,
              previous.traits.legibilityWeight == environment.traits.legibilityWeight else { return }
        if !defaults.hasSameGeometry(as: .init()) {
            for run in value.text.runs {
                let resolved = defaults.overlay(run.style)
                guard resolved.hasSameGeometry(as: run.style) else { return }
            }
        }
        layout = value
        layoutFit = .original
    }
}
