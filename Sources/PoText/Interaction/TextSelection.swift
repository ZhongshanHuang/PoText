import UIKit

extension PoLabel {
    /// UTF-16 offsets in the committed source, excluding expansion and truncation tokens.
    public var selectedRange: Range<Int>? { selection?.range }
    public var selectedText: PoText? { selection?.selectedText }

    public func clearSelection() { selection?.clear() }

    func configureSelection() {
        selection?.detach()
        selection = isSelectable || isCopyable ? TextSelection(self) : nil
    }
}

/// Installed only for labels that opt into copy or selection. Selection lives in
/// source coordinates and is discarded when the displayed snapshot changes.
@MainActor
final class TextSelection: NSObject, UIGestureRecognizerDelegate, @MainActor UIEditMenuInteractionDelegate {
    private weak var label: PoLabel?
    private let press = UILongPressGestureRecognizer()
    private let pan = UIPanGestureRecognizer()
    private lazy var menu = UIEditMenuInteraction(delegate: self)
    private var activeMenu: UIEditMenuConfiguration?
    private let highlight = CAShapeLayer()
    private let handles = CAShapeLayer()
    private var start = CGPoint.zero
    private var end = CGPoint.zero
    private var anchor: Range<Int>?
    private var draggingStart = false
    private(set) var range: Range<Int>?

    var selectedText: PoText? {
        guard let range, let source = label?.snapshot?.source else { return nil }
        return source.subtext(in: range)
    }

