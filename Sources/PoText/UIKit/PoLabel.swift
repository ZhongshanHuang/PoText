import UIKit

@MainActor
public final class PoLabel: UIView {
    /// The engine used for measurement and layout throughout this label's lifetime.
    public let engine: PoText.LayoutEngine

    /// Handles links without an explicit tap handler. No URL opens automatically.
    public var onOpenURL: (@MainActor (URL) -> Void)?

    /// Called on the main actor after a new snapshot and its attachments are installed.
    public var onDisplay: (@MainActor (PoText.Layout) -> Void)?
    public var isTruncated: Bool { displayedLayout?.isTruncated ?? false }
    public var numberOfVisibleLines: Int { displayedLayout?.lines.count ?? 0 }
    public var displayedString: String { displayedLayout?.displayedString ?? "" }

    public var expansion: Expansion? {
        didSet { invalidate(geometry: true) }
    }
    public var isExpanded = false {
        didSet { if oldValue != isExpanded { invalidate(geometry: true) } }
    }
    public var adjustsFontSizeToFitWidth = false {
        didSet { if oldValue != adjustsFontSizeToFitWidth { invalidate(geometry: true) } }
    }
    /// Relative lower bound for single-line fitting. Attachments keep their specified sizes.
    public var minimumScaleFactor: CGFloat = 0.5 {
        didSet { if oldValue != minimumScaleFactor { invalidate(geometry: true) } }
    }

    private var presentation: LabelPresentation {
        let scale = minimumScaleFactor.isFinite ? min(1, max(0.01, minimumScaleFactor)) : 1
        return LabelPresentation(expansion: expansion, expanded: isExpanded,
                                 minimumScale: adjustsFontSizeToFitWidth && lineLimit == 1 ? scale : nil)
    }

    /// A long press copies from the full source. Selectable labels also support copying.
    public var isCopyable = false {
        didSet { if isCopyable != oldValue { configureSelection() } }
    }
    public var isSelectable = false {
        didSet { if isSelectable != oldValue { configureSelection() } }
    }
    var menuProvider: (@MainActor (PoText, [UIMenuElement]) -> UIMenu)?

    var selection: TextSelection?

    /// Used by interactive fragments without an explicit highlight style.
    public var defaultHighlightStyle: PoText.HighlightStyle = .automatic

    /// The original content. Label defaults never overwrite explicit fragment styles.
    public var text: PoText {
        didSet {
            invalidate(geometry: !text.hasSameGeometry(as: oldValue))
        }
    }

    /// Fills missing attributes for both measurement and display, including after reuse.
    public var defaultStyle = PoText.Style() {
        didSet {
            guard defaultStyle != oldValue else { return }
            invalidate(geometry: !defaultStyle.hasSameGeometry(as: oldValue))
        }
    }

    public var configuration: PoText.Container.Configuration = .singleLine {
        didSet { invalidate(geometry: true) }
    }
    public var lineLimit: Int? {
        get { configuration.lineLimit }
        set { configuration.lineLimit = newValue }
    }
    /// The preferred maximum width for a multi-line label under Auto Layout.
    /// A value of `0` falls back to the label's current bounds width when multi-line.
    public var preferredMaxLayoutWidth: CGFloat = 0 {
        didSet {
            let sanitized = preferredMaxLayoutWidth.isFinite && preferredMaxLayoutWidth > 0 ? preferredMaxLayoutWidth : 0
            if preferredMaxLayoutWidth != sanitized { preferredMaxLayoutWidth = sanitized }
            guard sanitized != oldValue else { return }
            invalidateIntrinsicContentSize()
        }
    }
    public var verticalAlignment: PoText.VerticalAlignment = .center {
        didSet { invalidate(geometry: false) }
    }
    public var displaysAsynchronously = true {
        didSet { invalidate(geometry: false) }
    }
    public var clearsBeforeDisplay = false

    private(set) var displayRevision: UInt64 = 0
    private(set) var measurementCount: UInt64 = 0
    private(set) var intrinsicInvalidationCount: UInt64 = 0
    private var lastIntrinsic: (width: CGFloat, size: CGSize)?
    var explicitAccessibility: Bool?
    var textElement: UIAccessibilityElement?

    public var displayedLayout: PoText.Layout? { snapshot?.layout }

