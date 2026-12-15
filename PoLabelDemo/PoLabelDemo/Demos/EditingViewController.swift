import PoText
import UIKit

final class EditingViewController: UIViewController {
    private let article = PoLabel()
    private let status = UILabel()
    private let selection = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        let intro = UILabel()
        intro.font = .preferredFont(forTextStyle: .subheadline)
        intro.textColor = .secondaryLabel
        intro.numberOfLines = 0

        let paragraph = """
        Swift gives every character a place in a string. An emoji like 👩🏽‍💻 looks like one character even when it contains several Unicode scalars.
        Try selecting the emoji or a highlighted word. Tap More to read the rest of the note, then tap Less to return to the preview.
        """
        let text = PoText(paragraph).font(.system(size: 17))
            .lineHeight(27).paragraphSpacing(8).firstLineHeadIndent(12).tailIndent(-8)
            .matching("Swift") { $0.font(.bold(size: 17)).foregroundColor(.systemIndigo) }
            .replacing("note") { PoText("article").underline() }
        article.accessibilityIdentifier = "editing-article"
        article.lineLimit = 2
        article.isSelectable = true
        article.expansion = .init(expand: PoText("… More").foregroundColor(.systemBlue),
                                  collapse: PoText(" Less").foregroundColor(.systemBlue))
        article.onDisplay = { [weak self] layout in
            self?.status.text = "\(layout.lines.count) lines · " + (layout.isTruncated ? "Preview" : "Full text")
        }
        let highlight = UIColor.systemYellow.withAlphaComponent(0.35)
        if #available(iOS 16.0, *) {
            article.text = text.matching(/emoji|character/) { $0.backgroundColor(highlight) }
            intro.text = "Long press a word, drag the handles, then choose Inspect."
            article.editMenuProvider = { [weak self] text, items in
                let inspect = UIAction(title: "Inspect") { [weak self] _ in
                    self?.selection.text = "Selected · " + text.string
                }
                return UIMenu(children: items + [inspect])
            }
        } else {
            article.text = text.matching("emoji") { $0.backgroundColor(highlight) }
                .matching("character") { $0.backgroundColor(highlight) }
            intro.text = "Long press a word, drag the handles, then choose Copy."
            selection.isHidden = true
        }
        status.font = .preferredFont(forTextStyle: .caption1)
        status.textColor = .secondaryLabel
        selection.accessibilityIdentifier = "editing-selection"
        selection.text = "No selection"
        selection.font = .preferredFont(forTextStyle: .callout)
        selection.numberOfLines = 2

        let expandOnlyTitle = UILabel()
        expandOnlyTitle.text = "Expand once"
        expandOnlyTitle.font = .preferredFont(forTextStyle: .headline)

        let note = PoText("""
        Saturday’s photo walk
        Meet at the park entrance at 9 AM. Bring a camera and comfortable shoes for the riverside trail.
        """).font(.system(size: 17)).lineHeight(27)
        let expandOnly = PoLabel(note).lineLimit(1)
        expandOnly.accessibilityIdentifier = "editing-expand-only"
        expandOnly.expansion = .init(expand: PoText("… More").foregroundColor(.systemBlue))

        let amount = PoLabel("¥ 1,234,567.89").font(.bold(size: 54))
        amount.adjustsFontSizeToFitWidth = true
        amount.minimumScaleFactor = 0.4
        amount.isCopyable = true
        let caption = UILabel()
        caption.text = "Fits the available width · Long press to copy"
        caption.textColor = .secondaryLabel
        caption.font = .preferredFont(forTextStyle: .caption1)
        caption.numberOfLines = 0

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        let stack = UIStackView(arrangedSubviews: [
            intro, article, status, selection, expandOnlyTitle, expandOnly, amount, caption
        ])
        stack.axis = .vertical
        stack.spacing = 16
        stack.setCustomSpacing(32, after: selection.isHidden ? status : selection)
        stack.setCustomSpacing(8, after: expandOnlyTitle)
        stack.setCustomSpacing(32, after: expandOnly)
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        let guide = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 24),
            stack.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40)
        ])
    }
}
