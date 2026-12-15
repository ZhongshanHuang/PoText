import UIKit

// Keep the common paint small. The indirect case allocates only for an actual
// effect. Copies share immutable storage and nested writes replace the value.
enum IndirectEffect<Value: Hashable & Sendable>: Hashable, Sendable {
    case none
    indirect case some(Value)

    init() { self = .none }

    var value: Value? {
        get {
            if case .some(let value) = self { return value }
            return nil
        }
        set { self = newValue.map(Self.some) ?? .none }
    }
}

extension PoText {
    public enum Font: Hashable, Sendable {
        case fixed(UIFont)
        case dynamic(UIFont.TextStyle)

        public static let body = Self.dynamic(.body)
        public static let headline = Self.dynamic(.headline)
        public static func system(size: CGFloat) -> Self { .fixed(.systemFont(ofSize: size)) }
        public static func bold(size: CGFloat) -> Self { .fixed(.boldSystemFont(ofSize: size)) }

        func resolve(in traits: UITraitCollection) -> UIFont {
            switch self {
            case .fixed(let font): font
            case .dynamic(let style): UIFont.preferredFont(forTextStyle: style, compatibleWith: traits)
            }
        }
    }

    public struct Typography: Hashable, Sendable {
        public var font: Font?
        public var kern: CGFloat?
        public var baselineOffset: CGFloat?
        public init() {}
    }

    public struct ParagraphStyle: Hashable, Sendable {
        public var alignment: NSTextAlignment?
        public var wrapsByCharacter: Bool?
        public var lineSpacing: CGFloat?
        public var paragraphSpacing: CGFloat?
        public var lineHeightMultiple: CGFloat?
        public var minimumLineHeight: CGFloat?
        public var maximumLineHeight: CGFloat?
        public var firstLineHeadIndent: CGFloat?
        public var headIndent: CGFloat?
        public var tailIndent: CGFloat?
        public var writingDirection: NSWritingDirection?
        public init() {}
    }

    public struct Decoration: Hashable, Sendable {
        public var style: NSUnderlineStyle
        public var color: UIColor?
    }

    public struct Paint: Hashable, Sendable {
        public var foregroundStyle: Fill?
        /// Returns nil for a gradient. Assigning a color replaces any previous fill.
        public var foreground: UIColor? {
            get { foregroundStyle?.solidColor }
            set { foregroundStyle = newValue.map(Fill.color) }
        }
        public var backgroundStyle: Fill?
        public var background: UIColor? {
            get { backgroundStyle?.solidColor }
            set { backgroundStyle = newValue.map(Fill.color) }
        }
        // Preserve partial Foundation attributes until defaults have been merged.
        fileprivate struct StrokeAttributes: Hashable, Sendable {
            let width: CGFloat?
            let style: Fill?
        }
        fileprivate var strokeStorage = IndirectEffect<StrokeAttributes>()
        /// A complete stroke. Partial overrides remain available via strokeWidth and strokeStyle.
        public var stroke: PoText.Stroke? {
            get {
                guard let width = strokeWidth, let fill = strokeStyle else { return nil }
                return .init(width: width, fill: fill, mode: width.sign == .minus ? .fillAndOutline : .outline)
            }
            set { setStroke(width: newValue?.signedWidth, style: newValue?.fill) }
        }
        public var strokeWidth: CGFloat? {
            get { strokeStorage.value?.width }
            set { setStroke(width: newValue, style: strokeStyle) }
        }
        public var strokeStyle: Fill? {
            get { strokeStorage.value?.style }
            set { setStroke(width: strokeWidth, style: newValue) }
        }
        public var strokeColor: UIColor? {
            get { strokeStyle?.solidColor }
            set { strokeStyle = newValue.map(Fill.color) }
        }
        private var shadowStorage = IndirectEffect<PoText.Shadow>()
        public var shadow: PoText.Shadow? {
            get { shadowStorage.value }
            set { shadowStorage.value = newValue }
        }
        public var underline: Decoration?
        public var strikethrough: Decoration?
        private var borderStorage = IndirectEffect<PoText.Border>()
        public var border: PoText.Border? {
            get { borderStorage.value }
            set { borderStorage.value = newValue }
        }
        private var blockBorderStorage = IndirectEffect<PoText.Border>()
        public var blockBorder: PoText.Border? {
            get { blockBorderStorage.value }
            set { blockBorderStorage.value = newValue }
        }
        public init() {}

