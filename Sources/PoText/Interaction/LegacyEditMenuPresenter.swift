import Dispatch
import UIKit

/// UIMenuController sends standard editing actions to the first responder.
extension PoLabel {
    public override var canBecomeFirstResponder: Bool {
        if #unavailable(iOS 16.0) { return selectedRange != nil }
        return super.canBecomeFirstResponder
    }

    public override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(UIResponderStandardEditActions.copy(_:)) {
            return isFirstResponder && selectedRange != nil
        }
        if action == #selector(UIResponderStandardEditActions.selectAll(_:)) {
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

@available(iOS, deprecated: 16.0)
@MainActor
final class LegacyEditMenuPresenter: NSObject, EditMenuPresenter {
    private weak var label: PoLabel?
    private var active = false
    private var revision: UInt = 0

    init(_ label: PoLabel) {
        self.label = label
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(didHideMenu(_:)),
                                               name: UIMenuController.didHideMenuNotification, object: nil)
    }

    func present(in rect: CGRect) {
        guard let label, label.isFirstResponder || label.becomeFirstResponder() else { return }
        revision &+= 1
        let current = revision
        active = true
        // Finish dispatching Select All before presenting the updated menu.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.active, self.revision == current, let label = self.label,
                  label.isFirstResponder, label.selectedRange != nil else { return }
            UIMenuController.shared.showMenu(from: label, rect: rect)
        }
    }

    func dismiss() {
        guard active else { return }
        active = false
        guard let label, label.isFirstResponder else { return }
        UIMenuController.shared.hideMenu(from: label)
        label.resignFirstResponder()
    }

    func detach() {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func didHideMenu(_ notification: Notification) {
        guard active else { return }
        let current = revision
        DispatchQueue.main.async { [weak self] in
            guard let self, self.active, self.revision == current, let label = self.label else { return }
            // The controller is shared. A new selection can already have its own menu.
            if label.isFirstResponder && UIMenuController.shared.isMenuVisible { return }
            label.clearSelection()
        }
    }
}
