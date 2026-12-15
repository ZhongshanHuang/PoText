import UIKit

struct RenderRequest: Sendable {
    let engine: PoText.LayoutEngine
    let text: PoText
    let defaults: PoText.Style
    let container: PoText.Container
    let environment: PoText.Environment
    let alignment: PoText.VerticalAlignment
    let presentation: LabelPresentation
    let cachedFit: LabelPresentation.Fit?
    let cached: PoText.Layout?

    var size: CGSize { CGSize(width: container.width, height: container.height) }

    var needsTiles: Bool { PoText.Renderer.exceedsBitmapLimit(size, scale: environment.scale) }

    private func resolve(cancellable: Bool) -> (text: PoText, container: PoText.Container, fit: LabelPresentation.Fit) {
        presentation.resolve(text.resolvingDefaults(defaults), in: container, engine: engine,
                             environment: environment, cached: cachedFit, cancellable: cancellable)
    }

    func measure() -> (width: CGFloat, size: CGSize, fit: LabelPresentation.Fit) {
        // Keep the bounded measurement path for ordinary labels. Only visible
        // runs need their default attributes resolved.
        if presentation.isDefault {
            return (container.width, engine.measure(text, in: container, environment: environment, defaults: defaults), .original)
        }
        let (content, bounds, fit) = resolve(cancellable: false)
        return (container.width, engine.measure(content, in: bounds, environment: environment), fit)
    }

    func render() -> DisplaySnapshot? {
        let (content, bounds, fit) = resolve(cancellable: true)
        let layout = cached?.restyled(content, environment: environment, in: bounds)
            ?? engine.layoutForWorker(content, in: bounds, environment: environment)
        guard !Task.isCancelled else { return nil }
        let extra = max(0, size.height - layout.size.height)
        let y: CGFloat = switch alignment {
        case .top: 0
        case .center: extra / 2
        case .bottom: extra
        }
        let origin = CGPoint(x: 0, y: y)
        let plan = RenderPlan(layout, tiled: needsTiles)
        let surface: DisplaySnapshot.Surface
        if needsTiles {
            surface = .tiled
        } else {
            guard let image = PoText.Renderer().image(plan, size: size, origin: origin) else { return nil }
            surface = .bitmap(image)
        }
        guard !Task.isCancelled else { return nil }
        return DisplaySnapshot(source: text, fit: fit, plan: plan, surface: surface, origin: origin, attachments: layout.attachments)
    }
}

@MainActor
final class RenderCoordinator {
    private var generation: UInt64 = 0
    private var task: Task<Void, Never>?

    deinit { task?.cancel() }

    func cancel() {
        generation &+= 1
        task?.cancel()
        task = nil
    }

    func submit(_ request: RenderRequest, async: Bool,
                commit: @escaping @MainActor (DisplaySnapshot?) -> Void) {
        cancel()
        guard !request.text.runs.isEmpty, request.size.width > 0, request.size.height > 0,
              request.size.width.isFinite, request.size.height.isFinite else {
            commit(nil)
            return
        }
        guard async else { commit(request.render()); return }
        let revision = generation
        task = Task(priority: .userInitiated) { [weak self] in
            do {
                let snapshot = try await RenderScheduler.shared.perform(
                    size: request.needsTiles ? .zero : request.size, scale: request.environment.scale, visible: true
                ) { request.render() }
                guard let self, self.generation == revision, !Task.isCancelled else { return }
                self.task = nil
                commit(snapshot)
            } catch {
                // Cancelled work never changes the committed snapshot.
            }
        }
    }
}