        mutating func setStroke(width: CGFloat?, style: Fill?) {
            strokeStorage.value = width == nil && style == nil ? nil : StrokeAttributes(width: width, style: style)
        }

        fileprivate mutating func merge(_ local: Self) {
            if let value = local.foregroundStyle { foregroundStyle = value }
            if let value = local.backgroundStyle { backgroundStyle = value }
            if let stroke = local.strokeStorage.value {
                if let base = strokeStorage.value, stroke.width == nil || stroke.style == nil {
                    setStroke(width: stroke.width ?? base.width, style: stroke.style ?? base.style)
                } else {
                    strokeStorage = local.strokeStorage
                }
            }
            if let value = local.underline { underline = value }
            if let value = local.strikethrough { strikethrough = value }
            if case .some = local.shadowStorage { shadowStorage = local.shadowStorage }
            if case .some = local.borderStorage { borderStorage = local.borderStorage }
            if case .some = local.blockBorderStorage { blockBorderStorage = local.blockBorderStorage }
        }
    }

    public struct Style: Hashable, Sendable {
        public var typography = Typography()
        public var paragraph = ParagraphStyle()
        public var paint = Paint()

        public init(font: Font? = nil, color: UIColor? = nil) {
            typography.font = font
            paint.foreground = color
        }

        public static let body = Self(font: .body, color: .label)
        public static let headline = Self(font: .headline, color: .label)

        /// A missing property inherits the corresponding base value, including within paragraphs.
        func overlay(_ local: Self) -> Self {
            var result = self
            if let value = local.typography.font { result.typography.font = value }
            if let value = local.typography.kern { result.typography.kern = value }
            if let value = local.typography.baselineOffset { result.typography.baselineOffset = value }
            if let value = local.paragraph.alignment { result.paragraph.alignment = value }
            if let value = local.paragraph.wrapsByCharacter { result.paragraph.wrapsByCharacter = value }
            if let value = local.paragraph.lineSpacing { result.paragraph.lineSpacing = value }
            if let value = local.paragraph.paragraphSpacing { result.paragraph.paragraphSpacing = value }
            if let value = local.paragraph.lineHeightMultiple { result.paragraph.lineHeightMultiple = value }
            if let value = local.paragraph.minimumLineHeight { result.paragraph.minimumLineHeight = value }
            if let value = local.paragraph.maximumLineHeight { result.paragraph.maximumLineHeight = value }
            if let value = local.paragraph.firstLineHeadIndent { result.paragraph.firstLineHeadIndent = value }
            if let value = local.paragraph.headIndent { result.paragraph.headIndent = value }
            if let value = local.paragraph.tailIndent { result.paragraph.tailIndent = value }
            if let value = local.paragraph.writingDirection { result.paragraph.writingDirection = value }
            result.paint.merge(local.paint)
            return result
        }
    }
}

/// Shared modifiers for a reusable style and a styled fragment.
public protocol PoTextStyling {
    func updatingStyle(_ update: (inout PoText.Style) -> Void) -> Self
}

extension PoText.Style: PoTextStyling {
    public func updatingStyle(_ update: (inout Self) -> Void) -> Self {
        var copy = self
        update(&copy)
        return copy
    }
}

