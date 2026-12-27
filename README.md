# CandidateKit

Copyright (c) 2026 and onwards Chiahong Hong.

CandidateKit provides horizontal and vertical candidate windows for AppKit and
InputMethodKit applications. It supports paged and expandable layouts, custom
selection keys and fonts, candidate details, keyboard navigation, and VoiceOver.

## Requirements

- macOS 13 or later
- Swift 6.2 or later
- Candidate windows must be used on the main actor

## Integration

Add `Packages/CandidateKit` as a local Swift package dependency in Xcode, then
link the `CandidateKit` library product to the application target. Import
`CandidateKit` in Swift files that use the candidate window.

## Usage

Describe what the window shows with a `CandidatePresentation`, then present it
near the text that it belongs to:

```swift
import AppKit
import CandidateKit

@MainActor
final class ExampleHost: NSObject, CandidateControllerDelegate {
    private let words = ["小麥注音", "注音", "因"]
    private let controller = CandidateController()

    func showCandidates(near text: NSRect) {
        controller.delegate = self
        controller.present(
            CandidatePresentation(
                candidates: words.map { Candidate(displayString: $0) },
                configuration: CandidateConfiguration(
                    orientation: .vertical, keys: CandidateSelectionKeys("123"))),
            at: .near(CandidateAnchor(rect: text)))
    }

    func candidateController(
        _ controller: CandidateController, didSelectCandidateAtIndex index: UInt
    ) {
        print(words[Int(index)])
        controller.hide()
    }

    func candidateController(
        _ controller: CandidateController,
        requestExplanationFor candidate: String,
        reading: String
    ) -> String? {
        nil
    }
}
```

Keep the delegate alive for as long as the window is used. Its reference in the
controller is weak. `requestExplanationFor` supplies the text that VoiceOver
speaks for a candidate, and can return `nil` when there is none.

Call `present(_:at:)` again whenever anything changes. Each presentation
replaces the one before it, including the selection, so set `selectedIndex` to
keep a selection. The presentation also holds the title, the fonts, and the
client's appearance. `move(to:)` moves the window without changing its content.

`CandidateSelectionKeys` holds the keys and how they are shown: in a column
before the candidates, after each candidate with a Shift symbol, or not at all.
A page holds at most one candidate per key. Hosts can pass eligible key events to
`handleKeyEvent(_:)` or use the navigation methods directly.

## Preview and tests

Run these commands from the repository root. The preview is a
standalone macOS application for inspecting candidate layouts and interactions;
it does not install or run an input method.

### Launch the preview

```sh
swift run --package-path Packages/CandidateKit CandidateKitPreview
```

The default preview uses the `candidates` sample, horizontal orientation,
16 pt text, numeric selection keys (`123456789`), and the system appearance.
The first candidate is selected. Expansion is enabled, but it only applies to
vertical windows; horizontal windows are always paged.

Options can be combined, for example:

```sh
swift run --package-path Packages/CandidateKit CandidateKitPreview --sample=plain-associated --vertical --letter-keys --font-size=24
swift run --package-path Packages/CandidateKit CandidateKitPreview --sample=long-list --vertical --expanded --last
swift run --package-path Packages/CandidateKit CandidateKitPreview --paged --dark --black-background --accent
```

### Command-line options

| Option | Behavior |
| --- | --- |
| `--sample=NAME` | Select one of the eight samples listed below. Defaults to `candidates`; an unrecognized name also uses `candidates`. |
| `--vertical` | Use a vertical candidate window instead of the default horizontal window. |
| `--paged` | Disable expansion in vertical windows and use paged navigation. Horizontal windows are always paged. |
| `--expanded` | Send an initial Right navigation action to a vertical window, which expands it. Use with `--vertical`, expansion enabled, and enough candidates to expand. Horizontal windows ignore it. |
| `--last` | Initially select the last candidate in the sample. |
| `--letter-keys` | Use `asdfzxcvb` instead of `123456789` for selection keys. |
| `--font-size=SIZE` | Set the candidate font size to `12`, `16`, `24`, or `32` pt. Other values leave the default 16 pt size unchanged. |
| `--light` | Use the light appearance instead of following the system. |
| `--dark` | Use the dark appearance instead of following the system. Takes precedence over `--light`. |
| `--black-background` | Show a black backdrop behind the candidate window. This is independent of its appearance. |
| `--accent` | Open the accent color comparison window. |
| `--tooltip` | Set the candidate window header to `聯想詞`. |
| `--short-list` | Select the `short-list` sample when `--sample` is absent. |
| `--many-candidates` | Select the `long-list` sample when `--sample` is absent. Takes precedence over `--short-list`. |

Use the `--sample=NAME` and `--font-size=SIZE` forms with an equals sign.
`--sample` takes precedence over both sample shortcut flags. `--expanded` does
not override `--paged`; it sends the Right navigation action under the selected
display mode.

### Samples

