import UIKit
import PoText

class HighlightViewController: ExampleBaseViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let style = PoText.Style(font: .system(size: 30), color: .systemBlue).underline()
        let text = PoText(style: style) {
            PoText("link1").action("first")
            " - "
            PoText("link2").action("second")
        }
        let label = PoLabel(text).alignment(.center).lineLimit(nil)
        label.onTap("first", highlight: .systemRed.withAlphaComponent(0.3)) { print($0.selectedString) }
        label.onTap("second", highlight: .systemYellow.withAlphaComponent(0.4)) { print($0.selectedString) }
        label.onLongPress("second") { print("Long press", $0.selectedString) }
        label.frame = view.bounds
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(label)
    }
}
