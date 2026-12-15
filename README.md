# PoText

PoText builds rich text in Swift, lays it out with Core Text or TextKit 1 and displays it in UIKit.
The package requires Swift Tools 6.4 or later and supports iOS 15 and later.
See [Rendering](Docs/Rendering.md) for ownership, range semantics, limits and tests.

## Compose text

```swift
import PoText
import UIKit

let article = PoText(style: .body.lineSpacing(5)) {
    "Welcome to "
    PoText("PoText").font(.headline).foregroundColor(.systemBlue)
    ". Read the "
    PoText("guide").underline()
        .onTap { print($0.selectedString) }
        .onLongPress { UIPasteboard.general.string = $0.selectedString }
    " for more examples."
}

let label = PoLabel(article).lineLimit(2)
```

A builder produces a `PoText` value. It accepts strings, optional fragments,
conditional branches, loops and Foundation rich text. Local properties override
defaults individually. A modifier applied to a constructed `PoText` updates all runs.
Adjacent plain strings never inherit actions from a previous fragment.

## Edit ranges and matches

```swift
let note = PoText("Swift for @sam and @lee")
    .matching("Swift") { $0.font(.headline) }
let first = note.subtext(in: 0..<5)
let marked = note.applying(in: 0..<5) { $0.backgroundColor(.yellow) }
let revised = note.replacing("for") { PoText("by").underline() }

if #available(iOS 16.0, *) {
    let mentions = note.matching(/@\w+/) { mention in
        mention.foregroundColor(.systemBlue).onTap { print($0.selectedString) }
    }
    let anonymous = mentions.replacing(/@\w+/) { "Anonymous" }
}
```

Use UTF-16 offsets from a page or hit, or a range of indices from the
original string. `subtext(in:)` rebases the runs to zero and preserves styles,
handlers and attachments. `applying(in:)` passes that fragment to the transform.
`replacing(in:)` builds fresh content. Use an empty valid range to insert text.
Invalid UTF-16 ranges, including boundaries inside one character, produce an
empty slice and leave edits unchanged.

String matching and replacement are available on iOS 15. The Swift Regex
overloads require iOS 16 or later. Both can match across runs.
Each edit processes the original
nonoverlapping matches in order, skipping empty matches. The transform can
return a fragment of any length. New content retains its own formatting.

## Control paragraph layout

```swift
let story = PoText("A short introduction.\nThe next paragraph.")
    .font(.system(size: 16)).lineHeight(24).paragraphSpacing(10)
    .firstLineHeadIndent(24).headIndent(8).tailIndent(-12)
```

`lineHeight(_:)` sets both height bounds. For flexible rows, use
`lineHeightMultiple(_:)`, `minimumLineHeight(_:)` and `maximumLineHeight(_:)`.
The multiple applies before the bounds. A tight fixed height can cause tall
glyphs or attachments to extend outside their row. Use a minimum for Dynamic Type.
The first run of each paragraph supplies its settings. First-line and subsequent
indents are independent. A negative tail indent reserves trailing space and a
positive value sets an end position from the leading edge.

## Reuse a label

`PoLabel.font`, `foregroundColor` and `alignment` now set persistent defaults.
They fill missing attributes when measuring and displaying the content.
Explicit fragment styles win. Assigning new text keeps the defaults.

```swift
let status = PoLabel("Loading").font(.headline).foregroundColor(.secondaryLabel)
status.text = PoText {
    "Ready "
    PoText("Open").foregroundColor(.systemBlue)
}
```

Use properties when configuring an existing view.

```swift
status.font = .body
status.textColor = .secondaryLabel
status.textAlignment = .center
```

Pass a default style when constructing a label or replace it later with
`label.defaultStyle = style` or `label.defaultStyle(style)`.

```swift
let caption = PoText.Style.body.foregroundColor(.secondaryLabel)
let label = PoLabel(defaultStyle: caption, engine: .textKit1) {
    "Uploaded by "
    PoText("Avery").foregroundColor(.systemBlue)
}
let status = PoLabel("Ready", defaultStyle: caption)
status.defaultStyle(.headline).lineLimit(2)
```

Use `label.text` for the
original value and `label.displayedLayout?.text` for the committed styles.
To override explicit colors throughout the current text, use
`label.text = label.text.foregroundColor(.red)`.

## Gradients for text, backgrounds and outlines

