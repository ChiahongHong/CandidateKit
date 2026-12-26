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

/// The keys that select candidates, and how the panel shows them. A page holds at most one
/// candidate per key, and fewer when the screen has no room for them.
public struct CandidateSelectionKeys: Equatable, Sendable {
    public enum Display: Sendable {
        /// In a column before the candidates.
        case leading
        /// With a Shift symbol after each candidate, in place of the candidate's detail.
        case shifted
        /// Not shown, and no key selects a candidate.
        case hidden
    }

    public var characters: String
    public var display: Display

    public init(_ characters: String, display: Display = .leading) {
        self.characters = characters
        self.display = display
    }

    var pageSize: Int { max(1, characters.count) }

    var labels: [CandidateKeyLabel] {
        guard display != .hidden else { return [] }
        return characters.map {
            CandidateKeyLabel(
                key: String($0), displayedText: display == .shifted ? "⇧ \($0)" : String($0))
        }
    }
}

/// Everything that the panel shows, apart from where it goes.
public struct CandidatePresentation {
    public var candidates: [Candidate]
    /// A non-empty list always has a selection, so `selectedIndex` clamps to its bounds.
    public var selectedIndex: Int
    /// Shown above the candidates unless it is empty.
    public var title: String
    public var configuration: CandidateConfiguration
    public var candidateFont: NSFont
    /// Only the font family is used; the label size always follows `candidateFont`.
    public var keyLabelFont: NSFont
    /// The appearance and accent color of the client application, or the system's when nil.
    public var clientAppearance: NSAppearance?
    public var clientBundleIdentifier: String?

    public init(
        candidates: [Candidate],
        selectedIndex: Int = 0,
        title: String = "",
        configuration: CandidateConfiguration = .default,
        candidateFont: NSFont = .systemFont(ofSize: 16),
        keyLabelFont: NSFont = .systemFont(ofSize: 16),
        clientAppearance: NSAppearance? = nil,
        clientBundleIdentifier: String? = nil
    ) {
        self.candidates = candidates
        self.selectedIndex = selectedIndex
        self.title = title
        self.configuration = configuration
        self.candidateFont = candidateFont
        self.keyLabelFont = keyLabelFont
        self.clientAppearance = clientAppearance
        self.clientBundleIdentifier = clientBundleIdentifier
    }
}

/// Where the panel goes.
public enum CandidatePosition {
    case mainScreenCenter
    /// Beside the text, on the first side that has room for the panel.
    case near(CandidateAnchor)
}

/// The text that the panel belongs to, in screen coordinates.
public struct CandidateAnchor {
    public var rect: NSRect
    public var usesVerticalText: Bool
    public var compositionRect: NSRect?
    public var compositionLeadingX: CGFloat?
    /// Called only when the panel goes to the right of the composition.
    public var compositionTrailingX: (() -> CGFloat)?

    public init(
        rect: NSRect,
        usesVerticalText: Bool = false,
        compositionRect: NSRect? = nil,
        compositionLeadingX: CGFloat? = nil,
        compositionTrailingX: (() -> CGFloat)? = nil
    ) {
        self.rect = rect
        self.usesVerticalText = usesVerticalText
        self.compositionRect = compositionRect
        self.compositionLeadingX = compositionLeadingX
        self.compositionTrailingX = compositionTrailingX
    }
}
