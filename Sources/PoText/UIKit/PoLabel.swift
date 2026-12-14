import UIKit

@MainActor
public final class PoLabel: UIView {
    public struct ActionContext {
        public let label: PoLabel
        public let hit: TextHit
        public let text: PoText
        public var selectedString: String { (text.string as NSString).substring(with: NSRange(hit.range)) }
    }

    public struct Configuration: Sendable {
        public var lineLimit: Int?
        public var truncation: TextContainer.Truncation
        public var insets: UIEdgeInsets
        public var exclusions: [CGRect]

        public init(lineLimit: Int? = 1, truncation: TextContainer.Truncation = .tail(),
                    insets: UIEdgeInsets = .zero, exclusions: [CGRect] = []) {
            self.lineLimit = lineLimit
            self.truncation = truncation
            self.insets = insets
            self.exclusions = exclusions
        }

        func container(_ size: CGSize) -> TextContainer {
            TextContainer(width: size.width, height: size.height, lineLimit: lineLimit,
                          truncation: truncation, insets: insets, exclusions: exclusions)
        }
    }

    public var text: PoText {
        didSet { invalidate(geometry: !text.hasSameGeometry(as: oldValue)) }
    }
    public var configuration = Configuration() {
        didSet { invalidate(geometry: true) }
    }
    public var lineLimit: Int? {
        get { configuration.lineLimit }
        set { configuration.lineLimit = newValue }
    }
    public var verticalAlignment: TextVerticalAlignment = .center {
        didSet { invalidate(geometry: false) }
    }
    public var displaysAsynchronously = true {
        didSet { invalidate(geometry: false) }
    }
    public var clearsBeforeDisplay = false
    public override var accessibilityLabel: String? {
        get { super.accessibilityLabel ?? displayedLayout?.displayedString }
        set { super.accessibilityLabel = newValue }
    }

    public var displayedLayout: TextLayout? { snapshot?.layout }

    private let coordinator = RenderCoordinator()
    private let host = AttachmentHost()
    let interaction = InteractionController()
    private(set) var snapshot: DisplaySnapshot?
    private var cached: TextLayout?
    private var measurement: (width: CGFloat, size: CGSize)?
    private var needsRender = true
    private var lastSize = CGSize.zero
    private var trackingAction = false
    private let bitmap = CALayer()

    public init(_ text: PoText = PoText(), frame: CGRect = .zero) {
        self.text = text
        super.init(frame: frame)
        setup()
    }

    public convenience init(_ string: String) { self.init(PoText(string)) }
    public convenience init(@PoTextBuilder _ content: () -> PoText) { self.init(content()) }

    public required init?(coder: NSCoder) {
        text = PoText()
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        layer.addSublayer(bitmap)
        clipsToBounds = true
        setNeedsLayout()
    }

    /// Adopt the original content and constraints. Reflow at a different width or
    /// if the view cannot fit all measured rows.
    public func display(_ layout: TextLayout) {
        text = layout.text
        let c = layout.container
        configuration = Configuration(lineLimit: c.lineLimit, truncation: c.truncation,
                                      insets: c.insets, exclusions: c.exclusions)
        if layout.environment.traits.preferredContentSizeCategory == traitCollection.preferredContentSizeCategory,
           layout.environment.traits.legibilityWeight == traitCollection.legibilityWeight,
           layout.environment.scale == TextEnvironment(traits: traitCollection).scale {
            cached = layout
        }
    }

    public func hitTestText(at point: CGPoint) -> TextHit? { snapshot?.hitTest(point) }

    public func onTap(_ action: PoText.Action, highlight: UIColor? = nil,
                      perform: @escaping @MainActor (ActionContext) -> Void) {
        interaction.taps[action] = perform
        interaction.highlightColors[action] = highlight
    }

    public func onLongPress(_ action: PoText.Action, perform: @escaping @MainActor (ActionContext) -> Void) {
        interaction.longPresses[action] = perform
    }

    public func registerAttachment(_ id: String, factory: @escaping @MainActor () -> UIView) {
        host.register(id, in: self) { .view(factory()) }
        host.update(snapshot, in: self)
    }

    public func registerLayer(_ id: String, factory: @escaping @MainActor () -> CALayer) {
        host.register(id, in: self) { .layer(factory()) }
        host.update(snapshot, in: self)
    }

    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = size.width > 0 && size.width.isFinite ? size.width : 1_000_000
        if let measurement, measurement.width == width { return measurement.size }
        let result: CGSize
        if let cached, cached.container.width == width, !cached.isTruncated || cached.container.height.isInfinite {
            result = cached.size
        } else {
            let container = configuration.container(CGSize(width: width, height: CGFloat.infinity))
            result = TextLayoutEngine().measure(text, in: container, environment: .init(traits: traitCollection))
        }
        measurement = (width, result)
        return result
    }

    public override var intrinsicContentSize: CGSize { sizeThatFits(bounds.size) }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        let changed = previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory ||
            previousTraitCollection?.displayScale != traitCollection.displayScale ||
            previousTraitCollection?.legibilityWeight != traitCollection.legibilityWeight
        if changed || traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            invalidate(geometry: changed)
        }
    }

    private func invalidate(geometry: Bool) {
        coordinator.cancel()
        if geometry {
            measurement = nil
            cached = nil
            invalidateIntrinsicContentSize()
        }
        if text.runs.isEmpty || clearsBeforeDisplay { commit(nil) }
        needsRender = true
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        guard needsRender || lastSize != size else { return }
        if lastSize.width != size.width { invalidateIntrinsicContentSize() }
        if lastSize != size { commit(nil) }
        lastSize = size
        needsRender = false
        let environment = TextEnvironment(traits: traitCollection)
        var reuse: TextLayout?
        if let cached, cached.container.width == size.width,
           cached.container.height == size.height ||
           (cached.size.height <= size.height && (cached.container.height.isInfinite || !cached.isTruncated)) {
            reuse = cached.restyled(text, environment: environment)
        }
        let request = RenderRequest(text: text, container: configuration.container(size),
                                    environment: environment, alignment: verticalAlignment, cached: reuse)
        coordinator.submit(request, async: displaysAsynchronously) { [weak self] result in
            guard let self, self.bounds.size == size else { return }
            self.cached = result?.layout
            self.commit(result)
        }
    }

    private func commit(_ value: DisplaySnapshot?) {
        interaction.cancel()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bitmap.frame = bounds
        bitmap.contentsScale = value?.image.scale ?? 1
        bitmap.contents = value?.image.cgImage
        snapshot = value
        host.update(value, in: self)
        CATransaction.commit()
    }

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

extension PoLabel {
    @discardableResult public func lineLimit(_ count: Int?) -> Self { lineLimit = count; return self }
    @discardableResult public func alignment(_ value: NSTextAlignment) -> Self { text = text.alignment(value); return self }
    @discardableResult public func verticalAlignment(_ value: TextVerticalAlignment) -> Self { verticalAlignment = value; return self }
    @discardableResult public func font(_ value: PoText.Font) -> Self { text = text.font(value); return self }
    @discardableResult public func foregroundColor(_ value: UIColor) -> Self { text = text.foregroundColor(value); return self }
    @discardableResult public func truncation(_ value: TextContainer.Truncation) -> Self {
        configuration.truncation = value
        return self
    }
}
