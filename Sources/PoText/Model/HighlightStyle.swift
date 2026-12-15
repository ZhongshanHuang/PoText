import UIKit

extension PoText {
    /// Temporary paint for a pressed fragment. Padding never changes layout or hit testing.
    public struct HighlightStyle: Hashable, Sendable {
        public enum Animation: Hashable, Sendable {
            case none
            case fade(duration: TimeInterval)
        }

        public var foregroundColor: UIColor?
        public var backgroundColor: UIColor?
        public var underline: Decoration?
        public var strikethrough: Decoration?
        public var borderColor: UIColor?
        public var borderWidth: CGFloat = 0
        public var cornerRadius: CGFloat = 3
        public var padding: UIEdgeInsets = .zero
        public var animation: Animation = .fade(duration: 0.12)

        public init() {}

        /// Use the built-in tint even if the label specifies a different default.
        public static let automatic = Self.background(.label.withAlphaComponent(0.14))
        /// Keep the action active without visual feedback.
        public static let none = Self()

        public static func background(_ color: UIColor) -> Self { Self().backgroundColor(color) }
        public static func foreground(_ color: UIColor) -> Self { Self().foregroundColor(color) }
        public static func underline(_ style: NSUnderlineStyle = .single, color: UIColor? = nil) -> Self {
            Self().underline(style, color: color)
        }
        public static func strikethrough(_ style: NSUnderlineStyle = .single, color: UIColor? = nil) -> Self {
            Self().strikethrough(style, color: color)
        }
        public static func border(_ color: UIColor, width: CGFloat = 1) -> Self {
            Self().border(color, width: width)
        }

        private func setting<T>(_ key: WritableKeyPath<Self, T>, _ value: T) -> Self {
            var copy = self
            copy[keyPath: key] = value
            return copy
        }

        public func foregroundColor(_ color: UIColor) -> Self { setting(\.foregroundColor, color) }
        public func backgroundColor(_ color: UIColor) -> Self { setting(\.backgroundColor, color) }
        public func underline(_ style: NSUnderlineStyle = .single, color: UIColor? = nil) -> Self {
            setting(\.underline, .init(style: style, color: color))
        }
        public func strikethrough(_ style: NSUnderlineStyle = .single, color: UIColor? = nil) -> Self {
            setting(\.strikethrough, .init(style: style, color: color))
        }
        public func border(_ color: UIColor, width: CGFloat = 1) -> Self {
            setting(\.borderColor, color).setting(\.borderWidth, width)
        }
        public func cornerRadius(_ radius: CGFloat) -> Self { setting(\.cornerRadius, radius) }
        public func padding(_ insets: UIEdgeInsets) -> Self { setting(\.padding, insets) }
        public func padding(horizontal: CGFloat = 0, vertical: CGFloat = 0) -> Self {
            padding(.init(top: vertical, left: horizontal, bottom: vertical, right: horizontal))
        }
        public func animation(_ value: Animation) -> Self { setting(\.animation, value) }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(foregroundColor)
            hasher.combine(backgroundColor)
            hasher.combine(underline)
            hasher.combine(strikethrough)
            hasher.combine(borderColor)
            hasher.combine(borderWidth)
            hasher.combine(cornerRadius)
            hasher.combine(padding.top)
            hasher.combine(padding.left)
            hasher.combine(padding.bottom)
            hasher.combine(padding.right)
            hasher.combine(animation)
        }
    }
}
