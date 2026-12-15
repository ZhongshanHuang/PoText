import UIKit

@MainActor
protocol EditMenuPresenter: AnyObject {
    func present(in rect: CGRect)
    func dismiss()
    func detach()
}

@MainActor
func makeEditMenuPresenter(for label: PoLabel) -> any EditMenuPresenter {
    if #available(iOS 16.0, *) {
        return ModernEditMenuPresenter(label)
    } else {
        return LegacyEditMenuPresenter(label)
    }
}
