import Foundation

extension PoText {
    /// Indices must belong to this string. Invalid UTF-16 boundaries yield empty text.
    public func subtext(in range: Range<String.Index>) -> Self {
        subtext(in: offsets(range))
    }

    /// UTF-16 offsets, as returned by Page and Hit. Never split a Character.
    public func subtext(in range: Range<Int>) -> Self {
        guard let indices = indices(for: range) else { return Self() }
        return slice(indices)
    }

    public func applying(in range: Range<String.Index>, _ transform: (Self) -> Self) -> Self {
        applying(in: offsets(range), transform)
    }

    /// An invalid range leaves the original unchanged. An empty range allows insertion.
    public func applying(in range: Range<Int>, _ transform: (Self) -> Self) -> Self {
        guard let indices = indices(for: range) else { return self }
        return editing([indices], transform)
    }

    /// Transform nonoverlapping occurrences in source order, including matches across runs.
    public func matching(_ literal: String, _ transform: (Self) -> Self) -> Self {
        guard !literal.isEmpty else { return self }
        let source = string as NSString
        var ranges = [Range<String.Index>]()
        var start = 0
        while start < source.length {
            let remaining = NSRange(location: start, length: source.length - start)
            let match = source.range(of: literal, options: [], range: remaining)
            guard match.location != NSNotFound, match.length > 0 else { break }
            // Foundation can find a scalar inside an extended grapheme cluster.
            if let range = indices(for: match.location..<match.upperBound) { ranges.append(range) }
            start = match.upperBound
        }
        return editing(ranges, transform)
    }

    /// Zero-width matches and matches splitting a Character are skipped.
    @available(iOS 16.0, *)
    public func matching<Output>(_ pattern: Regex<Output>, _ transform: (Self) -> Self) -> Self {
        editing(string.ranges(of: pattern).filter {
            !$0.isEmpty && $0.lowerBound.samePosition(in: string) != nil && $0.upperBound.samePosition(in: string) != nil
        }, transform)
    }

    public func replacing(_ literal: String, @PoTextBuilder with replacement: () -> Self) -> Self {
        matching(literal) { _ in replacement() }
    }

    @available(iOS 16.0, *)
    public func replacing<Output>(_ pattern: Regex<Output>, @PoTextBuilder with replacement: () -> Self) -> Self {
        matching(pattern) { _ in replacement() }
    }

    public func replacing(in range: Range<Int>, @PoTextBuilder with replacement: () -> Self) -> Self {
        applying(in: range) { _ in replacement() }
    }

    public func replacing(in range: Range<String.Index>, @PoTextBuilder with replacement: () -> Self) -> Self {
        applying(in: range) { _ in replacement() }
    }

    private func offsets(_ range: Range<String.Index>) -> Range<Int> {
        range.lowerBound.utf16Offset(in: string)..<range.upperBound.utf16Offset(in: string)
    }

    private func indices(for range: Range<Int>) -> Range<String.Index>? {
        guard range.lowerBound >= 0, range.upperBound <= utf16Count else { return nil }
        guard let start = String.Index(utf16Offset: range.lowerBound, in: string).samePosition(in: string),
              let end = String.Index(utf16Offset: range.upperBound, in: string).samePosition(in: string)
        else { return nil }
        return start..<end
    }

    private func slice(_ indices: Range<String.Index>) -> Self {
        guard !indices.isEmpty else { return Self() }
        if indices == string.startIndex..<string.endIndex { return self }
        let range = offsets(indices)
        var fragments = [Run]()
        for var run in runs[runIndex(at: range.lowerBound)...] {
            guard run.utf16Range.lowerBound < range.upperBound else { break }
            let overlap = run.utf16Range.clamped(to: range)
            let start = overlap.lowerBound - range.lowerBound
            run.utf16Range = start..<(start + overlap.count)
            fragments.append(run)
        }
        return Self(string: String(string[indices]), runs: fragments)
    }

    private func editing(_ ranges: [Range<String.Index>], _ transform: (Self) -> Self) -> Self {
        guard !ranges.isEmpty else { return self }
        var result = Self()
        var cursor = string.startIndex
        for range in ranges {
            result.append(slice(cursor..<range.lowerBound))
            result.append(transform(slice(range)))
            cursor = range.upperBound
        }
        result.append(slice(cursor..<string.endIndex))
        return result
    }
}
