# CandidateKit

CandidateKit is a smooth, responsive candidate window for macOS input methods
that keeps up with your typing.

It works with AppKit and InputMethodKit, and supports horizontal and vertical
layouts, keyboard navigation, light and dark appearances, and VoiceOver.

<p align="center">
  <img src="Screenshots/horizontal.png" width="99%" alt="Horizontal candidate window">
  <img src="Screenshots/vertical.png" width="49%" alt="Vertical candidate window">
  <img src="Screenshots/vertical-expanded.png" width="49%" alt="Vertical candidate window, expanded to show more columns">
</p>

## Requirements

- macOS 13 or later
- Swift 6.2 or later

## Installation

Add this repository to your project as a Swift package dependency, then link the
`CandidateKit` library to your application target.

## Usage

```swift
import AppKit
import CandidateKit

@MainActor
final class CandidateWindow {
    private let controller = CandidateController()

    /// `textRect` is the frame of the text being composed, in screen coordinates.
    func show(_ words: [String], near textRect: NSRect) {
        controller.onConfirmation = { [weak self] _, candidate in
            print(candidate.displayString)
            self?.controller.hide()
        }
        controller.present(
            CandidatePresentation(candidates: words.map { Candidate(displayString: $0) }),
            at: .near(CandidateAnchor(rect: textRect)))
    }

    /// Returns whether the window used the key.
    func handle(_ event: NSEvent) -> Bool {
        controller.handleKeyEvent(event)
    }
}
```

Pass key events to `handleKeyEvent(_:)` to let the window handle navigation and
selection.

## Preview

The package includes an application for trying out the candidate window:

```sh
swift run CandidateKitPreview
```

## Development

Run the tests:

```sh
swift test
```

Compare the performance of your changes with the last commit:

```sh
Benchmarks/compare.py
```

## McBopomofo

Stable parts of CandidateKit are contributed to
[McBopomofo](https://github.com/openvanilla/McBopomofo). Experimental work stays
in this repository.

## License

CandidateKit is available under the MIT license. See [LICENSE](LICENSE).
