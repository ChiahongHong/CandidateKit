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

@MainActor
internal final class CandidateRenderer {
    private var views: [Int: CandidateItemView] = [:]
    var itemViews: some Sequence<CandidateItemView> { views.values }
    subscript(index: Int) -> CandidateItemView? { views[index] }

    // Reconciles the persistent canvas views with a layout: reuses matching candidate
    // views, replaces the content of changed ones, removes absent ones, and updates decorations.
    // Here "synchronize" means matching views to layout data; it does
    // not finish an animation.
    func synchronize(
        layout: CandidatePanelLayout, selection: Int, colors: CandidateSelectionColors,
        canvas: CandidateCanvasView,
        content: (CandidateLayoutItem) -> CandidateItemContent,
        makeItem: (Int, CandidateItemContent) -> CandidateItemView
    ) {
        canvas.frame = NSRect(origin: .zero, size: layout.documentSize)
        let surviving = Set(layout.items.map(\.candidateIndex))
        for index in Array(views.keys) where !surviving.contains(index) {
            views.removeValue(forKey: index)?.removeFromSuperview()
        }
        for item in layout.items {
            let content = content(item)
            let view: CandidateItemView
            if let old = views[item.candidateIndex] {
                view = old
                view.content = content
            } else {
                view = makeItem(item.candidateIndex, content)
                canvas.addSubview(view)
                views[item.candidateIndex] = view
            }
            view.frame = item.frame
            view.selected = item.candidateIndex == selection
            view.selectionColors = colors
        }
        canvas.spotlightRect = layout.spotlightRect
        canvas.spotlightAlpha = 1
        canvas.separatorRects = layout.separatorRects
    }
}
