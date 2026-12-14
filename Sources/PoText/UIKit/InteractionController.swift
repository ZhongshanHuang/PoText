import UIKit

@MainActor
final class InteractionController {
    typealias Handler = @MainActor (PoLabel.ActionContext) -> Void
    var taps: [PoText.Action: Handler] = [:]
    var longPresses: [PoText.Action: Handler] = [:]
    var highlightColors: [PoText.Action: UIColor] = [:]

    private enum State {
        case idle
        case pressing(TextHit, CGPoint)
        case consumed
    }

    private weak var label: PoLabel?
    private var state = State.idle
    private var timer: Task<Void, Never>?
    private let highlight = CAShapeLayer()

    func begin(_ point: CGPoint, label: PoLabel, snapshot: DisplaySnapshot?) -> Bool {
        cancel()
        guard let snapshot, let hit = snapshot.hitTest(point), let action = hit.action,
              taps[action] != nil || longPresses[action] != nil else { return false }
        self.label = label
        state = .pressing(hit, point)
        let path = CGMutablePath()
        for rect in snapshot.layout.rects(for: hit.range, in: hit.position.origin) {
            path.addRoundedRect(in: rect.offsetBy(dx: snapshot.origin.x, dy: snapshot.origin.y),
                                cornerWidth: 3, cornerHeight: 3)
        }
        highlight.path = path
        highlight.fillColor = (highlightColors[action] ?? UIColor.label.withAlphaComponent(0.14)).cgColor
        label.layer.addSublayer(highlight)

        if longPresses[action] != nil {
            timer = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled else { return }
                self?.fireLongPress()
            }
        }
        return true
    }

    private var activeContext: PoLabel.ActionContext? {
        guard case .pressing(let hit, _) = state, let label, let layout = label.displayedLayout else { return nil }
        return .init(label: label, hit: hit, text: layout.content(hit.position.origin))
    }

    func fireLongPress() {
        guard let context = activeContext, let action = context.hit.action else { return }
        state = .consumed
        longPresses[action]?(context)
    }

    func move(_ point: CGPoint) {
        guard case .pressing(_, let start) = state else { return }
        if hypot(point.x - start.x, point.y - start.y) > 9 { cancel() }
    }

    func end() {
        guard let context = activeContext, let action = context.hit.action else {
            cancel()
            return
        }
        cancel()
        taps[action]?(context)
    }

    func cancel() {
        timer?.cancel()
        timer = nil
        highlight.removeFromSuperlayer()
        state = .idle
    }
}