Use `foregroundStyle(_:)`, `backgroundStyle(_:)` and `stroke(width:style:mode:)`
on a fragment, a reusable style or a label. Each accepts a solid color,
a linear gradient or a radial gradient. Linear gradients default to left
to right, with evenly spaced colors.

```swift
let sunrise = PoText.Fill.linearGradient(colors: [.systemOrange, .systemPink])
let title = PoText {
    "Hello "
    PoText("PoText").font(.bold(size: 32)).foregroundStyle(sunrise)
}

let glow = PoText.Fill.radialGradient(
    colors: [.white, .systemYellow, .systemOrange],
    center: .center, radius: 0.6
)
let badge = PoText("PoText").font(.bold(size: 36))
    .foregroundStyle(glow)
    .backgroundStyle(.linearGradient(colors: [.systemIndigo, .black]))
    .stroke(width: 2, style: sunrise, mode: .fillAndOutline)

let label = PoLabel("First line\nSecond line").lineLimit(nil)
    .foregroundStyle(.linearGradient(
        stops: [.init(color: .systemPink, location: 0),
                .init(color: .systemPurple, location: 0.4),
                .init(color: .systemBlue, location: 1)],
        startPoint: .top, endPoint: .bottom, scope: .line
    ))
```

Stroke width is a percentage of the font size. Use `.outline` for hollow
letters or `.fillAndOutline` to keep the foreground. A reusable stroke
defaults to `.fillAndOutline`.

```swift
let outline = PoText.Stroke(width: 3, fill: sunrise, mode: .outline)
let word = PoText("Outline").stroke(outline)
let heading = PoLabel("Title").stroke(outline)
heading.stroke = nil
```

On iOS 15, glyphs with overlapping components can show internal stroke lines.
On iOS 16 and later, PoText removes these seams before drawing the outline.

With an explicit mode, widths use their magnitude. The existing
`stroke(width:color:)` and `stroke(width:style:)` overloads use signed widths.
Positive draws only the outline, negative keeps the foreground, and zero
disables the outline in both APIs. The Foundation bridge uses signed widths.
On a label, `backgroundStyle` fills the text runs and leaves the view's
`backgroundColor` unchanged. Each fill tracks its own scope.

| Scope | Gradient bounds |
| --- | --- |
| `.span` (default) | A continuous range with the same fill, across fonts, actions and line breaks |
| `.line` | Each part of that range on a single line |
| `.text` | All displayed lines, including text with other styles |

Points use physical coordinates from the top left. For a diagonal, try
`.topLeft` to `.bottomRight`. Radial gradients are circular. The radius is
a fraction of the longer side of the selected bounds and defaults to 0.5.
The last color continues outside the circle. Both gradients accept
`colors:` or `stops:`. Stop locations are clamped to 0...1 and sorted.
An empty gradient uses `.label`. A single stop, identical endpoints or
a nonpositive radius use the first color. Emoji retain their native colors.
Try the gradient screen in PoLabelDemo to compare the three scopes.

`foregroundColor(_:)` and `foregroundStyle(_:)` replace the same fill.
Label defaults still respect explicit fragment styles. Read `label.foregroundStyle`
to retrieve a gradient. The solid-color getters return nil for gradients.
Custom colors can resolve on a worker. Use `PoText.dynamicColor` to require
a `@Sendable` provider at the call site. Use its traits argument and avoid
capturing views or other main-actor state. Existing dynamic UIColors must
also support resolution off the main actor.

```swift
let accent = PoText.dynamicColor { traits in
    traits.userInterfaceStyle == .dark ? .cyan : .blue
}
let text = PoText("Accent").foregroundStyle(.linearGradient(colors: [accent, .systemPink]))
```

## Choose a layout engine

Choose an engine when creating a label. Core Text is the default.
The label uses the same engine for measurement, display and reflow.

```swift
let title = PoLabel("Hello")
let detail = PoLabel(article, engine: .textKit1)
let caption = PoLabel(engine: .textKit1) {
    "Read "
    PoText("more").onTap { print("Show details") }
}
```

The attachment demo uses TextKit 1. The truncation demo uses Core Text.

## Truncate and expand

```swift
let more = PoText {
    "… "
    PoText("more").foregroundColor(.systemBlue)
        .onTap { $0.label.lineLimit = nil }
}
label.configuration.truncation = .tail(more)
```

