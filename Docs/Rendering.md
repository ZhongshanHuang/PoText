# PoText rendering

The library product contains one target, PoText. The former implementation lives
in Tests/TextKitReference as a test dependency. Its original regression cases
are under Tests/PoTextTests/Reference. They exercise the baseline only.
ComparisonTests imports both engines. LayoutTests and DisplayTests exercise
the current product.

## Data flow

1. The builder produces a String and ordered, non-overlapping UTF-16 ranges.
   Swift String and Array provide copy-on-write storage. A run carries typed
   typography, paragraph and paint values, an optional action ID, and optional
   image or hosted attachment metadata. UIView, CALayer and callbacks stay on
   the main actor.
2. TextLayoutEngine resolves fonts for the supplied traits. A private Core Text
   typesetter breaks lines and uses run delegates for attachment metrics.
   Measurement shares the same line and truncation decisions and skips glyph
   extraction, cluster rectangles and attachment placements.
3. Truncator rebuilds only the last displayed line. The source remains intact.
   It measures candidate lines including the token, using composed-character
   boundaries. A token wider than the available slot is shortened at a character
   boundary. TextIndexMap records the retained prefix, token and suffix. Both
   source and token offsets are logical UTF-16 offsets even for RTL runs.
4. TextLayout captures glyphs, fonts, positions and hit regions. CTLine,
   CTTypesetter, delegate objects and CTRun are local to layout. Public
   geometry queries never acquire a lock or invoke the typesetter.
5. TextRenderer draws in UIKit coordinates using Core Graphics and Core Text.
   It resolves dynamic colors within the request's traits. The renderer draws
   images. AttachmentHost installs controls and layers using a factory keyed
   by ID and tracks each occurrence by ID, origin and offset.

## Display consistency

PoLabel holds desired content separately from the committed DisplaySnapshot.
A configuration change invalidates the measurement and geometry caches.
When text changes but exact UTF-8 bytes, run boundaries, typography, paragraph
values and attachment metrics match, the label can reuse the existing glyphs.
A color change then redraws with the replacement paint. Updating a registered
callback needs no redraw. Press feedback uses a separate CAShapeLayer.

The label stores a single width measurement and the latest reusable layout.
A precomputed layout is adopted only under compatible environmental and size
constraints. The original text remains available for reflow after resizing.
A label measures height with an unconstrained height proposal, and renders
with its actual bounds. A size query never replaces the displayed snapshot.

The main actor coalesces changes in layoutSubviews. RenderCoordinator cancels
superseded requests and verifies their generation before commit. The view also
checks its current size. The bitmap, origin, hit map and hosted attachments
change in the same main-actor commit. When the previous image remains visible,
touches consult that image's snapshot. Clearing content, changing size during
layout or opting into clearsBeforeDisplay removes the previous presentation.
Cancel a press when replacing its snapshot. A consumed long press cannot also
trigger a tap.

## Scheduling and limits

The shared scheduler runs up to half the active CPU count, clamped to 1–4 jobs.
Visible requests take priority over queued precomputation. Queued cancellation
removes a pending continuation. Active requests check cancellation between
lines and before commit. An individual Core Text call runs to completion.

The initial budget is 24 Mi pixels of concurrent bitmap allocation. Each
bitmap is capped at 16 Mi pixels. Empty, invalid and oversized canvases return
nil. Use TextRenderer.draw in an existing context for custom output sizes.
These bounds do not include displayed images, caches or Core Text allocations.
They are initial choices pending device profiling.

The first Core Text implementation uses the widest free interval per row
around rectangular exclusions. It does not support arbitrary Bézier exclusion
paths, multiple fragments around a hole or full paragraph justification.
Paragraph properties are taken from the first run of each paragraph.
Foundation import supports a subset of attributes. A custom action must be
registered on the label. Hosted views do not appear in exported bitmaps.
These differences matter when adopting the new API.

## Reproducing validation

From the package root, select an installed simulator and run:

```sh
destination='platform=iOS Simulator,name=iPhone 18 Pro,OS=27.2'
xcodebuild -scheme PoText -destination "$destination" -parallel-testing-enabled NO \
  -configuration Release ENABLE_TESTABILITY=YES OTHER_SWIFT_FLAGS=-DPOTEXT_COMPARE_LAYOUT test
xcodebuild -scheme PoText -destination "$destination" -parallel-testing-enabled NO \
  -enableThreadSanitizer YES test
xcodebuild -project PoLabelDemo/PoLabelDemo.xcodeproj -scheme PoLabelDemo \
  -destination "$destination" -parallel-testing-enabled NO \
  -only-testing:PoLabelDemoUITests/PoLabelDemoUITests/testAttachmentCanToggle \
  -only-testing:PoLabelDemoUITests/PoLabelDemoUITests/testExpandCustomToken test
```

The UI test runner targets iOS 17+ for the installed XCTest runtime. The
library and demo app still target iOS 15.

### Local diagnostic sample

Xcode 27.2, iOS 27.2 iPhone 18 Pro simulator, Release. ComparisonTests uses the
median of 11 layout calls per engine, with input conversion outside the timed
region. Both engines receive the same 17 pt text, spacing and container.
The long case repeats a paragraph 260 times in 220 × 2000 pt. The middle case
repeats it 80 times and limits output to one line in 180 × 28 pt.

| Workload | TextKit reference | Core Text |
| --- | ---: | ---: |
| Long text | 8.34 ms | 1.29 ms |
| Middle truncation | 10.55 ms | 1.81 ms |

These measurements cover layout only. Exact line breaks and metadata differ
between engines. They give no evidence about frame rate, memory peaks or
real-device latency. The optional seven original XCTest benchmarks remain
behind POTEXT_RUN_PERFORMANCE_TESTS and measure only the reference engine.
