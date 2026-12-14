import UIKit

@MainActor
final class AttachmentHost {
    @MainActor enum Object {
        case view(UIView)
        case layer(CALayer)

        func place(in parent: UIView, rect: CGRect) {
            switch self {
            case .view(let view):
                if view.superview !== parent { parent.addSubview(view) }
                view.frame = rect
            case .layer(let layer):
                if layer.superlayer !== parent.layer { parent.layer.addSublayer(layer) }
                layer.frame = rect
            }
        }

        func remove(from parent: UIView) {
            switch self {
            case .view(let view):
                if view.superview === parent { view.removeFromSuperview() }
            case .layer(let layer):
                if layer.superlayer === parent.layer { layer.removeFromSuperlayer() }
            }
        }
    }

    private struct Key: Hashable {
        let id: String
        let position: TextPosition
    }

    private var factories: [String: () -> Object] = [:]
    private var mounted: [Key: Object] = [:]

    func register(_ id: String, in parent: UIView, factory: @escaping () -> Object) {
        for key in mounted.keys.filter({ $0.id == id }) {
            mounted.removeValue(forKey: key)?.remove(from: parent)
        }
        factories[id] = factory
    }

    func update(_ snapshot: DisplaySnapshot?, in parent: UIView) {
        var next = [Key: Object]()
        if let snapshot {
            for placement in snapshot.attachments {
                guard case .hosted(let id) = placement.attachment.content else { continue }
                let key = Key(id: id, position: placement.position)
                guard let object = mounted.removeValue(forKey: key) ?? factories[id]?() else { continue }
                object.place(in: parent, rect: placement.rect.offsetBy(dx: snapshot.origin.x, dy: snapshot.origin.y))
                next[key] = object
            }
        }
        for object in mounted.values { object.remove(from: parent) }
        mounted = next
    }
}