Labels default to `.singleLine`. Standalone containers and `PoText.Container.Configuration()`
default to `.unlimited`. Set `lineLimit` to `nil` for unlimited lines.
Head, middle and tail truncation accept custom text. Both engines use only
the text before the first hard line break in a token.
A hit on a token has origin `.token` and its range
is relative to the token. A visible suffix retains the original source offsets.

For one-way expansion, set `label.expansion = .init(expand: PoText("… More"))`.
Pass a `collapse` token to let readers fold the text again. In both cases,
give the label a positive line limit and let its intrinsic height grow.
Set `isExpanded = false` to reset the preview when reusing a cell.

```swift
label.lineLimit = 3
label.expansion = .init(expand: PoText("… More").foregroundColor(.systemBlue),
                        collapse: PoText(" Less").foregroundColor(.systemBlue))
label.isExpanded = false
label.onDisplay = { layout in
    print(layout.isTruncated, layout.lines.count, layout.displayedString)
}
```

`onDisplay` runs on the main actor after a snapshot is committed, including
its attachments. Cancelled requests and clearing the label produce no callback.
For tiled content the callback reports layout installation. Individual tiles
draw asynchronously. `isTruncated`, `numberOfVisibleLines` and `displayedString`
read the latest committed layout. `label.text` always keeps the original content.

To fit a single line, set `adjustsFontSizeToFitWidth = true` and optionally
`minimumScaleFactor` (default 0.5). Fonts scale together. Attachments, kerning
and paragraph spacing keep their sizes. Hard breaks and multiline labels skip
fitting. Truncation still applies at the minimum scale.

## Copy and select

Set `label.isCopyable = true` to long press for a full-text Copy menu.
Set `isSelectable = true` to select a word, drag either handle, copy a range
or select all. An explicit fragment long press takes precedence. Both options
are off by default. A selection uses UTF-16 offsets in the committed source.
Select All includes hidden content and excludes truncation and expansion controls.
Copy puts the plain string on the pasteboard. Use `selectedText` for the rich
fragment, `selectedRange` for its offsets and `clearSelection()` to dismiss.

```swift
label.isSelectable = true
if #available(iOS 16.0, *) {
    label.editMenuProvider = { selected, actions in
        let inspect = UIAction(title: "Inspect") { _ in print(selected.string) }
        return UIMenu(children: actions + [inspect])
    }
}
```

On iOS 15, the system menu offers Copy and, for a partial selection, Select All.
The custom `editMenuProvider` requires iOS 16 or later. Try the `editing` screen
in PoLabelDemo for a working example.

## Handle interactions

Attach `onTap` and `onLongPress` directly to a fragment. Both accept a closure
with no arguments or one that receives the label, hit and selected text.
A recognized long press consumes the tap. Handlers run on the main actor.
Text and layouts retain their handlers, so use `event.label` or capture a
view controller weakly to avoid a retain cycle.

For links, apply `.link(url)` to the fragment and set `label.onOpenURL` to
handle the URL. The label never opens URLs automatically. An explicit
`onTap` on the same fragment takes precedence.

Use `highlightStyle(_:)` to share press feedback across taps, long presses
and links. The modifier works before or after the action.

```swift
let pressed = PoText.HighlightStyle.background(.systemIndigo)
    .foregroundColor(.white)
    .cornerRadius(6)
    .padding(horizontal: 6, vertical: 2)
    .animation(.fade(duration: 0.15))

let label = PoLabel {
    PoText("Details").onTap { print($0.selectedString) }
    " · "
    PoText("Save").highlightStyle(pressed).onLongPress { print("Saved") }
}
label.defaultHighlightStyle = .border(.systemBlue).padding(horizontal: 3)
```

Fragments inherit the label default unless they specify a style. Use
`.automatic` for the built-in tint or `.none` to keep the action without
visual feedback. The shorthand `onTap(highlight: .systemYellow)` applies
`.background(.systemYellow)`. The last explicit style wins.

Other starting points include `.foreground(.systemBlue)`, `.underline()`
and `.strikethrough()`. Padding affects the background and border only.
Press feedback appears immediately and fades out over 0.12 seconds by
default. Use `.animation(.none)` for immediate removal. Reduce Motion
also disables the fade.

VoiceOver reads the displayed text and offers custom actions for visible
interactive fragments, including truncation tokens. Hosted controls remain
separately accessible. Supply accessible names in your view factories.

## Measure and precompute

