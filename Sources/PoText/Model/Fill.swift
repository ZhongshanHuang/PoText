import UIKit

extension PoText {
    /// The provider can run on a render worker. Use the supplied traits and
    /// capture only values that are safe to share across isolation boundaries.
    public static func dynamicColor(_ provider: @escaping @Sendable (UITraitCollection) -> UIColor) -> UIColor {
        UIColor(dynamicProvider: provider)
    }

    /// Coordinates relative to the fill bounds. The origin is the top left.
    public struct UnitPoint: Hashable, Sendable {
        public let x: CGFloat
        public let y: CGFloat

        public init(x: CGFloat, y: CGFloat) {
            self.x = x.isFinite ? x : 0
            self.y = y.isFinite ? y : 0
        }

        public static let left = Self(x: 0, y: 0.5)
        public static let right = Self(x: 1, y: 0.5)
        public static let top = Self(x: 0.5, y: 0)
        public static let bottom = Self(x: 0.5, y: 1)
        public static let center = Self(x: 0.5, y: 0.5)
        public static let topLeft = Self(x: 0, y: 0)
        public static let topRight = Self(x: 1, y: 0)
        public static let bottomLeft = Self(x: 0, y: 1)
        public static let bottomRight = Self(x: 1, y: 1)
    }

    public enum GradientScope: Hashable, Sendable {
        /// One continuous range with the same fill, including wrapped lines.
        case span
        /// Restart each span at every line break.
        case line
        /// Use the union of all displayed lines, including other styles.
        case text
    }

    public struct GradientStop: Hashable, Sendable {
        public let color: UIColor
        public let location: CGFloat

        public init(color: UIColor, location: CGFloat) {
            self.color = color
            self.location = location.isFinite ? min(1, max(0, location)) : 0
        }

        fileprivate static func evenlySpaced(_ colors: [UIColor]) -> [Self] {
            let steps = CGFloat(max(1, colors.count - 1))
            return colors.enumerated().map { Self(color: $1, location: CGFloat($0) / steps) }
        }
    }

    public struct LinearGradient: Hashable, Sendable {
        public let stops: [GradientStop]
        public let startPoint: UnitPoint
        public let endPoint: UnitPoint
        public let scope: GradientScope

        public init(stops: [GradientStop], startPoint: UnitPoint = .left, endPoint: UnitPoint = .right,
                    scope: GradientScope = .span) {
            self.stops = stops.sorted { $0.location < $1.location }
            self.startPoint = startPoint
            self.endPoint = endPoint
            self.scope = scope
        }

        public init(colors: [UIColor], startPoint: UnitPoint = .left, endPoint: UnitPoint = .right,
                    scope: GradientScope = .span) {
            self.init(stops: GradientStop.evenlySpaced(colors), startPoint: startPoint, endPoint: endPoint, scope: scope)
        }
    }

    public struct RadialGradient: Hashable, Sendable {
        public let stops: [GradientStop]
        public let center: UnitPoint
        /// A fraction of the longer side of the gradient bounds. The gradient is circular.
        public let radius: CGFloat
        public let scope: GradientScope

        public init(stops: [GradientStop], center: UnitPoint = .center, radius: CGFloat = 0.5,
                    scope: GradientScope = .span) {
            self.stops = stops.sorted { $0.location < $1.location }
            self.center = center
            self.radius = radius.isFinite ? max(0, radius) : 0
            self.scope = scope
        }

        public init(colors: [UIColor], center: UnitPoint = .center, radius: CGFloat = 0.5,
                    scope: GradientScope = .span) {
            self.init(stops: GradientStop.evenlySpaced(colors), center: center, radius: radius, scope: scope)
        }
    }

    public enum Fill: Hashable, Sendable {
        case color(UIColor)
        indirect case linearGradient(LinearGradient)
        indirect case radialGradient(RadialGradient)

        public static func linearGradient(colors: [UIColor], startPoint: UnitPoint = .left,
                                          endPoint: UnitPoint = .right, scope: GradientScope = .span) -> Self {
            .linearGradient(.init(colors: colors, startPoint: startPoint, endPoint: endPoint, scope: scope))
        }

        public static func linearGradient(stops: [GradientStop], startPoint: UnitPoint = .left,
                                          endPoint: UnitPoint = .right, scope: GradientScope = .span) -> Self {
            .linearGradient(.init(stops: stops, startPoint: startPoint, endPoint: endPoint, scope: scope))
        }

        public static func radialGradient(colors: [UIColor], center: UnitPoint = .center,
                                          radius: CGFloat = 0.5, scope: GradientScope = .span) -> Self {
            .radialGradient(.init(colors: colors, center: center, radius: radius, scope: scope))
        }

        public static func radialGradient(stops: [GradientStop], center: UnitPoint = .center,
                                          radius: CGFloat = 0.5, scope: GradientScope = .span) -> Self {
            .radialGradient(.init(stops: stops, center: center, radius: radius, scope: scope))
        }

        var scope: GradientScope? {
            switch self {
            case .color: nil
            case .linearGradient(let gradient): gradient.scope
            case .radialGradient(let gradient): gradient.scope
            }
        }

        var solidColor: UIColor? {
            guard case .color(let color) = self else { return nil }
            return color
        }

        var fallbackColor: UIColor {
            switch self {
            case .color(let color): color
            case .linearGradient(let gradient): gradient.stops.first?.color ?? .label
            case .radialGradient(let gradient): gradient.stops.first?.color ?? .label
            }
        }
    }
}