extension PoTextStyling {
    public func font(_ font: PoText.Font) -> Self { updatingStyle { $0.typography.font = font } }
    public func font(_ font: UIFont) -> Self { self.font(.fixed(font)) }
    public func kern(_ value: CGFloat) -> Self { updatingStyle { $0.typography.kern = value } }
    public func baselineOffset(_ value: CGFloat) -> Self { updatingStyle { $0.typography.baselineOffset = value } }
    public func foregroundColor(_ color: UIColor) -> Self { updatingStyle { $0.paint.foreground = color } }
    public func foregroundStyle(_ fill: PoText.Fill) -> Self { updatingStyle { $0.paint.foregroundStyle = fill } }
    public func backgroundColor(_ color: UIColor) -> Self { updatingStyle { $0.paint.background = color } }
    public func backgroundStyle(_ fill: PoText.Fill) -> Self { updatingStyle { $0.paint.backgroundStyle = fill } }
    public func lineSpacing(_ value: CGFloat) -> Self { updatingStyle { $0.paragraph.lineSpacing = value } }
    public func lineHeight(_ value: CGFloat) -> Self {
        updatingStyle {
            $0.paragraph.minimumLineHeight = value
            $0.paragraph.maximumLineHeight = value
        }
    }
    public func paragraphSpacing(_ value: CGFloat) -> Self { updatingStyle { $0.paragraph.paragraphSpacing = value } }
    public func lineHeightMultiple(_ value: CGFloat) -> Self { updatingStyle { $0.paragraph.lineHeightMultiple = value } }
    public func minimumLineHeight(_ value: CGFloat) -> Self { updatingStyle { $0.paragraph.minimumLineHeight = value } }
    public func maximumLineHeight(_ value: CGFloat) -> Self { updatingStyle { $0.paragraph.maximumLineHeight = value } }
    public func firstLineHeadIndent(_ value: CGFloat) -> Self { updatingStyle { $0.paragraph.firstLineHeadIndent = value } }
    public func headIndent(_ value: CGFloat) -> Self { updatingStyle { $0.paragraph.headIndent = value } }
    public func tailIndent(_ value: CGFloat) -> Self { updatingStyle { $0.paragraph.tailIndent = value } }
    public func alignment(_ value: NSTextAlignment) -> Self { updatingStyle { $0.paragraph.alignment = value } }
    public func underline(_ style: NSUnderlineStyle = .single, color: UIColor? = nil) -> Self {
        updatingStyle { $0.paint.underline = .init(style: style, color: color) }
    }
    public func strikethrough(_ style: NSUnderlineStyle = .single, color: UIColor? = nil) -> Self {
        updatingStyle { $0.paint.strikethrough = .init(style: style, color: color) }
    }
    public func stroke(_ stroke: PoText.Stroke) -> Self {
        self.stroke(width: stroke.signedWidth, style: stroke.fill)
    }
    /// Width is a percentage of the font size. The mode determines whether to fill.
    public func stroke(width: CGFloat, style: PoText.Fill, mode: PoText.Stroke.Mode) -> Self {
        stroke(.init(width: width, fill: style, mode: mode))
    }
    public func stroke(width: CGFloat, color: UIColor) -> Self {
        stroke(width: width, style: .color(color))
    }
    /// Positive widths draw only the outline. Negative widths also draw the foreground.
    public func stroke(width: CGFloat, style: PoText.Fill) -> Self {
        let shared = IndirectEffect<PoText.Paint.StrokeAttributes>.some(.init(width: width, style: style))
        return updatingStyle { $0.paint.strokeStorage = shared }
    }
    public func shadow(_ shadow: PoText.Shadow) -> Self {
        updatingStyle { $0.paint.shadow = shadow }
    }
    public func shadow(color: UIColor, offset: CGSize, blur: CGFloat) -> Self {
        shadow(PoText.Shadow(color: color, offset: offset, blur: blur))
    }
    public func textBorder(_ border: PoText.Border) -> Self { updatingStyle { $0.paint.border = border } }
    public func textBlockBorder(_ border: PoText.Border) -> Self { updatingStyle { $0.paint.blockBorder = border } }
}