Use `article.sizeThatFits(width: 280, lineLimit: 3)` for a synchronous size query.
Use `PoText.Container(width: 280, configuration: label.configuration)` to match
the view. Calling `display(_:)` replaces the label's current text **and**
configuration, including its line limit.

```swift
let container = PoText.Container(width: 280, lineLimit: 3)
let environment = PoText.Environment(traits: label.traitCollection)
let engine = label.engine
let size = engine.measure(article, in: container, environment: environment)

let layout = try await article.layout(in: container, engine: engine, environment: environment)
label.display(layout)
let rects = layout.rects(forUTF16Range: 0..<7)
let image = try await layout.render()
```

The synchronous engine also offers `layout(_:in:environment:)`. If the layout
comes from a different engine, `label.display(layout)` uses the original text
and constraints to lay it out again with the label's engine.
The width-only shorthand also accepts `engine:`, as in
`try await article.layout(width: 280, engine: .textKit1)`. Standalone
rendering includes image attachments. UIKit controls are hosted only by a view.
Pass the destination trait collection when precomputing from a worker.

For Swift string indices use `layout.rects(for: range)` with a range from
`layout.text.string`. Use `rects(forUTF16Range:in:)` with `run.utf16Range` or `hit.utf16Range`.
Use `text.utf16Count` for the document length in those units.
Precompute with matching styles if you also use label defaults.

Labels exceeding 16 Mi pixels draw in tiles. Standalone `layout.render()`
still returns `nil` above this limit. Draw into an existing context with
`PoText.Renderer().draw(layout, in: context)`.

## Paginate a document

```swift
let pageSize = CGSize(width: 350, height: 700)
article.enumeratePages(in: pageSize, engine: .textKit1) { page in
    print(page.utf16Range, page.size, page.isOversized)
    return true
}
```

Omit `engine:` to use Core Text. Both engines return UTF-16 ranges in the
original string and reuse their typesetter across pages. Return `false` to
stop early. Use the same engine for display, such as
`PoLabel(pageText, engine: .textKit1)`. Preserve a UTF-16 offset when
switching engines because page boundaries may change.

For reading views, use the same font, paragraph style and width, unlimited
lines, top alignment and `.clip`. A paragraph imported with `.byCharWrapping`
wraps at character boundaries. A line wider or taller than the page occupies
a separate page with `isOversized == true`. Allow at least its reported size
or adjust the content before displaying it. Later text starts on the next page.

## Text decorations

Underlines and strikethroughs support dash patterns and `.byWord`. Use
`PoText.Border` for borders and `PoText.Shadow` for shadows. Foundation's
`NSShadow` lacks a blend mode, so reimport uses `.normal`.

```swift
let heading = PoText("New arrivals")
    .underline([.single, .patternDash, .byWord])
    .shadow(.init(color: .gray, blur: 2, blendMode: .multiply))
```

## Attach controls

```swift
let switchSize = UISwitch().sizeThatFits(.zero)
let settings = PoLabel {
    "Notifications "
    PoText.attachment(size: switchSize) { UISwitch() }
    PoText.attachment(size: CGSize(width: 8, height: 8)) { () -> CALayer in
        let dot = CALayer()
        dot.cornerRadius = 4
        dot.backgroundColor = UIColor.systemGreen.cgColor
        return dot
    }
}
```

Return a fresh view or layer on each call. Each label calls the factory on
the main actor when an occurrence becomes visible. Measurement and bitmap
rendering only reserve its space. Keep persistent control state outside the
factory because a hidden attachment may be recreated. Use
`PoText.attachment(image)` to draw a UIImage directly.

## Interoperate

Use `PoText(nsAttributedString)` or `PoText(attributedString)` to import.
Export using `text.nsAttributedString` or `text.attributedString`.
The bridge copies supported font, color, paragraph, stroke, shadow, decoration
and attachment values. Foundation links round-trip as URLs. The bridge drops
unknown attributes and excludes executable handlers in both directions.
Hosted views and layers round-trip through NSAttributedString as placeholders
with their original size and alignment.
NSAttributedString preserves each gradient under a PoText-specific key and
uses its first color for standard foreground, background or stroke display.
On reimport, changing or removing a standard color overrides the corresponding
gradient in the edited range. A color equal to the exported fallback preserves
the gradient. Swift AttributedString
conversion can drop PoText-specific keys.

Open `PoLabelDemo/PoLabelDemo.xcodeproj` to try the updated examples.
