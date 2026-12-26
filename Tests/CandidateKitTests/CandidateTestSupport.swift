import AppKit

@testable import CandidateKit

/// A screen with a menu bar and a Dock, so that tests do not depend on the real one.
@MainActor let testScreen = CandidateScreenGeometry(
    frame: NSRect(x: 0, y: 0, width: 1440, height: 900),
    visibleFrame: NSRect(x: 0, y: 70, width: 1440, height: 800)
)

extension CandidateController {
    /// A panel that shows the candidates near an anchor, or else at the center of the screen.
    static func showing(
        _ candidates: [Candidate],
        selecting index: Int = 0,
        title: String = "",
        configuration: CandidateConfiguration = .default,
        fontSize: CGFloat = 16,
        scrollerStyle: NSScroller.Style? = nil,
        near anchor: NSRect? = nil
    ) -> CandidateController {
        let controller = CandidateController()
        let screens = CandidateScreens(all: [testScreen], main: testScreen)
        controller.placement.screens = { screens }
        if let scrollerStyle { controller.scrollView.scrollerStyle = scrollerStyle }
        controller.present(
            CandidatePresentation(
                candidates: candidates, selectedIndex: index, title: title,
                configuration: configuration, candidateFont: .systemFont(ofSize: fontSize)),
            at: anchor.map { .near(CandidateAnchor(rect: $0)) } ?? .mainScreenCenter)
        return controller
    }

    /// Presents the same content again with a change, keeping the selection.
    func presentAgain(_ change: (inout CandidatePresentation) -> Void) {
        var presentation = presentation
        presentation.selectedIndex = state.selection
        change(&presentation)
        present(presentation, at: .mainScreenCenter)
    }
}
