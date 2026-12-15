import UIKit
import PoText

final class GradientViewController: ExampleBaseViewController {
    private let kind = UISegmentedControl(items: ["Linear", "Radial"])
    private let target = UISegmentedControl(items: ["Fill", "Background", "Stroke", "Combined"])
    private let scope = UISegmentedControl(items: ["Span", "Line", "Text"])
    private let sample = PoLabel(defaultStyle: PoText.Style().alignment(.center)).lineLimit(nil)
    private let detail = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        for control in [kind, target, scope] {
            control.selectedSegmentIndex = 0
            control.addTarget(self, action: #selector(update), for: .valueChanged)
        }
        target.apportionsSegmentWidthsByContent = true
        detail.accessibilityIdentifier = "gradient-detail"
        detail.font = .preferredFont(forTextStyle: .subheadline)
        detail.textColor = .secondaryLabel
        detail.textAlignment = .center
        detail.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [kind, target, sample, scope, detail])
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            sample.centerYAnchor.constraint(equalTo: guide.centerYAnchor),
            sample.heightAnchor.constraint(equalToConstant: 200)
        ])
        update()
    }

    @objc private func update() {
        let mode = [PoText.GradientScope.span, .line, .text][scope.selectedSegmentIndex]
        let radial = kind.selectedSegmentIndex == 1
        let stops: [PoText.GradientStop] = [
            .init(color: .systemPink, location: 0),
            .init(color: .systemPurple, location: 0.45),
            .init(color: .systemBlue, location: 1)
        ]
        let fill: PoText.Fill = radial
            ? .radialGradient(stops: stops, center: .init(x: 0.4, y: 0.4), radius: 0.55, scope: mode)
            : .linearGradient(stops: stops, startPoint: .top, endPoint: .bottom, scope: mode)
        let body = PoText {
            PoText("PoText\n").font(.bold(size: 48))
            PoText("渐变文字").font(.bold(size: 32))
        }
        let example: PoText
        switch target.selectedSegmentIndex {
        case 1:
            example = body.foregroundColor(.white).backgroundStyle(fill)
        case 2:
            example = body.stroke(width: 3, style: fill, mode: .outline)
        case 3:
            example = body.foregroundStyle(fill)
                .backgroundStyle(.linearGradient(colors: [.systemIndigo.withAlphaComponent(0.15),
                                                            .systemTeal.withAlphaComponent(0.2)]))
                .stroke(.init(width: 2, fill: .radialGradient(colors: [.systemYellow, .systemPink], scope: mode),
                              mode: .fillAndOutline))
        default:
            example = body.foregroundStyle(fill)
        }
        sample.text = PoText {
            PoText(radial ? "RADIAL GRADIENT\n" : "LINEAR GRADIENT\n").font(.headline).foregroundColor(.secondaryLabel)
            example
            PoText("\nCore Text").font(.body).foregroundColor(.secondaryLabel)
        }.lineSpacing(6)
        switch mode {
        case .span: detail.text = "One gradient spans both colored lines."
        case .line: detail.text = "Each line gets its own gradient."
        case .text: detail.text = "The gradient extends from the first gray line to the last."
        }
    }
}
