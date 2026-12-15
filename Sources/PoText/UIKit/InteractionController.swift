import UIKit

@MainActor
final class InteractionController {
    private enum State {
        case idle
        case pressing(PoText.Hit, CGPoint)
        case consumed(CGPoint)
    }

    private weak var label: PoLabel?
    private var state = State.idle
    private var timer: Task<Void, Never>?
    private var highlight: HighlightRenderer?

    func begin(_ point: CGPoint, label: PoLabel, snapshot: DisplaySnapshot?) -> Bool {
        cancel()
        guard let snapshot, let hit = snapshot.hitTest(point), let action = hit.action,
              action.tap != nil || action.longPress != nil || (action.link != nil && label.onOpenURL != nil) else { return false }
        self.label = label
        state = .pressing(hit, point)
        highlight = HighlightRenderer(hit: hit, label: label, snapshot: snapshot, point: point)

        if action.longPress != nil {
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
        guard case .pressing(_, let start) = state, let context = activeContext,
              let handler = context.hit.action?.longPress else { return }
        state = .consumed(start)
        handler.perform(context)
    }

    func move(_ point: CGPoint) {
        switch state {
        case .idle: return
        case .pressing(_, let start), .consumed(let start):
            if hypot(point.x - start.x, point.y - start.y) > 9 { cancel() }
        }
    }

    func end() {
        if case .idle = state { return }
        let context = activeContext
        timer?.cancel()
        timer = nil
        state = .idle
        highlight?.release(snapshot: label?.snapshot)
        context?.activate()
    }

    func cancel() {
        timer?.cancel()
        timer = nil
        highlight?.remove()
        highlight = nil
        state = .idle
    }
}

extension PoLabel.ActionContext {
    @MainActor @discardableResult
    func activate() -> Bool {
        if let tap = hit.action?.tap {
            tap.perform(self)
        } else if let url = hit.action?.link, let open = label.onOpenURL {
            open(url)
        } else {
            return false
        }
        return true
    }
}
