# PoText

PoText builds rich text in Swift, lays it out with Core Text and displays it in UIKit.
The package requires Swift 6.2 and iOS 15 or later. The public API has changed.
See [Rendering](Docs/Rendering.md) for ownership, range semantics, limits and tests.

## Compose text

```swift
import PoText
import UIKit

let article = PoText(style: .body.lineSpacing(5)) {
    "Welcome to "
    PoText("PoText").font(.headline).foregroundColor(.systemBlue)
    ". Read the "
    PoText("guide").underline().action("guide")
    " for more examples."
}

let label = PoLabel(article).lineLimit(2)
label.onTap("guide") { event in
    print(event.selectedString)
}
```

A builder produces a `PoText` value. It accepts strings, optional fragments,
conditional branches, loops and Foundation rich text. Local properties override
defaults individually. A modifier applied after construction updates all runs.
Adjacent plain strings never inherit actions from a previous fragment.

## Truncate and expand

```swift
let more = PoText {
    "… "
    PoText("more").foregroundColor(.systemBlue).action("expand")
}
label.configuration.truncation = .tail(more)
label.onTap("expand") { $0.label.lineLimit = nil }
```

Labels default to one line. Use `nil` for unlimited lines. Head, middle and tail
truncation accept custom text. A hit on a token has origin `.token` and its range
is relative to the token. A visible suffix retains the original source offsets.
Register callbacks on the main actor. Use `event.label` or weak captures to
avoid retaining the label in a callback.

## Measure and precompute

```swift
let container = TextContainer(width: 280, lineLimit: 3)
let environment = TextEnvironment(traits: label.traitCollection)
let size = TextLayoutEngine().measure(article, in: container, environment: environment)

let layout = try await PoText.layout(article, in: container, environment: environment)
label.display(layout)
let rects = layout.rects(for: 0..<7)
let image = try await layout.render()
```

The synchronous engine also offers `layout(_:in:environment:)`. Standalone
rendering includes image attachments. UIKit controls are hosted only by a view.
Pass the destination trait collection when precomputing from a worker.

## Attach controls

```swift
let toggle = UISwitch()
toggle.sizeToFit()
let settings = PoLabel {
    "Notifications "
    PoText.attachment(id: "toggle", size: toggle.bounds.size)
}
settings.registerAttachment("toggle") { toggle }
```

For repeated occurrences, return a fresh view from the factory each time.
Use `registerLayer` for CALayer and `PoText.attachment(image)` for a UIImage.

## Interoperate

Use `PoText(nsAttributedString)` or `PoText(attributedString)` to import.
Export using `text.nsAttributedString` or `text.attributedString`.
The bridge copies supported font, color, paragraph, stroke, shadow, decoration
and attachment values. A Foundation link becomes an action ID that the app
can bind. The bridge drops unknown attributes and never imports callbacks.
Swift AttributedString conversion can drop PoText-specific keys.

Open `PoLabelDemo/PoLabelDemo.xcodeproj` to try the updated examples.
