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

/// What the panel shows: the selection, the expansion, and the layout and numbering that follow
/// from them. It never touches a window, and every change leaves the layout and numbering
/// up to date.
@MainActor
internal struct CandidatePanelState {
    /// What the layout has to fit.
    struct Environment: Equatable {
        var availableSize: NSSize
        var scrollerStyle: NSScroller.Style

        static let unbounded = Environment(
            availableSize: NSSize(
                width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude),
            scrollerStyle: .overlay)
    }

    let presentation: CandidatePresentation
    let kind: CandidatePanelKind
    let metrics: CandidateMetrics
    let header: CandidateHeader
    private(set) var environment: Environment
    /// -1 while there are no candidates.
    private(set) var selection: Int
    private(set) var isExpanded = false
    private(set) var layout = CandidatePanelLayout.empty
    private(set) var numbering: CandidateNumbering
    private(set) var pages: [CandidateLayoutGroup] = []

    var candidates: [Candidate] { presentation.candidates }
    var pageSize: Int { layout.pageSize ?? presentation.configuration.keys.pageSize }

    init(_ presentation: CandidatePresentation, environment: Environment = .unbounded) {
        self.presentation = presentation
        kind = CandidatePanelKind.resolve(configuration: presentation.configuration)
        let keyLabels = presentation.configuration.keys.labels
        // Keep only widths for the current list, so the cache stays bounded.
        let widths = CandidateTextWidths()
        metrics = CandidateMetrics(
            requestedCandidateFont: presentation.candidateFont,
            requestedIndexFont: presentation.keyLabelFont,
            keyLabelDetails: presentation.configuration.keys.display == .shifted
                ? keyLabels.map(\.displayedText) : nil,
            measureText: { widths.width(of: $0, font: $1) }
        )
        header = CandidateHeader(
            title: presentation.candidates.isEmpty ? "" : presentation.title, metrics: metrics)
        self.environment = environment
        selection = -1
        numbering = CandidateNumbering(range: 0..<0, keyLabels: keyLabels)
        selection = clamped(presentation.selectedIndex)
        updateLayout()
    }

    private func clamped(_ index: Int) -> Int {
        candidates.isEmpty ? -1 : min(max(index, 0), candidates.count - 1)
    }

    mutating func adapt(to newEnvironment: Environment) {
        guard newEnvironment != environment else { return }
        environment = newEnvironment
        updateLayout()
    }

    /// Out-of-range indexes clamp to the nearest candidate.
    mutating func select(_ index: Int) {
        let newSelection = clamped(index)
        guard newSelection != selection else { return }
        selection = newSelection
        followSelection()
    }

    /// Returns false if the navigation leads nowhere.
    mutating func navigate(_ navigation: CandidateNavigation) -> Bool {
        guard let decision = decision(for: navigation) else { return false }
        selection = decision.selection
        if let expanded = decision.expanded, expanded != isExpanded {
            isExpanded = expanded
            updateLayout()
        } else {
            followSelection()
        }
        return true
    }

    /// Numbers a paged vertical list from the row at the top of its viewport.
    /// Returns whether the labels moved.
    mutating func scroll(toOffset offset: CGFloat) -> Bool {
        guard kind == .vertical else { return false }
        // A row takes the first label once the row above it is more than half scrolled away.
        let row = Int((max(0, offset) + metrics.itemHeight / 2) / metrics.rowPitch)
        let first = min(row, max(candidates.count - 1, 0))
        guard first != numbering.range.lowerBound else { return false }
        number(from: first)
        return true
    }

    private mutating func number(from first: Int) {
        numbering.range = first..<max(first, min(first + pageSize, candidates.count))
    }

    private mutating func updateLayout() {
        switch kind {
        case .verticalExpandable:
            updateColumns()
        case .horizontal:
            pages = HorizontalCandidateLayoutEngine.pages(
                candidates: candidates,
                configuration: presentation.configuration,
                metrics: metrics,
                maximumWidth: environment.availableSize.width
            )
            updatePage()
        case .vertical:
            layout = VerticalCandidateLayoutEngine.layout(
                candidates: candidates,
                configuration: presentation.configuration,
                metrics: metrics,
                scrollerStyle: environment.scrollerStyle,
                maximumWidth: environment.availableSize.width,
                maximumHeight: environment.availableSize.height - header.height
            )
            reserveHeader(in: &layout)
            number(from: numbering.range.lowerBound)
        }
    }

