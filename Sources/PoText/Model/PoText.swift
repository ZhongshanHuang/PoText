import UIKit

/// Offsets in runs, hits and source maps always count UTF-16 code units.
public struct PoText: Sendable, PoTextStyling {
    public struct Attachment: Hashable, Sendable {
        public enum Content: Hashable, Sendable {
            case image(UIImage)
            case view(Factory<UIView>)
            case layer(Factory<CALayer>)
            /// Reserves space without mounting an object, e.g. after a Foundation round trip.
            case placeholder
        }

        /// Copies share identity. Each visible occurrence gets its own main-actor object.
        public final class Factory<Object>: Hashable, Sendable {
            let make: @MainActor () -> Object

            public init(_ make: @escaping @MainActor () -> Object) {
                self.make = make
            }

            public static func == (lhs: Factory, rhs: Factory) -> Bool { lhs === rhs }
            public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
        }
        public let content: Content
        public let size: CGSize
        public let alignment: VerticalAlignment

        public init(_ content: Content, size: CGSize, alignment: VerticalAlignment = .center) {
            self.content = content
            self.size = CGSize(width: size.width.isFinite ? max(0, size.width) : 0,
                               height: size.height.isFinite ? max(0, size.height) : 0)
            self.alignment = alignment
        }
    }

    public struct Run: Hashable, Sendable {
        /// Offsets in the source string, in UTF-16 code units.
        public internal(set) var utf16Range: Range<Int>
        public internal(set) var style: Style
        fileprivate var actionStorage = IndirectValue<Action>()
        fileprivate var highlight = IndirectValue<HighlightStyle>()
        private var attachmentStorage = IndirectValue<Attachment>()

        public var action: Action? { actionStorage.value }
        /// A missing style inherits the label's default when pressed.
        public var highlightStyle: HighlightStyle? { highlight.value }
        public var attachment: Attachment? { attachmentStorage.value }

        init(utf16Range: Range<Int>, style: Style, action: Action? = nil, attachment: Attachment? = nil) {
            self.utf16Range = utf16Range
            self.style = style
            actionStorage.value = action
            attachmentStorage.value = attachment
        }
    }

    // String and Array provide copy-on-write. Never normalize the source: offsets
    // from Foundation must survive a round trip, even for decomposed characters.
    public private(set) var string: String
    public private(set) var runs: [Run]
    public var utf16Count: Int { runs.last?.utf16Range.upperBound ?? 0 }

    public init(_ string: String = "", style: Style = .init()) {
        self.string = string
        runs = string.isEmpty ? [] : [Run(utf16Range: 0..<string.utf16.count, style: style)]
    }

    public init(style: Style = .init(), @PoTextBuilder _ builder: () -> PoText) {
        self = builder()
        self = resolvingDefaults(style)
    }

    /// Discard the hard break and subsequent lines. Keep offsets and actions
    /// relative to the original first line, including for an empty first line.
    func firstLineToken(inheriting base: Style) -> Self {
        let end = (string as NSString).rangeOfCharacter(from: .newlines).location
        var value = self
        if end != NSNotFound {
            value.string = (string as NSString).substring(to: end)
            value.runs = Array(runs.prefix { $0.utf16Range.lowerBound < end })
            if let last = value.runs.last {
                value.runs[value.runs.count - 1].utf16Range = last.utf16Range.lowerBound..<end
            }
        }
        var defaults = Style(font: base.typography.font)
        defaults.paint.foregroundStyle = base.paint.foregroundStyle
        return value.resolvingDefaults(defaults)
    }

    init(string: String, runs: [Run]) {
        self.string = string
        self.runs = runs
    }

    public mutating func append(_ fragment: Self) {
        let offset = utf16Count
        string.append(fragment.string)
        for var run in fragment.runs {
            run.utf16Range = (offset + run.utf16Range.lowerBound)..<(offset + run.utf16Range.upperBound)
            if let last = runs.last, last.style == run.style, last.actionStorage == run.actionStorage, last.highlight == run.highlight,
               last.attachment == nil, run.attachment == nil {
                runs[runs.count - 1].utf16Range = last.utf16Range.lowerBound..<run.utf16Range.upperBound
            } else {
                runs.append(run)
            }
        }
    }

