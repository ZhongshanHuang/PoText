import UIKit
import PoText

final class HighlightViewController: ExampleBaseViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let result = UILabel()
        result.text = "Tap or hold a phrase"
        result.font = .preferredFont(forTextStyle: .subheadline)
        result.textColor = .secondaryLabel
        result.textAlignment = .center
        result.accessibilityIdentifier = "highlight-result"

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            stack.centerYAnchor.constraint(equalTo: guide.centerYAnchor)
        ])

        let examples = [
            PoText("Soft tint"),
            PoText("Solid fill").highlightStyle(
                .background(.systemIndigo).foregroundColor(.white)
                    .padding(horizontal: 10, vertical: 4).cornerRadius(8)
            ),
            PoText("Outline").highlightStyle(
                .border(.systemTeal, width: 2).padding(horizontal: 10, vertical: 4).cornerRadius(14)
            ),
            PoText("Underline").highlightStyle(
                .foreground(.systemPurple).underline().animation(.fade(duration: 0.25))
            )
        ]
        for example in examples {
            let text = example
                .font(.system(size: 22)).foregroundColor(.systemBlue)
                .onTap { [weak result] in result?.text = "Tapped \($0.selectedString)" }
                .onLongPress { [weak result] in result?.text = "Held \($0.selectedString)" }
            let label = PoLabel(text).alignment(.center)
            label.defaultHighlightStyle = .background(.systemBlue.withAlphaComponent(0.18))
            label.accessibilityIdentifier = "highlight-\(example.string)"
            label.heightAnchor.constraint(equalToConstant: 52).isActive = true
            stack.addArrangedSubview(label)
        }
        stack.addArrangedSubview(result)
    }
}
