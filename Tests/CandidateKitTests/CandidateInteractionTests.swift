import AppKit
import XCTest

@testable import CandidateKit

@MainActor
final class CandidateInteractionTests: XCTestCase {
    func testDragUsesEuclideanThresholdAndSuppressesMouseUp() {
        var tracker = CandidatePanelDragTracker()
        tracker.begin(
            pointerLocation: NSPoint(x: 100, y: 100),
            windowOrigin: NSPoint(x: 50, y: 60)
        )

        XCTAssertNil(tracker.updatedWindowOrigin(pointerLocation: NSPoint(x: 103, y: 100)))
        let draggedOrigin = tracker.updatedWindowOrigin(
            pointerLocation: NSPoint(x: 103.01, y: 100)
        )
        XCTAssertEqual(draggedOrigin?.x ?? 0, 53.01, accuracy: 0.0001)
        XCTAssertEqual(draggedOrigin?.y, 60)
        XCTAssertTrue(tracker.end())
        XCTAssertFalse(tracker.end())
    }

    func testCandidateViewSingleClickSelectsAndDoubleClickConfirmsDirectly() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 40),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        let candidate = Candidate(displayString: "Candidate")
        let size = NSSize(width: 100, height: defaultMetrics.itemHeight)
        let view = CandidateItemView(
            candidateIndex: 4,
            content: CandidateItemContent(
                candidate: candidate.displayString, index: "1",
                rects: defaultMetrics.textRects(
                    for: candidate, in: size, showsIndexColumn: true, showsDetail: false,
                    candidateColumnWidth: defaultMetrics.candidateWidth(of: candidate)),
                style: defaultMetrics.itemStyle))
        view.frame = NSRect(origin: .zero, size: size)
        window.contentView?.addSubview(view)
        var selectedIndexes: [Int] = []
        var confirmedIndexes: [Int] = []
        view.onSelect = { selectedIndexes.append($0) }
        view.onConfirm = { confirmedIndexes.append($0) }

        view.mouseUp(with: try XCTUnwrap(mouseUpEvent(window: window, clickCount: 1)))
        view.mouseUp(with: try XCTUnwrap(mouseUpEvent(window: window, clickCount: 2)))

        XCTAssertEqual(selectedIndexes, [4])
        XCTAssertEqual(confirmedIndexes, [4])
    }

    func testFrameTransitionSuppressesCandidateActions() throws {
        let controller = CandidateController.showing(
            uniformCandidates(20),
            configuration: CandidateConfiguration(orientation: .vertical, animationDuration: 10))
        defer { controller.hide() }
        var confirmations: [Int] = []
        controller.onConfirmation = { index, _ in confirmations.append(index) }

        XCTAssertTrue(controller.navigate(.right))
        XCTAssertTrue(controller.isFrameTransitionActive)
        let view = try XCTUnwrap(controller.renderer[1])
        view.onSelect?(1)
        view.onConfirm?(1)

        XCTAssertEqual(controller.state.selection, 0)
        XCTAssertTrue(confirmations.isEmpty)
    }

    func testVerticalPageNavigationPreservesOffsetAndRelativeCommitUsesAnchor() {
        var configuration = CandidateConfiguration.default
        configuration.orientation = .vertical
        configuration.allowsExpansion = false
        let controller = CandidateController.showing(
            uniformCandidates(30), selecting: 3, configuration: configuration)
        var confirmedIndex: Int?
        controller.onConfirmation = { index, _ in confirmedIndex = index }
        var observedViewport: (index: Int, minY: CGFloat, anchor: Int)?
        controller.onSelectionChange = { [weak controller] index, _ in
            guard let controller else { return }
            observedViewport = (
                index, controller.scrollView.contentView.bounds.minY,
                controller.state.numbering.range.lowerBound
            )
        }

        XCTAssertTrue(controller.navigate(.pageDown))
        // The selection callback already sees the scrolled viewport and its numbering.
        XCTAssertEqual(observedViewport?.index, 12)
        XCTAssertEqual(observedViewport?.minY, 9 * 29)
        XCTAssertEqual(observedViewport?.anchor, 9)
        controller.onSelectionChange = nil
        XCTAssertEqual(controller.state.numbering.range.lowerBound, 9)
        XCTAssertEqual(controller.state.selection, 12)
        XCTAssertEqual(controller.scrollView.contentView.bounds.minY, 9 * 29)
        XCTAssertEqual(controller.candidateIndexAtKeyLabelIndex(0), 9)
        XCTAssertTrue(controller.commitCandidate(matchingIndexLabel: "3"))
        XCTAssertEqual(confirmedIndex, 11)

        scroll(controller, toRow: 5)
        controller.selectedCandidateIndex = 8
        XCTAssertTrue(controller.navigate(.pageUp))
        XCTAssertEqual(controller.state.numbering.range.lowerBound, 0)
        XCTAssertEqual(controller.state.selection, 0)
        controller.hide()
    }

    func testVerticalDynamicNumberingThresholdAndBottomClamp() throws {
        var configuration = CandidateConfiguration.default
        configuration.orientation = .vertical
        configuration.allowsExpansion = false
        let controller = CandidateController.showing(
            uniformCandidates(20), selecting: 0, configuration: configuration)

        controller.scrollView.contentView.scroll(to: NSPoint(x: 0, y: 14))
        controller.scrollBoundsDidChange()
        XCTAssertEqual(controller.state.numbering.range.lowerBound, 0)

        controller.scrollView.contentView.scroll(to: NSPoint(x: 0, y: 15))
        controller.scrollBoundsDidChange()
        XCTAssertEqual(controller.state.numbering.range.lowerBound, 1)
        XCTAssertEqual(controller.candidateIndexAtKeyLabelIndex(0), 1)
        var confirmedIndex: Int?
        controller.onConfirmation = { index, _ in confirmedIndex = index }
        XCTAssertTrue(controller.commitCandidate(matchingIndexLabel: "1"))
        XCTAssertEqual(confirmedIndex, 1)

        scroll(controller, toRow: 18)
        let finalItem = try XCTUnwrap(controller.state.layout.item(for: 19))
        XCTAssertEqual(controller.scrollView.contentView.bounds.maxY, finalItem.frame.maxY)
        XCTAssertEqual(controller.state.numbering.range.lowerBound, 11)

        controller.scrollView.contentView.scroll(to: .zero)
        controller.scrollBoundsDidChange()
        XCTAssertEqual(controller.state.numbering.range.lowerBound, 0)
        controller.hide()
    }

    private func scroll(_ controller: CandidateController, toRow row: Int) {
        let origin = NSPoint(x: 0, y: CGFloat(row) * controller.state.metrics.rowPitch)
        controller.scrollView.contentView.scroll(
            to: controller.state.layout.clampedScrollOrigin(origin))
    }

    private var defaultMetrics: CandidateMetrics {
        CandidateMetrics(
            requestedCandidateFont: .systemFont(ofSize: 16),
            requestedIndexFont: .systemFont(ofSize: 8)
        )
    }

    private func uniformCandidates(_ count: Int) -> [Candidate] {
        (0..<count).map { Candidate(displayString: "\($0)") }
    }

    private func mouseUpEvent(
        window: NSWindow,
        locationY: CGFloat = 10,
        clickCount: Int
    ) -> NSEvent? {
        NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: NSPoint(x: 10, y: locationY),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: clickCount,
            pressure: 0
        )
    }
}
