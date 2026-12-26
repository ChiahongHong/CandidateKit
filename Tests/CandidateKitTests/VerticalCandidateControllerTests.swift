import AppKit
import XCTest

@testable import CandidateKit

@MainActor
final class VerticalCandidateControllerTests: XCTestCase {
    func testLongCandidatesUseScreenWidthInsteadOfFixedEmLimit() throws {
        let configuration = CandidateConfiguration(orientation: .vertical)
        for characterCount in [40, 100] {
            let candidate = Candidate(displayString: String(repeating: "永", count: characterCount))
            let metrics = defaultMetrics
            let layout = VerticalCandidateLayoutEngine.expandableLayout(
                candidates: [candidate], configuration: configuration, metrics: metrics,
                selectedIndex: 0,
                expanded: false, scrollerStyle: .overlay, maximumWidth: 1024)
            let naturalWidth =
                metrics.intrinsicWidth(for: candidate, showsIndexColumn: true)
                + metrics.candidateFont.pointSize * CandidateStyle.Spacing.opticalTrailingEm
            XCTAssertEqual(layout.windowSize.width, min(naturalWidth, 1024))
        }
    }

    func testHeightLimitFitsWholeRows() throws {
        let configuration = CandidateConfiguration(orientation: .vertical)
        let candidates = (0..<20).map { _ in Candidate(displayString: "字") }
        for (height, expectedRows) in [(28.0, 1), (85.0, 2), (86.0, 3), (260.0, 9), (347.0, 9)] {
            let layout = VerticalCandidateLayoutEngine.layout(
                candidates: candidates, configuration: configuration, metrics: defaultMetrics,
                scrollerStyle: .overlay, maximumHeight: height)
            XCTAssertEqual(layout.pageSize, expectedRows)
            XCTAssertEqual(layout.windowSize.height, CGFloat(expectedRows) * 29 - 1)
            XCTAssertLessThanOrEqual(layout.windowSize.height, height)
        }
    }

    func testScreenHeightUpdatesPagingNumberingAndExpansion() throws {
        let bounds = testScreen.visibleFrame
        for expandable in [false, true] {
            for style: NSScroller.Style in [.overlay, .legacy] {
                let configuration = CandidateConfiguration(
                    orientation: .vertical, allowsExpansion: expandable, animationDuration: 0,
                    verticalMaximumVisibleColumns: 2)
                let controller = CandidateController.showing(
                    (0..<45).map { _ in Candidate(displayString: "字") }, title: "提示",
                    configuration: configuration, fontSize: floor(bounds.height / 7),
                    scrollerStyle: style,
                    near: NSRect(x: bounds.midX, y: bounds.midY, width: 10, height: 20))
                defer { controller.hide() }
                let pageSize = controller.state.pageSize
                XCTAssertGreaterThan(pageSize, 0)
                XCTAssertLessThan(pageSize, configuration.keys.pageSize)
                XCTAssertLessThanOrEqual(controller.state.layout.windowSize.height, bounds.height)
                XCTAssertEqual(controller.candidateIndexAtKeyLabelIndex(UInt(pageSize)), UInt.max)
                XCTAssertNil(
                    controller.candidateIndex(forIndexLabel: Character(String(pageSize + 1))))

                if expandable {
                    XCTAssertTrue(controller.navigate(.right))
                    XCTAssertTrue(controller.state.isExpanded)
                    XCTAssertEqual(controller.state.pageSize, pageSize)
                    XCTAssertEqual(
                        controller.state.layout.items.filter { $0.frame.minX == 0 }.count,
                        pageSize)
                    XCTAssertTrue(controller.navigate(.right))
                } else {
                    XCTAssertTrue(controller.navigate(.pageDown))
                    XCTAssertEqual(controller.state.numbering.range.lowerBound, pageSize)
                }
                XCTAssertEqual(controller.state.selection, pageSize)
                for slot in 0..<pageSize {
                    XCTAssertEqual(
                        controller.candidateIndexAtKeyLabelIndex(UInt(slot)), UInt(pageSize + slot))
                    XCTAssertEqual(
                        controller.renderer[pageSize + slot]?.content.index, String(slot + 1))
                }
                var confirmedIndex: Int?
                controller.onConfirmation = { index, _ in confirmedIndex = index }
                XCTAssertTrue(
                    controller.commitCandidate(matchingIndexLabel: Character(String(pageSize))))
                XCTAssertEqual(confirmedIndex, pageSize * 2 - 1)

                controller.presentAgain { $0.candidateFont = .systemFont(ofSize: 16) }
                XCTAssertEqual(controller.state.pageSize, 9)
            }
        }
    }

