import UIKit

@available(iOS 16.0, *)
@MainActor
final class ModernEditMenuPresenter: NSObject, EditMenuPresenter, @MainActor UIEditMenuInteractionDelegate {
    private weak var label: PoLabel?
    private lazy var menu = UIEditMenuInteraction(delegate: self)
    private var activeMenu: UIEditMenuConfiguration?
    private var targetRect = CGRect.null

    init(_ label: PoLabel) {
        self.label = label
        super.init()
        label.addInteraction(menu)
    }

    func present(in rect: CGRect) {
        targetRect = rect
        let point = CGPoint(x: rect.midX, y: rect.midY)
        let configuration = UIEditMenuConfiguration(identifier: nil, sourcePoint: point)
        activeMenu = configuration
        menu.presentEditMenu(with: configuration)
    }

    func dismiss() {
        guard activeMenu != nil else { return }
        activeMenu = nil
        menu.dismissMenu()
    }

    func detach() {
        label?.removeInteraction(menu)
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction,
                             targetRectFor configuration: UIEditMenuConfiguration) -> CGRect {
        targetRect
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration,
                             suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard let label, let selection = label.selection, let selectedText = selection.selectedText else { return nil }
        var items: [UIMenuElement] = [
            UIAction(title: NSLocalizedString("Copy", comment: "Copy selected text"),
                     image: UIImage(systemName: "doc.on.doc")) { [weak selection] _ in
                selection?.copySelection()
            }
        ]
        if selection.canSelectAll {
            items.append(UIAction(title: NSLocalizedString("Select All", comment: "Select entire text"),
                                  image: UIImage(systemName: "selection.pin.in.out")) { [weak selection] _ in
                selection?.selectAll()
            })
        }
        return label.editMenuProvider?(selectedText, items) ?? UIMenu(children: items)
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, willDismissMenuFor configuration: UIEditMenuConfiguration,
                             animator: any UIEditMenuInteractionAnimating) {
        // A handle drag or Select All can replace the menu during dismissal.
        animator.addCompletion { [weak self] in
            guard let self, self.activeMenu === configuration else { return }
            self.activeMenu = nil
            self.label?.clearSelection()
        }
    }
}