    init(_ label: PoLabel) {
        self.label = label
        super.init()
        press.addTarget(self, action: #selector(longPress))
        press.delegate = self
        label.addGestureRecognizer(press)
        if label.isSelectable {
            pan.addTarget(self, action: #selector(drag))
            pan.delegate = self
            label.addGestureRecognizer(pan)
        }
        label.addInteraction(menu)
    }

    func detach() {
        clear()
        label?.removeGestureRecognizer(press)
        if pan.view != nil { label?.removeGestureRecognizer(pan) }
        label?.removeInteraction(menu)
    }

    func clear() {
        range = nil
        anchor = nil
        highlight.removeFromSuperlayer()
        handles.removeFromSuperlayer()
        if activeMenu != nil {
            activeMenu = nil
            menu.dismissMenu()
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let label, touch.view === label else { return false }
        let point = touch.location(in: label)
        if gestureRecognizer === pan {
            guard range != nil else { return false }
            let a = hypot(point.x - start.x, point.y - start.y)
            let b = hypot(point.x - end.x, point.y - end.y)
            draggingStart = a <= b
            return min(a, b) <= 22
        }
        guard let hit = label.hitTestText(at: point), hit.position.origin == .source,
              hit.action?.longPress == nil, let snapshot = label.snapshot else { return false }
        return hit.position.offset < snapshot.source.utf16Count
    }

    // A scroll view should win everywhere except the two small handle hit areas.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan, let scroll = otherGestureRecognizer.view as? UIScrollView else { return false }
        return scroll.panGestureRecognizer === otherGestureRecognizer
    }

    @objc private func longPress(_ gesture: UILongPressGestureRecognizer) {
        guard let label else { return }
        let point = gesture.location(in: label)
        switch gesture.state {
        case .began:
            label.interaction.cancel()
            begin(at: point)
        case .changed:
            guard label.isSelectable, let anchor, let other = character(near: point) else { return }
            select(min(anchor.lowerBound, other.lowerBound)..<max(anchor.upperBound, other.upperBound))
        case .ended: present()
        case .failed, .cancelled: clear()
        default: break
        }
    }

    func begin(at point: CGPoint) {
        guard let label, let snapshot = label.snapshot, let hit = snapshot.hitTest(point),
              hit.position.origin == .source, hit.position.offset < snapshot.source.utf16Count,
              hit.action?.longPress == nil else { return }
        let source = snapshot.source
        var initial = 0..<source.utf16Count
        if label.isSelectable {
            let string = source.string as NSString
            let offset = hit.position.offset
            let cluster = string.rangeOfComposedCharacterSequence(at: offset)
            initial = cluster.location..<cluster.upperBound
            // Only inspect the touched line so selecting a word stays local in a long article.
            if let line = snapshot.layout.lines.first(where: { $0.rect.contains(
                CGPoint(x: point.x - snapshot.origin.x, y: point.y - snapshot.origin.y)) }) {
                let visible = snapshot.layout.indexMap.segments.first {
                    $0.start.origin == .source && $0.display.overlaps(line.displayRange) &&
                    ($0.start.offset..<($0.start.offset + $0.display.count)).contains(offset)
                }
                if let visible {
                    let span = visible.display.clamped(to: line.displayRange)
                    let base = visible.start.offset + (span.lowerBound - visible.display.lowerBound)
                    let length = min(span.count, source.utf16Count - base)
                    string.enumerateSubstrings(in: NSRange(location: base, length: length),
                                               options: [.byWords, .substringNotRequired]) { _, word, _, stop in
                        if NSLocationInRange(offset, word) { initial = word.location..<word.upperBound }
                        if word.upperBound > offset { stop.pointee = true }
                    }
                }
            }
        }
        anchor = initial
        select(initial)
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            activeMenu = nil
            menu.dismissMenu()
            label?.interaction.cancel()
            fallthrough
        case .changed, .ended:
            moveHandle(start: draggingStart, to: gesture.location(in: label))
            if gesture.state == .ended { present() }
        case .cancelled: present()
        default: break
        }
    }

    func moveHandle(start: Bool, to point: CGPoint) {
        guard let range, let other = character(near: point) else { return }
        if start, other.lowerBound < range.upperBound { select(other.lowerBound..<range.upperBound) }
        if !start, other.upperBound > range.lowerBound { select(range.lowerBound..<other.upperBound) }
    }

    private func character(near point: CGPoint) -> Range<Int>? {
        guard let snapshot = label?.snapshot, !snapshot.layout.lines.isEmpty else { return nil }
        let layout = snapshot.layout
        let x = point.x - snapshot.origin.x
        let y = point.y - snapshot.origin.y
        let row = min(layout.firstLine(endingAfter: y), layout.lines.count - 1)
        let line = layout.lines[row]
        var distance = CGFloat.infinity
        var offset: Int?
        for fragment in line.fragments {
            for cluster in fragment.clusters {
                let delta = abs(cluster.rect.midX - x)
                guard delta < distance, let pos = layout.indexMap[cluster.range.lowerBound],
                      pos.origin == .source, pos.offset < snapshot.source.utf16Count else { continue }
                distance = delta
                offset = pos.offset
            }
        }
        guard let offset else { return nil }
        let cluster = (snapshot.source.string as NSString).rangeOfComposedCharacterSequence(at: offset)
        return cluster.location..<cluster.upperBound
    }

    private func select(_ value: Range<Int>) {
        guard let label, let snapshot = label.snapshot, range != value else { return }
        let rects = snapshot.layout.rects(forUTF16Range: value).map {
            $0.offsetBy(dx: snapshot.origin.x, dy: snapshot.origin.y)
        }
        guard let first = rects.first, let last = rects.last else { return }
        range = value
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let background = CGMutablePath()
        background.addRects(rects)
        highlight.path = background
        highlight.fillColor = label.tintColor.withAlphaComponent(0.22).cgColor
        label.layer.addSublayer(highlight)
        guard label.isSelectable else { return }
        let path = CGMutablePath()
        func handle(_ x: CGFloat, _ rect: CGRect, top: Bool) -> CGPoint {
            let y = top ? max(4, rect.minY) : min(label.bounds.height - 4, rect.maxY)
            path.addRect(CGRect(x: x - 1, y: rect.minY, width: 2, height: rect.height))
            path.addEllipse(in: CGRect(x: x - 4, y: y - 4, width: 8, height: 8))
            return CGPoint(x: x, y: y)
        }
        start = handle(first.minX, first, top: true)
        end = handle(last.maxX, last, top: false)
        handles.path = path
        handles.fillColor = label.tintColor.cgColor
        label.layer.addSublayer(handles)
    }

    private func present() {
        guard let rect = highlight.path?.boundingBoxOfPath, !rect.isNull else { return }
        let point = CGPoint(x: rect.midX, y: rect.midY)
        let configuration = UIEditMenuConfiguration(identifier: nil, sourcePoint: point)
        activeMenu = configuration
        menu.presentEditMenu(with: configuration)
    }

    // Reserve the selected rows and both handles even when UIKit places the menu below the text.
    func editMenuInteraction(_ interaction: UIEditMenuInteraction,
                             targetRectFor configuration: UIEditMenuConfiguration) -> CGRect {
        highlight.path?.boundingBoxOfPath.insetBy(dx: 0, dy: -8) ?? .null
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
                             suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard let label, let selectedText, let snapshot = label.snapshot else { return nil }
        var items: [UIMenuElement] = [
            UIAction(title: NSLocalizedString("Copy", comment: "Copy selected text"),
                     image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
                UIPasteboard.general.string = selectedText.string
                self?.clear()
            }
        ]
        if label.isSelectable, selectedText.utf16Count < snapshot.source.utf16Count {
            items.append(UIAction(title: NSLocalizedString("Select All", comment: "Select entire text"),
                                  image: UIImage(systemName: "selection.pin.in.out")) { [weak self] _ in
                guard let self, let count = self.label?.snapshot?.source.utf16Count else { return }
                self.select(0..<count)
                self.present()
            })
        }
        return label.editMenuProvider?(selectedText, items) ?? UIMenu(children: items)
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, willDismissMenuFor configuration: UIEditMenuConfiguration,
                             animator: any UIEditMenuInteractionAnimating) {
        // UIKit can begin dismissing on touch-down, before the handle pan recognizes.
        // Let a drag or Select All take ownership before clearing the previous selection.
        animator.addCompletion { [weak self] in
            guard let self, self.activeMenu === configuration else { return }
            self.activeMenu = nil
            self.clear()
        }
    }
}