    func testLegacyScrollerSpaceIsReservedBeforeExpansion() throws {
        let bounds = testScreen.visibleFrame
        let configuration = CandidateConfiguration(
            orientation: .vertical, animationDuration: 0, verticalMaximumVisibleColumns: 1)
        let controller = CandidateController.showing(
            (0..<30).map { _ in Candidate(displayString: "字") }, configuration: configuration,
            fontSize: floor((bounds.height - 2) / 5.25), scrollerStyle: .overlay)
        defer { controller.hide() }
        let overlayRows = controller.state.pageSize
        controller.handlePreferredScrollerStyleChange(to: .legacy)
        let legacyRows = controller.state.pageSize
        XCTAssertLessThan(legacyRows, overlayRows)
        XCTAssertTrue(controller.navigate(.right))
        XCTAssertEqual(controller.state.pageSize, legacyRows)
        XCTAssertTrue(controller.state.layout.hasHorizontalScroller)
        XCTAssertLessThanOrEqual(controller.state.layout.windowSize.height, bounds.height)
        controller.handlePreferredScrollerStyleChange(to: .overlay)
        XCTAssertEqual(controller.state.pageSize, overlayRows)
    }

    func testDefaultOverflowHeightFitsExactlyNineRows() {
        var configuration = CandidateConfiguration.default
        configuration.orientation = .vertical
        let candidates = (0..<27).map { Candidate(displayString: "\($0)") }
        let layout = VerticalCandidateLayoutEngine.layout(
            candidates: candidates,
            configuration: configuration,
            metrics: defaultMetrics,
            scrollerStyle: .legacy
        )

        XCTAssertTrue(layout.hasVerticalScroller)
        XCTAssertEqual(layout.windowSize.height, 260, accuracy: 0.000_001)
        XCTAssertEqual(layout.windowSize.height, layout.items[8].frame.maxY)
        XCTAssertGreaterThan(layout.items[9].frame.minY, layout.windowSize.height)
        XCTAssertEqual(layout.documentSize.height, layout.items.last?.frame.maxY)
    }

