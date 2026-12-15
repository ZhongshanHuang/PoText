import UIKit

extension PoLabel {
    public struct ActionContext {
        public let label: PoLabel
        public let hit: PoText.Hit
        public let text: PoText
        public var selectedString: String { (text.string as NSString).substring(with: NSRange(hit.utf16Range)) }
    }

    public func hitTestText(at point: CGPoint) -> PoText.Hit? { snapshot?.hitTest(point) }

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let point = touches.first?.location(in: self) {
            trackingAction = interaction.begin(point, label: self, snapshot: snapshot)
        }
        if !trackingAction { super.touchesBegan(touches, with: event) }
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard trackingAction else { super.touchesMoved(touches, with: event); return }
        if let point = touches.first?.location(in: self) { interaction.move(point) }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard trackingAction else { super.touchesEnded(touches, with: event); return }
        trackingAction = false
        interaction.end()
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard trackingAction else { super.touchesCancelled(touches, with: event); return }
        trackingAction = false
        interaction.cancel()
    }
}
