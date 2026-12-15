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

    /// Only geometry is reused. Paint, attachments and handlers always come from the current source.
    enum Fit: Equatable, Sendable {
        case original
        case scaled(CGFloat)
        case expanded
    }

    func resolve(_ source: PoText, in container: PoText.Container, engine: PoText.LayoutEngine,
                 environment: PoText.Environment, cached: Fit?, cancellable: Bool)
        -> (text: PoText, container: PoText.Container, fit: Fit) {
        guard !isDefault, let last = source.runs.last else { return (source, container, .original) }

        func scaled(_ scale: CGFloat) -> PoText {
            source.updatingStyle { style in
                let font = (style.typography.font ?? .system(size: 17)).resolve(in: environment.traits)
                style.typography.font = .fixed(font.withSize(max(0.1, font.pointSize * scale)))
            }
        }

        func chooseFit() -> Fit {
            let canExpand = expanded && expansion != nil && (container.lineLimit ?? 0) > 0
            let minimum = minimumScale ?? 1
            let canShrink = minimum < 1 && container.lineLimit == 1 &&
                source.string.rangeOfCharacter(from: .newlines) == nil
            func fits(_ text: PoText) -> Bool {
                engine.fits(text, in: container, environment: environment, cancellable: cancellable)
            }
            guard canExpand || canShrink, !fits(source) else { return .original }
            guard canShrink else { return .expanded }
            guard fits(scaled(minimum)) else { return canExpand ? .expanded : .scaled(minimum) }

            var lower = minimum
            var upper: CGFloat = 1
            for _ in 0..<10 {
                if cancellable && Task.isCancelled { break }
                let mid = (lower + upper) / 2
                if fits(scaled(mid)) { lower = mid } else { upper = mid }
            }
            return .scaled(lower)
        }

        let fit = cached ?? chooseFit()
        var bounds = container
        var content = source
        if case .scaled(let scale) = fit { content = scaled(scale) }
        if let expansion, (container.lineLimit ?? 0) > 0 {
            if fit == .expanded {
                bounds.lineLimit = nil
                if let collapse = expansion.collapse {
                    bounds.truncation = .tail(collapse)
                    content.append(collapse.firstLineToken(inheriting: last.style))
                }
            } else if !expanded {
                bounds.truncation = .tail(expansion.expand)
            }
        }
        return (content, bounds, fit)
    }
}
