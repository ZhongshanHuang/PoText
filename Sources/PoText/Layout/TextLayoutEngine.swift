import UIKit

extension PoText {
    /// Selects a line breaking and shaping implementation. The value is stateless
    /// and can be shared between labels or concurrent layout requests.
    public struct LayoutEngine: Hashable, Sendable {
        public static let coreText = Self(CoreTextTypesetter.self)
        public static let textKit1 = Self(TextKit1Typesetter.self)

        let backend: any LineTypesetter.Type

        private init(_ backend: any LineTypesetter.Type) { self.backend = backend }

        public static func == (lhs: Self, rhs: Self) -> Bool { lhs.backend == rhs.backend }
        public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(backend)) }

        public func measure(_ text: PoText, in container: Container,
                            environment: Environment = .init()) -> CGSize {
            make(text, container, environment, measuring: true).size
        }

        func measure(_ text: PoText, in container: Container, environment: Environment,
                     defaults: PoText.Style) -> CGSize {
            make(text, container, environment, measuring: true, defaults: defaults == .init() ? nil : defaults).size
        }

        /// Probe width and line count without shaping a truncation token or retaining glyphs.
        func fits(_ text: PoText, in container: Container, environment: Environment, cancellable: Bool) -> Bool {
            var probe = container
            probe.height = .infinity
            probe.truncation = .clip
            return !make(text, probe, environment, measuring: true, cancellable: cancellable).isTruncated
        }

        public func layout(_ text: PoText, in container: Container,
                           environment: Environment = .init()) -> Layout {
            make(text, container, environment, measuring: false)
        }

        // A cancelled worker discards its partial layout. Public synchronous queries
        // always return a complete result, even when the caller task was cancelled.
        func layoutForWorker(_ text: PoText, in container: Container, environment: Environment) -> Layout {
            make(text, container, environment, measuring: false, cancellable: true)
        }

        private func make(_ text: PoText, _ container: Container,
                          _ environment: Environment, measuring: Bool, cancellable: Bool = false,
                          defaults: Style? = nil) -> Layout {
            LayoutBuilder(engine: self, container: container, cancellable: cancellable)
                .make(text, environment: environment, measuring: measuring, defaults: defaults)
        }
    }

    /// Synchronously measures without preparing glyphs, hit regions or images.
    public func sizeThatFits(width: CGFloat, lineLimit: Int? = nil, engine: LayoutEngine = .coreText,
                             environment: Environment = .init()) -> CGSize {
        engine.measure(self, in: .init(width: width, lineLimit: lineLimit), environment: environment)
    }
}