    func testExpandableLayoutFitsWholeRowsAndColumns() throws {
        for fontSize: CGFloat in [16, 24, 32] {
            let metrics = CandidateMetrics(
                requestedCandidateFont: .systemFont(ofSize: fontSize),
                requestedIndexFont: .systemFont(ofSize: 8)
            )
            for scrollerStyle: NSScroller.Style in [.overlay, .legacy] {
                for expanded in [false, true] {
                    let configuration = CandidateConfiguration(
                        orientation: .vertical, verticalMaximumVisibleColumns: 2)
                    let candidates = (0..<28).map {
                        Candidate(displayString: String(repeating: "字", count: $0 / 9 + 1))
                    }
                    let layout = VerticalCandidateLayoutEngine.expandableLayout(
                        candidates: candidates, configuration: configuration, metrics: metrics,
                        selectedIndex: 0,
                        expanded: expanded, scrollerStyle: scrollerStyle)
                    let visibleColumns = expanded ? 2 : 1
                    let lastVisibleItem = try XCTUnwrap(
                        layout.item(for: visibleColumns * configuration.keys.pageSize - 1))
                    let scrollerHeight =
                        expanded && scrollerStyle == .legacy
                        ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: scrollerStyle) : 0

                    XCTAssertEqual(layout.windowSize.width, lastVisibleItem.frame.maxX)
                    XCTAssertEqual(
                        layout.windowSize.height, lastVisibleItem.frame.maxY + scrollerHeight)
                    XCTAssertEqual(layout.hasHorizontalScroller, expanded)
                    XCTAssertFalse(layout.hasVerticalScroller)
                    if expanded {
                        let firstHiddenItem = try XCTUnwrap(
                            layout.item(for: visibleColumns * configuration.keys.pageSize))
                        XCTAssertGreaterThan(firstHiddenItem.frame.minX, layout.windowSize.width)
                    }
                }
            }
        }
    }

    func testSelectionScrollDoesNotRevealAnExtraPartialRowOrColumn() throws {
        for expandable in [false, true] {
            for scrollerStyle: NSScroller.Style in [.overlay, .legacy] {
                let configuration = CandidateConfiguration(
                    orientation: .vertical, allowsExpansion: expandable,
                    verticalMaximumVisibleColumns: 2)
                let controller = CandidateController.showing(
                    (0..<45).map { _ in Candidate(displayString: "字") },
                    configuration: configuration, scrollerStyle: scrollerStyle)
                defer { controller.hide() }
                if expandable {
                    XCTAssertTrue(controller.navigate(.right))
                    controller.finishFrameTransition()
                }
                let lastVisibleIndex = expandable ? 17 : 8
                controller.selectedCandidateIndex = UInt(lastVisibleIndex)
                XCTAssertEqual(controller.scrollView.contentView.bounds.origin, .zero)

                controller.selectedCandidateIndex = UInt(lastVisibleIndex + 1)
                let selectedItem = try XCTUnwrap(
                    controller.state.layout.item(for: lastVisibleIndex + 1))
                let viewport = controller.scrollView.contentView.bounds
                if expandable {
                    XCTAssertEqual(viewport.maxX, selectedItem.frame.maxX)
                    let secondColumnFirstItem = controller.state.layout.item(
                        for: configuration.keys.pageSize)
                    XCTAssertEqual(viewport.minX, secondColumnFirstItem?.frame.minX)
                } else {
                    XCTAssertEqual(viewport.maxY, selectedItem.frame.maxY)
                    XCTAssertEqual(viewport.minY, controller.state.layout.items[1].frame.minY)
                }
            }
        }
    }

    func testShortListsFitLastCandidateAfterReplacingLongList() throws {
        for expandable in [false, true] {
            let configuration = CandidateConfiguration(
                orientation: .vertical, allowsExpansion: expandable)
            for count in [1, 5, configuration.keys.pageSize] {
                let controller = CandidateController.showing(
                    (0..<30).map { Candidate(displayString: "字\($0)") }, selecting: 29,
                    configuration: configuration)
                controller.presentAgain {
                    $0.candidates = (0..<count).map { Candidate(displayString: "字\($0)") }
                    $0.selectedIndex = count - 1
                }
                defer { controller.hide() }

                let lastItem = try XCTUnwrap(controller.state.layout.items.last)
                XCTAssertEqual(controller.state.layout.windowSize.height, lastItem.frame.maxY)
                XCTAssertEqual(controller.state.layout.documentSize.height, lastItem.frame.maxY)
                XCTAssertEqual(controller.window?.frame.height, lastItem.frame.maxY)
                XCTAssertFalse(controller.state.layout.hasVerticalScroller)
                XCTAssertFalse(controller.state.layout.hasHorizontalScroller)
            }
        }
    }

    func testVerticalPagingClampsSelectionAndRejectsSinglePage() throws {
        let configuration = CandidateConfiguration(
            orientation: .vertical, allowsExpansion: false,
            keys: CandidateSelectionKeys("asdf"), animationDuration: 0)
        for count in [3, 4, 10] {
            let controller = CandidateController.showing(
                (0..<count).map { _ in Candidate(displayString: "字") }, selecting: 2,
                configuration: configuration)
            defer { controller.hide() }
            if count <= 4 {
                XCTAssertFalse(controller.showNextPage())
                XCTAssertFalse(controller.showPreviousPage())
                XCTAssertEqual(controller.state.selection, 2)
            } else {
                XCTAssertTrue(controller.showNextPage())
                XCTAssertEqual(controller.state.selection, 6)
                XCTAssertTrue(controller.showNextPage())
                XCTAssertEqual(controller.state.selection, 9)
                XCTAssertFalse(controller.showNextPage())
                XCTAssertTrue(controller.showPreviousPage())
                XCTAssertEqual(controller.state.selection, 5)
                XCTAssertTrue(controller.showPreviousPage())
                XCTAssertEqual(controller.state.selection, 1)
                XCTAssertTrue(controller.showPreviousPage())
                XCTAssertEqual(controller.state.selection, 0)
                XCTAssertFalse(controller.showPreviousPage())
            }
        }
    }

    func testSelectionBeyondFirstColumnIsExpandedVisibleAndNumbered() throws {
        let bounds = testScreen.visibleFrame
        for (columns, longIndex) in [(5, 54), (1, 72)] {
            for restoresAfterShow in [false, true] {
                // Returning from a dictionary menu reloads from index zero, shows the window,
                // then restores the previous selection. Otherwise the list is shown with the
                // selection already beyond the first column.
                let controller = CandidateController.showing(
                    (0..<90).map {
                        Candidate(
                            displayString: $0 == longIndex
                                ? String(repeating: "長", count: 20) : "候選\($0)")
                    }, selecting: restoresAfterShow ? 0 : 76,
                    configuration: CandidateConfiguration(
                        orientation: .vertical, animationDuration: 10,
                        verticalMaximumVisibleColumns: columns),
                    scrollerStyle: .overlay,
                    near: NSRect(x: bounds.midX, y: bounds.midY, width: 10, height: 20))
                if restoresAfterShow {
                    controller.selectedCandidateIndex = 76
                }
                defer { controller.hide() }

                XCTAssertTrue(controller.state.isExpanded)
                XCTAssertFalse(controller.isFrameTransitionActive)
                let selected = try XCTUnwrap(controller.state.layout.item(for: 76))
                XCTAssertTrue(controller.scrollView.documentVisibleRect.contains(selected.frame))
                XCTAssertEqual(controller.state.selection, 76)
                XCTAssertEqual(controller.candidateIndexAtKeyLabelIndex(4), 76)
            }
        }
    }

    private var defaultMetrics: CandidateMetrics {
        CandidateMetrics(
            requestedCandidateFont: .systemFont(ofSize: 16),
            requestedIndexFont: .systemFont(ofSize: 8)
        )
    }

    func testScrollingLabelsExactlyTheRowsInView() throws {
        let controller = CandidateController.showing(
            (0..<60).map { Candidate(displayString: "字\($0)") },
            configuration: CandidateConfiguration(
                orientation: .vertical, allowsExpansion: false, animationDuration: 0))
        defer { controller.hide() }
        let pitch = controller.state.metrics.rowPitch
        // Neighboring pages, a jump past every labeled row, and the way back.
        for first in [1, 4, 40, 51, 7, 0] {
            controller.scrollView.contentView.scroll(to: NSPoint(x: 0, y: CGFloat(first) * pitch))
            let labels = (0..<60).map { controller.renderer[$0]?.content.index }
            let expected = (0..<60).map {
                (first..<first + 9).contains($0) ? "\($0 - first + 1)" : nil
            }
            XCTAssertEqual(labels, expected, "scrolled to row \(first)")
            XCTAssertEqual(controller.candidateIndexAtKeyLabelIndex(8), UInt(first + 8))
        }
    }
}
