import UIKit

extension PoLabel {
    /// Replaces the collapsed tail token without changing the label's source or configuration.
    public struct Expansion: Sendable {
        let expand: PoText
        let collapse: PoText?

        /// Omit `collapse` to show only the original content after expansion.
        public init(expand: PoText, collapse: PoText? = nil) {
            self.expand = expand.onTap { $0.label.isExpanded = true }
            self.collapse = collapse?.onTap { $0.label.isExpanded = false }
        }
    }
}

/// Both size queries and asynchronous display derive the same presentation from the source.
struct LabelPresentation: Sendable {
    let expansion: PoLabel.Expansion?
    let expanded: Bool
    let minimumScale: CGFloat?

    var isDefault: Bool { expansion == nil && minimumScale == nil }

    func resolve(_ source: PoText, in container: PoText.Container, engine: PoText.LayoutEngine,
                 environment: PoText.Environment, cancellable: Bool) -> (PoText, PoText.Container) {
        guard !isDefault, let last = source.runs.last else { return (source, container) }
        var content = source
        var bounds = container
        var probe = container
        probe.height = .infinity
        probe.truncation = .clip
        let builder = LayoutBuilder(engine: engine, container: probe, cancellable: cancellable)
        func fits(_ value: PoText) -> Bool {
            !builder.make(value, environment: environment, measuring: true).isTruncated
        }
        if let minimumScale, container.lineLimit == 1, minimumScale < 1,
           source.string.rangeOfCharacter(from: .newlines) == nil, !fits(source) {
            func scaled(_ scale: CGFloat) -> PoText {
                source.updatingStyle { style in
                    let font = (style.typography.font ?? .system(size: 17)).resolve(in: environment.traits)
                    style.typography.font = .fixed(font.withSize(max(0.1, font.pointSize * scale)))
                }
            }
            var lower = minimumScale
            var upper: CGFloat = 1
            content = scaled(lower)
            if fits(content) {
                for _ in 0..<10 {
                    if cancellable && Task.isCancelled { break }
                    let mid = (lower + upper) / 2
                    let candidate = scaled(mid)
                    if fits(candidate) {
                        lower = mid
                        content = candidate
                    } else {
                        upper = mid
                    }
                }
            }
        }
        if let expansion, let limit = container.lineLimit, limit > 0 {
            if !expanded {
                bounds.truncation = .tail(expansion.expand)
            } else if !fits(content) {
                bounds.lineLimit = nil
                content = source
                if let collapse = expansion.collapse {
                    bounds.truncation = .tail(collapse)
                    content.append(collapse.firstLineToken(inheriting: last.style))
                }
            }
        }
        return (content, bounds)
    }
}