    private let coordinator = RenderCoordinator()
    private let host = AttachmentHost()
    let interaction = InteractionController()
    private(set) var snapshot: DisplaySnapshot?
    private var cache = LabelLayoutCache()
    private var needsRender = true
    private var lastSize = CGSize.zero
    var trackingAction = false
    private var surface = TextSurface()
    var textSurface: CALayer { surface.layer }

    public init(_ text: PoText = PoText(), engine: PoText.LayoutEngine = .coreText, frame: CGRect = .zero) {
        self.engine = engine
        self.text = text
        super.init(frame: frame)
        setup()
    }

    public required init?(coder: NSCoder) {
        engine = .coreText
        text = PoText()
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        accessibilityTraits = .staticText
        layer.addSublayer(surface.layer)
        clipsToBounds = true
        setNeedsLayout()
    }

    /// Adopt the content and constraints. Reuse geometry only when the engine,
    /// environment and available size are compatible with this label.
    public func display(_ layout: PoText.Layout) {
        text = layout.text
        configuration = layout.container.configuration
        guard presentation.isDefault else { return }
        cache.adopt(layout, engine: engine, defaults: defaultStyle, environment: .init(traits: traitCollection))
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            interaction.cancel()
            clearSelection()
        }
    }

    private func request(for size: CGSize) -> RenderRequest {
        RenderRequest(engine: engine, text: text, defaults: defaultStyle, container: configuration.container(size),
                      environment: .init(traits: traitCollection), alignment: verticalAlignment,
                      presentation: presentation, cachedFit: cache.fit(for: size.width),
                      cached: cache.reusableLayout(for: size))
    }

    private var wrapsForIntrinsicSize: Bool {
        if let lineLimit {
            return lineLimit > 1 || (lineLimit == 1 && isExpanded && expansion != nil)
        }
        return true
    }

    private var usesBoundsWidthForIntrinsicSize: Bool {
        wrapsForIntrinsicSize && preferredMaxLayoutWidth == 0
    }

    private func measuredSize(forWidth width: CGFloat) -> CGSize {
        if let size = cache.measuredSize(for: width) { return size }
        measurementCount &+= 1
        let result = request(for: CGSize(width: width, height: CGFloat.infinity)).measure()
        cache.recordMeasurement(width: result.width, size: result.size, fit: result.fit)
        return result.size
    }

    private func shouldInvalidateIntrinsicSize(for width: CGFloat) -> Bool {
        guard usesBoundsWidthForIntrinsicSize,
              width > 0, width.isFinite,
              let lastIntrinsic,
              lastIntrinsic.width != width else { return false }
        if configuration.exclusions.isEmpty,
           lastIntrinsic.width > width,
           lastIntrinsic.size.width <= width {
            return false
        }
        return true
    }

    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        let width = size.width > 0 && size.width.isFinite ? size.width : 1_000_000
        return measuredSize(forWidth: width)
    }

    public override var intrinsicContentSize: CGSize {
        let width: CGFloat
        if !wrapsForIntrinsicSize {
            width = 1_000_000
        } else if preferredMaxLayoutWidth > 0 {
            width = preferredMaxLayoutWidth
        } else {
            width = bounds.size.width > 0 && bounds.size.width.isFinite ? bounds.size.width : 1_000_000
        }
        let size = measuredSize(forWidth: width)
        lastIntrinsic = (width, size)
        return size
    }

    public override func invalidateIntrinsicContentSize() {
        lastIntrinsic = nil
        intrinsicInvalidationCount &+= 1
        super.invalidateIntrinsicContentSize()
    }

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
        interaction.cancel()
        clearSelection()
        coordinator.cancel()
        if geometry {
            cache = LabelLayoutCache()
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
        if shouldInvalidateIntrinsicSize(for: size.width) { invalidateIntrinsicContentSize() }
        if lastSize != size { commit(nil) }
        lastSize = size
        needsRender = false
        coordinator.submit(request(for: size), async: displaysAsynchronously) { [weak self] result in
            guard let self, self.bounds.size == size else { return }
            self.cache.record(result)
            self.commit(result)
        }
    }

    private func commit(_ value: DisplaySnapshot?) {
        interaction.cancel()
        clearSelection()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        surface.display(value, in: bounds)
        textElement = nil
        displayRevision &+= 1
        snapshot = value
        host.update(value, in: self)
        CATransaction.commit()
        if let value { onDisplay?(value.layout) }
    }
}