    // Laying out a long list is slow, so a new selection only updates what it can change: the
    // page or column that it moves to. A paged vertical list lays out all of its candidates.
    private mutating func followSelection() {
        guard kind != .vertical, !numbering.range.contains(selection) else { return }
        if kind == .horizontal { updatePage() } else { updateColumns() }
    }

    private mutating func updatePage() {
        layout = HorizontalCandidateLayoutEngine.layout(
            pages: pages,
            pageIndex: pages.firstIndex { $0.candidateIndexes.contains(selection) } ?? 0,
            metrics: metrics
        )
        reserveHeader(in: &layout)
        let first = layout.items.first?.candidateIndex ?? 0
        numbering.range = first..<first + layout.items.count
    }

    private mutating func updateColumns() {
        layout = columns(expanded: isExpanded)
        // A selection beyond the first column expands the panel.
        if !isExpanded, selection >= pageSize {
            isExpanded = true
            layout = columns(expanded: true)
        }
        reserveHeader(in: &layout)
        // Shortcuts number the column that holds the selection, or the compact column.
        number(from: max(selection, 0) / pageSize * pageSize)
    }

    private func columns(expanded: Bool) -> CandidatePanelLayout {
        VerticalCandidateLayoutEngine.expandableLayout(
            candidates: candidates,
            configuration: presentation.configuration,
            metrics: metrics,
            selectedIndex: selection,
            expanded: expanded,
            scrollerStyle: environment.scrollerStyle,
            maximumWidth: environment.availableSize.width,
            maximumHeight: environment.availableSize.height - header.height
        )
    }

    private func reserveHeader(in layout: inout CandidatePanelLayout) {
        layout.reserveHeader(
            height: header.height,
            minimumWidth: min(environment.availableSize.width, header.minimumWidth))
    }

    /// The window size to leave room for, so that expanding the panel cannot move it to
    /// another side of the text.
    var reservedWindowSize: NSSize {
        guard kind == .verticalExpandable, !isExpanded, candidates.count > pageSize else {
            return layout.windowSize
        }
        var expanded = columns(expanded: true)
        reserveHeader(in: &expanded)
        return expanded.windowSize
    }

    /// Where a jump from another selection scrolls a paged list to show a whole page,
    /// or nil if the page is already in view.
    func pageScrollOrigin(from previousSelection: Int, in viewport: NSRect) -> NSPoint? {
        guard layout.hasVerticalScroller, abs(selection - previousSelection) > 1 else {
            return nil
        }
        let pageStart = selection / pageSize * pageSize
        let movingForward = selection > previousSelection
        let row = movingForward ? min(pageStart + pageSize, candidates.count) - 1 : pageStart
        guard let frame = layout.item(for: row)?.frame, !viewport.contains(frame) else {
            return nil
        }
        let topRow = movingForward ? max(0, row + 1 - pageSize) : row
        return layout.clampedScrollOrigin(
            NSPoint(x: 0, y: CGFloat(topRow) * metrics.rowPitch))
    }

    func content(of item: CandidateLayoutItem) -> CandidateItemContent {
        let candidate = candidates[item.candidateIndex]
        let label = numbering.label(for: item.candidateIndex)
        return CandidateItemContent(
            candidate: candidate.displayString,
            index: label,
            detail: presentation.configuration.keys.display == .shifted ? label : candidate.detail,
            rects: item.textRects,
            style: metrics.itemStyle)
    }
}

// Widths of the current candidates' text by font, so repeated layouts reuse them.
@MainActor
private final class CandidateTextWidths {
    private var widths: [NSFont: [String: CGFloat]] = [:]

    func width(of text: String, font: NSFont) -> CGFloat {
        if let width = widths[font]?[text] {
            return width
        }
        let width = CandidateMetrics.textWidth(text, font: font)
        widths[font, default: [:]][text] = width
        return width
    }
}
