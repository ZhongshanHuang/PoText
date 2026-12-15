import UIKit

extension PoLabel {
    public convenience init(_ string: String, engine: PoText.LayoutEngine = .coreText) {
        self.init(PoText(string), engine: engine)
    }
    public convenience init(engine: PoText.LayoutEngine = .coreText, @PoTextBuilder _ content: () -> PoText) {
        self.init(content(), engine: engine)
    }

    public convenience init(_ text: PoText = PoText(), defaultStyle: PoText.Style,
                            engine: PoText.LayoutEngine = .coreText, frame: CGRect = .zero) {
        self.init(text, engine: engine, frame: frame)
        self.defaultStyle = defaultStyle
    }

    public convenience init(_ string: String, defaultStyle: PoText.Style, engine: PoText.LayoutEngine = .coreText) {
        self.init(PoText(string), defaultStyle: defaultStyle, engine: engine)
    }

    public convenience init(defaultStyle: PoText.Style, engine: PoText.LayoutEngine = .coreText,
                            @PoTextBuilder _ content: () -> PoText) {
        self.init(content(), defaultStyle: defaultStyle, engine: engine)
    }

    /// Defaults fill missing attributes. Set a property to nil to clear its override.
    public var font: PoText.Font? {
        get { defaultStyle.typography.font }
        set { defaultStyle.typography.font = newValue }
    }

    public var textColor: UIColor? {
        get { defaultStyle.paint.foreground }
        set { defaultStyle.paint.foreground = newValue }
    }

    public var foregroundStyle: PoText.Fill? {
        get { defaultStyle.paint.foregroundStyle }
        set { defaultStyle.paint.foregroundStyle = newValue }
    }

    /// Fills the text runs, independently of UIView.backgroundColor.
    public var backgroundStyle: PoText.Fill? {
        get { defaultStyle.paint.backgroundStyle }
        set { defaultStyle.paint.backgroundStyle = newValue }
    }

    public var stroke: PoText.Stroke? {
        get { defaultStyle.paint.stroke }
        set { defaultStyle.paint.stroke = newValue }
    }

    public var textAlignment: NSTextAlignment {
        get { defaultStyle.paragraph.alignment ?? .natural }
        set { defaultStyle.paragraph.alignment = newValue }
    }

    @discardableResult public func defaultStyle(_ style: PoText.Style) -> Self { defaultStyle = style; return self }
    @discardableResult public func lineLimit(_ count: Int?) -> Self { lineLimit = count; return self }
    @discardableResult public func preferredMaxLayoutWidth(_ value: CGFloat) -> Self {
        preferredMaxLayoutWidth = value
        return self
    }
    @discardableResult public func alignment(_ value: NSTextAlignment) -> Self { textAlignment = value; return self }
    @discardableResult public func verticalAlignment(_ value: PoText.VerticalAlignment) -> Self { verticalAlignment = value; return self }
    @discardableResult public func font(_ value: PoText.Font) -> Self { font = value; return self }
    @discardableResult public func foregroundColor(_ value: UIColor) -> Self { textColor = value; return self }
    @discardableResult public func foregroundStyle(_ value: PoText.Fill) -> Self { foregroundStyle = value; return self }
    @discardableResult public func backgroundStyle(_ value: PoText.Fill) -> Self { backgroundStyle = value; return self }
    @discardableResult public func stroke(_ value: PoText.Stroke) -> Self { stroke = value; return self }
    @discardableResult public func stroke(width: CGFloat, style: PoText.Fill, mode: PoText.Stroke.Mode) -> Self {
        stroke(.init(width: width, fill: style, mode: mode))
    }
    @discardableResult public func stroke(width: CGFloat, style: PoText.Fill) -> Self {
        defaultStyle = defaultStyle.stroke(width: width, style: style)
        return self
    }
    @discardableResult public func truncation(_ value: PoText.Container.Truncation) -> Self {
        configuration.truncation = value
        return self
    }
}
