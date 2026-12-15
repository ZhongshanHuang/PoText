import UIKit

extension PoLabel {
    /// Customize the selection menu. On iOS 15 the label offers the system Copy and Select All actions.
    @available(iOS 16.0, *)
    public var editMenuProvider: (@MainActor (PoText, [UIMenuElement]) -> UIMenu)? {
        get { menuProvider }
        set { menuProvider = newValue }
    }

    /// UTF-16 offsets in the committed source, excluding expansion and truncation tokens.
    public var selectedRange: Range<Int>? { selection?.range }
    public var selectedText: PoText? { selection?.selectedText }

    public func clearSelection() { selection?.clear() }

    func configureSelection() {
        selection?.detach()
        selection = isSelectable || isCopyable ? TextSelection(self) : nil
    }

    // UIMenuController sends editing actions to the first responder.
    public override var canBecomeFirstResponder: Bool {
        if #unavailable(iOS 16.0) { return selectedRange != nil }
        return super.canBecomeFirstResponder
    }

    public override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(PoLabel.copy(_:)) {
            return isFirstResponder && selectedRange != nil
        }
        if action == #selector(PoLabel.selectAll(_:)) {
            return isFirstResponder && selection?.canSelectAll == true
        }
        return super.canPerformAction(action, withSender: sender)
    }

    public override func copy(_ sender: Any?) {
        selection?.copySelection()
    }

    public override func selectAll(_ sender: Any?) {
        selection?.selectAll()
    }
}
