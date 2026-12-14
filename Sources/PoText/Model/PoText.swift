import UIKit

/// Offsets in runs, hits and source maps always count UTF-16 code units.
public struct PoText: Sendable, PoTextStyling {
    public struct Action: Hashable, Sendable, ExpressibleByStringLiteral {
        public let id: String
        public init(_ id: String) { self.id = id }
        public init(stringLiteral value: String) { self.id = value }
    }

    public struct Attachment: Hashable, Sendable {
        public enum Content: Hashable, Sendable {
            case image(UIImage)
            case hosted(String)
        }
        public let content: Content
        public let size: CGSize
        public let alignment: TextVerticalAlignment

        public init(_ content: Content, size: CGSize, alignment: TextVerticalAlignment = .center) {
            self.content = content
            self.size = CGSize(width: size.width.isFinite ? max(0, size.width) : 0,
                               height: size.height.isFinite ? max(0, size.height) : 0)
            self.alignment = alignment
        }
    }

    public struct Run: Hashable, Sendable {
        public internal(set) var range: Range<Int>
        public internal(set) var style: Style
        public internal(set) var action: Action?
        public internal(set) var attachment: Attachment?
    }

    // String and Array provide copy-on-write. Never normalize the source: offsets
    // from Foundation must survive a round trip, even for decomposed characters.
    public private(set) var string: String
    public private(set) var runs: [Run]
    public var length: Int { runs.last?.range.upperBound ?? 0 }

    public init(_ string: String = "", style: Style = .init()) {
        self.string = string
        runs = string.isEmpty ? [] : [Run(range: 0..<string.utf16.count, style: style)]
    }

    public init(style: Style = .init(), @PoTextBuilder _ builder: () -> PoText) {
        self = builder()
        if style != Style() { self = updatingStyle { $0 = style.overlay($0) } }
    }

    init(string: String, runs: [Run]) {
        self.string = string
        self.runs = runs
    }

    public mutating func append(_ fragment: Self) {
        let offset = length
        string.append(fragment.string)
        for var run in fragment.runs {
            run.range = (offset + run.range.lowerBound)..<(offset + run.range.upperBound)
            if let last = runs.last, last.style == run.style, last.action == run.action,
               last.attachment == nil, run.attachment == nil {
                runs[runs.count - 1].range = last.range.lowerBound..<run.range.upperBound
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

    public func action(_ action: Action) -> Self {
        var copy = self
        for index in copy.runs.indices { copy.runs[index].action = action }
        return copy
    }

    public static func attachment(_ attachment: Attachment) -> Self {
        var text = Self("\u{fffc}")
        text.runs[0].attachment = attachment
        return text
    }

    public static func attachment(id: String, size: CGSize, alignment: TextVerticalAlignment = .center) -> Self {
        attachment(.init(.hosted(id), size: size, alignment: alignment))
    }

    public static func attachment(_ image: UIImage, size: CGSize? = nil, alignment: TextVerticalAlignment = .center) -> Self {
        attachment(.init(.image(image), size: size ?? image.size, alignment: alignment))
    }

    func runIndex(at offset: Int) -> Int {
        var low = 0
        var high = runs.count
        while low < high {
            let mid = (low + high) / 2
            if runs[mid].range.upperBound <= offset { low = mid + 1 } else { high = mid }
        }
        return low
    }

    // Compare exact code units: canonically equivalent strings may have different
    // UTF-16 cluster boundaries. Changes to action IDs or paint alone are cheap.
    func hasSameGeometry(as other: Self) -> Bool {
        string.utf8.elementsEqual(other.string.utf8) && runs.elementsEqual(other.runs) {
            $0.range == $1.range && $0.style.typography == $1.style.typography &&
            $0.style.paragraph == $1.style.paragraph &&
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
