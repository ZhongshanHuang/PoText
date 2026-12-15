import UIKit

/// The same paragraph state drives measurement, layout and pagination.
/// A candidate can be reshaped for exclusions before it is consumed.
struct LineCursor {
    struct Margins {
        let left: CGFloat
        let right: CGFloat
        let availableWidth: CGFloat
    }

    private var firstLine = true
    private let input: TypesettingInput
    private(set) var offset = 0
    private(set) var paragraph: PoText.ParagraphStyle
    private(set) var spacing: CGFloat = 0
    private(set) var shouldJustify = false

    init(_ input: TypesettingInput) {
        self.input = input
        paragraph = input.text.utf16Count > 0 ? input.style(at: 0).paragraph : .init()
    }

    // A positive tail indent is a position from the leading edge. A negative
    // value reserves space at the trailing edge, including during measurement.
    func margins(in width: CGFloat) -> Margins {
        let head = (firstLine ? paragraph.firstLineHeadIndent : paragraph.headIndent) ?? 0
        let tail = paragraph.tailIndent ?? 0
        let leading = head.isFinite ? max(0, head) : 0
        let trailing = tail.isFinite ? max(0, -tail) : 0
        let end = tail > 0 ? min(width, tail) : width
        let available = max(0, end - leading - trailing)
        return paragraph.writingDirection == .rightToLeft
            ? Margins(left: width - end + trailing, right: leading, availableWidth: available)
            : Margins(left: leading, right: trailing, availableWidth: available)
    }

    func line(using typesetter: any LineTypesetter, width: CGFloat) -> any ShapedLine {
        typesetter.line(at: offset, width: width, byCharacter: paragraph.wrapsByCharacter == true)
    }

    func needsFullInput(_ line: any ShapedLine, length: Int) -> Bool {
        length < input.text.utf16Count && (line.length == 0 || offset + 2 * line.length >= length)
    }

    mutating func advance(_ line: any ShapedLine) {
        offset += line.length
        let ended = (CharacterSet.newlines as NSCharacterSet).characterIsMember(input.string.character(at: offset - 1))
        firstLine = ended
        shouldJustify = paragraph.alignment == .justified && !ended && offset < input.text.utf16Count
        spacing = paragraph.spacing(afterParagraph: ended)
        if ended && offset < input.text.utf16Count { paragraph = input.style(at: offset).paragraph }
    }
}

extension ShapedLine {
    func exceeds(width limit: CGFloat) -> Bool { width > limit + 0.001 }
}
