import AppKit
import XCTest

@testable import CandidateKit

@MainActor
final class VerticalExpansionTests: XCTestCase {
    func testWideLaterColumnIsFullyVisibleAndScrollingIsStable() throws {
        for style: NSScroller.Style in [.overlay, .legacy] {
            for length in [40, 300] {
                let controller = CandidateController.showing(
                    (0..<54).map {
                        Candidate(
                            displayString: String(repeating: "字", count: $0 < 45 ? 2 : length))
                    },
                    configuration: CandidateConfiguration(
                        orientation: .vertical, animationDuration: 0),
                    scrollerStyle: style)
                defer { controller.hide() }
                XCTAssertTrue(controller.navigate(.right))
                let initialWidth = controller.state.layout.windowSize.width
                controller.selectedCandidateIndex = 45

                let item = try XCTUnwrap(controller.state.layout.item(for: 45))
                let viewport = controller.scrollView.documentVisibleRect
                XCTAssertGreaterThan(controller.state.layout.windowSize.width, initialWidth)
                XCTAssertLessThanOrEqual(
                    controller.state.layout.windowSize.width,
                    controller.state.environment.availableSize.width)
                XCTAssertTrue(viewport.contains(item.frame))
                XCTAssertEqual(controller.renderer[45]?.frame, item.frame)
                XCTAssertEqual(controller.candidateIndexAtKeyLabelIndex(0), 45)
                controller.ensureSelectionVisible()
                XCTAssertEqual(controller.scrollView.documentVisibleRect, viewport)
            }
        }
    }

    func testRightExpandsBeforeMoving() throws {
        let controller = makeController(count: 30, selected: 2)
        defer { controller.hide() }
        var selections: [Int] = []
        controller.onSelectionChange = { index, _ in selections.append(index) }
        let firstFrame = controller.state.layout.item(for: 2)?.frame

        XCTAssertTrue(controller.navigate(.right))
        XCTAssertTrue(controller.state.isExpanded)
        XCTAssertEqual(controller.state.selection, 2)
        XCTAssertEqual(controller.state.layout.item(for: 2)?.frame, firstFrame)
        XCTAssertTrue(selections.isEmpty)

        XCTAssertTrue(controller.navigate(.right))
        XCTAssertEqual(controller.state.selection, 11)
        XCTAssertEqual(selections, [11])
        XCTAssertEqual(Set(controller.state.layout.items.map(\.frame.minX)).count, 4)
        XCTAssertEqual(controller.candidateIndexAtKeyLabelIndex(0), 9)
        XCTAssertEqual(controller.candidateIndexAtKeyLabelIndex(8), 17)
        XCTAssertEqual(
            controller.renderer.itemViews.filter { $0.content.index != nil }
                .map(\.candidateIndex).sorted(),
            Array(9..<18))
    }

    func testColumnNavigationClampsShortFinalColumnAndCollapsesFromFirst() {
        let controller = makeController(count: 20, selected: 7)
        defer { controller.hide() }
        XCTAssertTrue(controller.navigate(.right))
        XCTAssertTrue(controller.navigate(.right))
        XCTAssertEqual(controller.state.selection, 16)
        XCTAssertTrue(controller.navigate(.right))
        XCTAssertEqual(controller.state.selection, 19)
        XCTAssertFalse(controller.navigate(.right))
        XCTAssertTrue(controller.navigate(.left))
        XCTAssertEqual(controller.state.selection, 10)
        XCTAssertTrue(controller.navigate(.left))
        XCTAssertEqual(controller.state.selection, 1)
        XCTAssertTrue(controller.navigate(.left))
        XCTAssertFalse(controller.state.isExpanded)
        XCTAssertEqual(controller.state.selection, 1)
        XCTAssertEqual(controller.state.layout.items.count, 9)
    }

    func testDownAcrossFirstColumnExpandsAndHomeEndStayInColumn() {
        let controller = makeController(count: 20, selected: 8)
        defer { controller.hide() }
        XCTAssertTrue(controller.navigate(.down))
        XCTAssertTrue(controller.state.isExpanded)
        XCTAssertEqual(controller.state.selection, 9)
        XCTAssertTrue(controller.navigate(.end))
        XCTAssertEqual(controller.state.selection, 17)
        XCTAssertTrue(controller.navigate(.home))
        XCTAssertEqual(controller.state.selection, 9)
        XCTAssertTrue(controller.navigate(.up))
        XCTAssertEqual(controller.state.selection, 8)
    }

    func testHorizontalOverflowStopsAtFinalColumnWithoutTrailingGap() throws {
        for style in [NSScroller.Style.legacy, .overlay] {
            let controller = makeController(count: 80, selected: 0)
            defer { controller.hide() }
            controller.handlePreferredScrollerStyleChange(to: style)
            XCTAssertTrue(controller.navigate(.right))
            XCTAssertTrue(controller.scrollView.hasHorizontalScroller)
            XCTAssertFalse(controller.scrollView.hasVerticalScroller)
            controller.selectedCandidateIndex = 72
            let lastColumn = try XCTUnwrap(controller.state.layout.item(for: 72))
            XCTAssertEqual(
                controller.scrollView.contentView.bounds.maxX, lastColumn.frame.maxX, accuracy: 1)
            XCTAssertEqual(controller.state.layout.documentSize.width, lastColumn.frame.maxX)
            XCTAssertLessThanOrEqual(
                lastColumn.frame.maxY, controller.scrollView.contentView.bounds.maxY)
            XCTAssertTrue(controller.navigate(.left))
            XCTAssertEqual(controller.state.selection, 63)
        }
    }

    func testPageNavigationPreservesRowAndReturnsToFirstColumn() {
        let controller = makeController(count: 100, selected: 2)
        defer { controller.hide() }
        XCTAssertTrue(controller.navigate(.right))
        XCTAssertTrue(controller.navigate(.pageDown))
        XCTAssertEqual(controller.state.selection, 11)
        XCTAssertTrue(controller.navigate(.pageUp))
        XCTAssertEqual(controller.state.selection, 2)
        XCTAssertTrue(controller.navigate(.pageUp))
        XCTAssertFalse(controller.state.isExpanded)
    }

    private func makeController(count: Int, selected: Int) -> CandidateController {
        .showing(
            (0..<count).map { Candidate(displayString: "字\($0)") }, selecting: selected,
            configuration: CandidateConfiguration(orientation: .vertical, animationDuration: 0))
    }
}