    public func updatingStyle(_ update: (inout Style) -> Void) -> Self {
        var copy = self
        for index in copy.runs.indices { update(&copy.runs[index].style) }
        return copy
    }

    public func style(_ style: Style) -> Self { updatingStyle { $0 = $0.overlay(style) } }

    /// Applies to taps, long presses and links in either modifier order.
    public func highlightStyle(_ style: HighlightStyle) -> Self {
        var copy = self
        let shared = IndirectValue<HighlightStyle>.some(style)
        for index in copy.runs.indices { copy.runs[index].highlight = shared }
        return copy
    }

    func updatingAction(_ update: (inout Action) -> Void) -> Self {
        var copy = self
        var actions = IndirectValue<Action>.Transform()
        for index in copy.runs.indices {
            copy.runs[index].actionStorage = actions.apply(runs[index].actionStorage) { input in
                var action = input.value ?? Action()
                update(&action)
                return .some(action)
            }
        }
        return copy
    }

    public static func attachment(_ attachment: Attachment) -> Self {
        Self(string: "\u{fffc}", runs: [Run(utf16Range: 0..<1, style: .init(), attachment: attachment)])
    }

    /// Return a fresh view for each visible occurrence. Layout uses only the supplied size.
    public static func attachment(size: CGSize, alignment: VerticalAlignment = .center,
                                  view: @escaping @MainActor () -> UIView) -> Self {
        attachment(.init(.view(.init(view)), size: size, alignment: alignment))
    }

    /// Return a fresh layer for each visible occurrence.
    public static func attachment(size: CGSize, alignment: VerticalAlignment = .center,
                                  layer: @escaping @MainActor () -> CALayer) -> Self {
        attachment(.init(.layer(.init(layer)), size: size, alignment: alignment))
    }

    public static func attachment(_ image: UIImage, size: CGSize? = nil, alignment: VerticalAlignment = .center) -> Self {
        attachment(.init(.image(image), size: size ?? image.size, alignment: alignment))
    }

    func runIndex(at offset: Int) -> Int {
        var low = 0
        var high = runs.count
        while low < high {
            let mid = (low + high) / 2
            if runs[mid].utf16Range.upperBound <= offset { low = mid + 1 } else { high = mid }
        }
        return low
    }

    // Compare exact code units: canonically equivalent strings may have different
    // UTF-16 cluster boundaries. Changes to handlers or paint alone are cheap.
    func hasSameGeometry(as other: Self) -> Bool {
        string.utf8.elementsEqual(other.string.utf8) && runs.elementsEqual(other.runs) {
            $0.utf16Range == $1.utf16Range && $0.style.hasSameGeometry(as: $1.style) &&
            $0.attachment?.size == $1.attachment?.size && $0.attachment?.alignment == $1.attachment?.alignment
        }
    }
}

@resultBuilder
public enum PoTextBuilder {
    public static func buildExpression(_ text: PoText?) -> PoText { text ?? PoText() }
    public static func buildExpression(_ string: String?) -> PoText { PoText(string ?? "") }
    public static func buildExpression(_ string: Substring) -> PoText { PoText(String(string)) }
    public static func buildExpression(_ text: NSAttributedString) -> PoText { PoText(text) }
    public static func buildExpression(_ text: AttributedString) -> PoText { PoText(text) }
    public static func buildBlock(_ parts: PoText...) -> PoText { buildArray(parts) }
    public static func buildArray(_ parts: [PoText]) -> PoText {
        parts.reduce(into: PoText()) { $0.append($1) }
    }
    public static func buildEither(first: PoText) -> PoText { first }
    public static func buildEither(second: PoText) -> PoText { second }
    public static func buildOptional(_ text: PoText?) -> PoText { text ?? PoText() }
    public static func buildLimitedAvailability(_ text: PoText) -> PoText { text }
}
