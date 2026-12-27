// Copyright (c) 2026 and onwards Chiahong Hong.
//
// Permission is hereby granted, free of charge, to any person
// obtaining a copy of this software and associated documentation
// files (the "Software"), to deal in the Software without
// restriction, including without limitation the rights to use,
// copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the
// Software is furnished to do so, subject to the following
// conditions:
//
// The above copyright notice and this permission notice shall be
// included in all copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
// OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
// NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
// HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
// WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
// FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
// OTHER DEALINGS IN THE SOFTWARE.

import AppKit
import CandidateKit

struct Panel {
    enum Kind: String, CaseIterable { case horizontal, paged, expandable }
    enum Position: String { case near, center }

    var kind: Kind
    var count: Int
    var position = Position.near
    var animationDuration = 0.0
}

/// Shows candidates with the same calls as `show(candidateWindowWith:client:)` in the input method.
@MainActor
final class BenchmarkHost: NSObject, CandidateControllerDelegate {
    let controller = CandidateController()

    /// Different seeds give different characters, and the same seed always gives the same ones.
    func update(_ panel: Panel, seed: Int) {
        controller.hide()
        let configuration = CandidateConfiguration(
            orientation: panel.kind == .horizontal ? .horizontal : .vertical,
            allowsExpansion: panel.kind == .expandable,
            keys: CandidateSelectionKeys("123456789", display: .leading),
            animationDuration: panel.animationDuration)
        controller.delegate = self
        controller.present(
            CandidatePresentation(
                candidates: candidates(panel.count, seed: seed),
                configuration: configuration,
                candidateFont: .systemFont(ofSize: 16),
                keyLabelFont: .systemFont(ofSize: 16),
                clientBundleIdentifier: "com.apple.TextEdit"),
            at: panel.position == .center ? .mainScreenCenter : .near(anchor))
    }

    private var anchor: CandidateAnchor {
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let text = NSRect(x: screen.minX + 60, y: screen.maxY - 80, width: 10, height: 20)
        return CandidateAnchor(
            rect: text, compositionLeadingX: text.minX, compositionTrailingX: { text.maxX })
    }

    private func candidates(_ count: Int, seed: Int) -> [Candidate] {
        (0..<count).map { index in
            let firstIdeograph = 0x4E00
            let scalar = UnicodeScalar(firstIdeograph + (seed * 601 + index * 7) % 20000)!
            return Candidate(
                displayString: index % 9 == 8 ? "\(scalar)\(scalar)詞" : "\(scalar)",
                accessibilityReading: "ㄧˋ")
        }
    }

    func candidateController(
        _ controller: CandidateController, didSelectCandidateAtIndex index: UInt
    ) {}

    func candidateController(
        _ controller: CandidateController, requestExplanationFor candidate: String, reading: String
    ) -> String? {
        nil
    }
}
