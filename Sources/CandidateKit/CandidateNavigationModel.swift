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

internal struct CandidateNavigationDecision {
    var selection: Int
    var expanded: Bool?
}

extension CandidatePanelState {
    // Expanded columns hold pageSize candidates each, and rows line up across columns.
    private var columnCount: Int {
        (candidates.count + pageSize - 1) / pageSize
    }

    private func column(_ column: Int) -> Range<Int> {
        column * pageSize..<min((column + 1) * pageSize, candidates.count)
    }

    // Moves to another column while keeping the current row, clamped to a short final column.
    private func sameRow(in column: Int) -> Int {
        min(column * pageSize + selection % pageSize, candidates.count - 1)
    }

    // Arrow keys stop at either end of the list.
    private func stepped(by offset: Int) -> CandidateNavigationDecision {
        .init(selection: min(max(selection + offset, 0), candidates.count - 1))
    }

    // Item steps continue from one end of the list to the other.
    private func wrapped(by offset: Int) -> CandidateNavigationDecision {
        let count = candidates.count
        return .init(selection: ((selection + offset) % count + count) % count)
    }

    func decision(for input: CandidateNavigation) -> CandidateNavigationDecision? {
        guard !candidates.isEmpty else { return nil }
        let decision: CandidateNavigationDecision?
        switch kind {
        case .horizontal: decision = horizontalDecision(for: input)
        case .vertical: decision = verticalDecision(for: input)
        case .verticalExpandable: decision = expandableDecision(for: input)
        }
        // A decision that changes neither the selection nor the expansion is unhandled.
        guard let decision,
            decision.selection != selection || (decision.expanded ?? isExpanded) != isExpanded
        else { return nil }
        return decision
    }

    private func horizontalDecision(
        for input: CandidateNavigation
    ) -> CandidateNavigationDecision? {
        switch input {
        case .home: return .init(selection: 0)
        case .end: return .init(selection: candidates.count - 1)
        // Pages hold consecutive candidates, so item moves step through the whole list.
        case .left: return stepped(by: -1)
        case .right: return stepped(by: 1)
        case .itemBackward: return wrapped(by: -1)
        case .itemForward: return wrapped(by: 1)
        case .up, .pageUp, .down, .pageDown:
            let delta = input == .up || input == .pageUp ? -1 : 1
            guard let page = pages.firstIndex(where: { $0.candidateIndexes.contains(selection) }),
                pages.indices.contains(page + delta)
            else { return nil }
            return pages[page + delta].candidateIndexes.first.map { .init(selection: $0) }
        }
    }

    private func verticalDecision(for input: CandidateNavigation) -> CandidateNavigationDecision? {
        switch input {
        case .home: return .init(selection: 0)
        case .end: return .init(selection: candidates.count - 1)
        case .up: return stepped(by: -1)
        case .down: return stepped(by: 1)
        case .itemBackward: return wrapped(by: -1)
        case .itemForward: return wrapped(by: 1)
        case .left, .pageUp, .right, .pageDown:
            guard candidates.count > pageSize else { return nil }
            return stepped(by: input == .left || input == .pageUp ? -pageSize : pageSize)
        }
    }

    // Stepping out of the first column expands the panel. `updateColumns` applies that rule, so
    // `expanded` is only set by the moves that expand or collapse the panel in place.
    private func expandableDecision(
        for input: CandidateNavigation
    ) -> CandidateNavigationDecision? {
        let currentColumn = selection / pageSize
        switch input {
        case .home: return .init(selection: column(currentColumn).lowerBound)
        case .end: return .init(selection: column(currentColumn).upperBound - 1)
        case .up:
            // Moving up from the first candidate collapses an expanded panel.
            return selection == 0 ? .init(selection: 0, expanded: false) : stepped(by: -1)
        case .down: return stepped(by: 1)
        case .itemBackward: return wrapped(by: -1)
        case .itemForward: return wrapped(by: 1)
        case .left, .pageUp:
            guard isExpanded else { return nil }
            // Moving back from the first column collapses the panel.
            if currentColumn == 0 { return .init(selection: selection, expanded: false) }
            return .init(selection: sameRow(in: currentColumn - 1))
        case .right, .pageDown:
            guard isExpanded else {
                return columnCount > 1 ? .init(selection: selection, expanded: true) : nil
            }
            // Page keys and host page actions advance one column in expanded layouts.
            return .init(selection: sameRow(in: min(currentColumn + 1, columnCount - 1)))
        }
    }
}