| `--sample` value | Contents and purpose |
| --- | --- |
| `candidates` | Chinese candidates beginning with `小麥注音`, `注音`, and `因`, with ordinary selection labels. |
| `associated` | Automatic associated phrases with a `注音…` header and trailing `⇧ ⏎` hints. Press Shift-Return to confirm the highlighted phrase. |
| `plain-associated` | Associated phrases with trailing `⇧ 1` or `⇧ a` hints. Press Shift plus the indicated selection key to confirm. |
| `numbers` | Three representations of 123, including `一百二十三` and `壹佰貳拾參`, with shifted selection-key hints. |
| `icu` | Foundation text-transform results with shifted selection-key hints. |
| `details` | Candidates with optional trailing details, a header, and a long detail for checking alignment and truncation. |
| `short-list` | Five candidates for checking a short list. |
| `long-list` | 201 candidates for checking expansion, scrolling, and navigation near the end of a list. |

Shifted selection-key hints follow the current page or column. Unselected
hints use the detail color; selected hints use the selection text color.
Switch to `candidates` to compare trailing hints with ordinary leading labels.
These samples supply demonstration data, not input-method conversion logic.

### Menus and keyboard controls

The preview provides four menus in addition to its application menu. Choice
submenus mark the current setting with a checkmark. Changing orientation,
display mode, font size, or theme preserves the active sample, its selection,
and its selection-key hints. An expanded window collapses unless its selection
lies beyond the first column.

| Menu | Controls |
| --- | --- |
| Layout | Horizontal (Command-1), Vertical (Command-2); Expandable (Command-3) or Paged (Command-4) for vertical windows; font sizes 12, 16, 24, and 32 pt; numeric or letter selection keys. |
| Samples | All eight samples listed above. |
| Appearance | System (Command-S), Light (Command-L), or Dark (Command-D) theme; Desktop (Command-T), White (Command-W), or Black (Command-B) backdrop; Accent Color Comparison (Command-A). Theme and backdrop are independent. |
| Placement | Center (Command-0), Above Anchor (Command-5), Left of Composition (Command-6), Right of Composition (Command-7), and Hide Guides (Command-8). |

Use arrow keys, Page Up/Down, Home/End, and Tab/Shift-Tab to navigate. Ordinary
samples support selection keys and Return to confirm; action samples use the
Shift combinations displayed beside their candidates. The terminal prints
highlight and confirmation events. Quit the preview with Command-Q.

In an expanded vertical window, Page Down advances one column and Page Up moves
back one column. These keys match the host page actions and accessibility page
actions rather than jumping a full viewport. Home and End select the first and
last candidates in the current column. In horizontal and paged vertical windows,
Page Down and Page Up move by one page, and Home and End select the first and
last candidates of the whole list.
Tab and Shift-Tab move through candidates and wrap at either end of the list.

### Run tests

Run the complete package test suite:

```sh
swift test --package-path Packages/CandidateKit
```

Use `--filter` to run a specific test class, for example:

```sh
swift test --package-path Packages/CandidateKit --filter VerticalExpansionTests
swift test --package-path Packages/CandidateKit --filter CandidateAccessibilityTests
swift test --package-path Packages/CandidateKit --filter CandidatePlacementTests
```

### Compare performance

Before calling a change faster, compare it with the version before it. A change
that speeds up one operation often slows down another, so the comparison always
covers all of them:

```sh
Packages/CandidateKit/Benchmarks/compare.py              # HEAD against the working tree
Packages/CandidateKit/Benchmarks/compare.py main         # another commit against the working tree
Packages/CandidateKit/Benchmarks/compare.py main feature # two commits
```

It takes 15 to 25 minutes. Candidate windows flash in the corner of the screen
the whole time, and heavy work on the same Mac changes the numbers. The commits
must have `present(_:at:)`, because the benchmark calls it like the input method.

| Scenarios | What they cover |
| --- | --- |
| `paused` | Every operation with a pause before it, like typing: open, update, hide, move, change the page, jump to the end, scroll, click, expand, and collapse. Lists have 9, 200, and 469 candidates. |
| `continuous` | The same operations without pauses, like a held key or a fast scroll. Lists have 9 to 1,000 candidates, near text and at the center of the screen. |
| `animation` | The first frame, the longest frame, and the work per frame of expanding and collapsing. |
| `server` | The CPU load on the app and the window server at 60 operations a second. |
| `memory` | What a panel adds to a new process. |

Times end when the changes are sent to the window server, not when CandidateKit
returns. `instructions` and `cycles` are the steadiest numbers, because the
processor runs slower when it has little to do. `scroll-new-row` reaches rows
that were never drawn, and `scroll-seen-row` returns to rows that were.

The old version runs twice in every round to show how much the numbers change by
chance. Scenarios that look worse are measured again, and `WORSE` lists the ones
that are worse both times. The exit status is 1 if there are any. A difference
under about 5% can go unnoticed.

## License

CandidateKit is released under the MIT license. The full license text appears
in the library source file headers.
