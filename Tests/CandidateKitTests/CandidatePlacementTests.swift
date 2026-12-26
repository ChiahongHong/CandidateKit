import AppKit
import XCTest

@testable import CandidateKit

@MainActor
final class CandidatePlacementTests: XCTestCase {
    func testPlacementReservesExpandedHeightIncludingHeaderAndLegacyScroller() throws {
        let bounds = testScreen.visibleFrame
        for title in ["", "候選字提示"] {
            let configuration = CandidateConfiguration(
                orientation: .vertical, animationDuration: 10)
            let controller = CandidateController.showing(
                (0..<54).map { _ in Candidate(displayString: "字") }, title: title,
                configuration: configuration, scrollerStyle: .legacy)
            defer { controller.hide() }
            let compactSize = controller.state.layout.windowSize
            let expandedHeight = controller.state.reservedWindowSize.height
            XCTAssertGreaterThan(expandedHeight, compactSize.height + 1)
            let anchor = NSRect(
                x: bounds.midX, y: bounds.minY + compactSize.height + 6, width: 10, height: 20)
            XCTAssertGreaterThanOrEqual(anchor.minY - 5 - compactSize.height, bounds.minY)
            XCTAssertLessThan(anchor.maxY + 5 + expandedHeight, bounds.maxY)

            controller.move(to: .near(CandidateAnchor(rect: anchor)))
            XCTAssertEqual(controller.placementSide, .above)
            let compactFrame = try XCTUnwrap(controller.window?.frame)
            XCTAssertEqual(compactFrame.minY, anchor.maxY + 5, accuracy: 1)
            XCTAssertTrue(controller.navigate(.right))
            XCTAssertEqual(controller.placementSide, .above)
            XCTAssertTrue(controller.isFrameTransitionActive)
            controller.finishFrameTransition()
            XCTAssertEqual(controller.window?.frame.minY, compactFrame.minY)
            XCTAssertTrue(controller.navigate(.left))
            XCTAssertEqual(controller.placementSide, .above)
            XCTAssertTrue(controller.isFrameTransitionActive)
            controller.finishFrameTransition()
            XCTAssertEqual(controller.window?.frame, compactFrame)
        }
    }

    private let screen = CandidateScreenGeometry(
        frame: NSRect(x: 0, y: 0, width: 1000, height: 800),
        visibleFrame: NSRect(x: 0, y: 20, width: 1000, height: 760)
    )

    func testScreenChoicePrefersOriginContainmentThenLargestIntersection() {
        let left = CandidateScreenGeometry(
            frame: NSRect(x: -1000, y: 0, width: 1000, height: 800),
            visibleFrame: NSRect(x: -1000, y: 20, width: 1000, height: 760)
        )
        let screens = CandidateScreens(all: [left, screen], main: nil)

        XCTAssertEqual(
            screens.screen(containing: NSRect(x: -10, y: 100, width: 30, height: 20))?.frame,
            left.frame)
        // The origin lies below both screens, and the rectangle overlaps the right one more.
        XCTAssertEqual(
            screens.screen(containing: NSRect(x: -10, y: -10, width: 40, height: 30))?.frame,
            screen.frame)
    }

    func testScreenChoiceFallsBackWhenAnchorDoesNotIntersect() {
        let screens = CandidateScreens(all: [], main: self.screen)
        XCTAssertEqual(
            screens.screen(containing: NSRect(x: 2000, y: 2000, width: 20, height: 20))?.frame,
            screen.frame)
    }

    func testPanelFollowsItsTextToASmallerScreen() throws {
        let small = CandidateScreenGeometry(
            frame: NSRect(x: 1440, y: 0, width: 400, height: 300),
            visibleFrame: NSRect(x: 1440, y: 0, width: 400, height: 276))
        let screens = CandidateScreens(all: [testScreen, small], main: testScreen)
        let controller = CandidateController.showing(
            (0..<40).map { _ in Candidate(displayString: "候選字") },
            configuration: CandidateConfiguration(orientation: .vertical, animationDuration: 0),
            fontSize: 24)
        defer { controller.hide() }
        controller.placement.screens = { screens }
        XCTAssertEqual(controller.state.pageSize, 9)

        let anchor = NSRect(x: 1500, y: 150, width: 10, height: 20)
        controller.move(to: .near(CandidateAnchor(rect: anchor)))
        XCTAssertLessThan(controller.state.pageSize, 9)
        XCTAssertTrue(controller.navigate(.right))
        XCTAssertTrue(small.visibleFrame.contains(try XCTUnwrap(controller.window?.frame)))

        controller.move(to: .mainScreenCenter)
        XCTAssertEqual(controller.state.pageSize, 9)
        XCTAssertTrue(testScreen.visibleFrame.contains(try XCTUnwrap(controller.window?.frame)))
        XCTAssertNil(controller.placementSide)
    }

    func testPlacementUsesBelowThenAbovePriorityWithFivePointGap() {
        let below = place(CandidateAnchor(rect: NSRect(x: 100, y: 300, width: 20, height: 20)))
        XCTAssertEqual(below.side, .below)
        XCTAssertEqual(below.frame, NSRect(x: 100, y: 195, width: 200, height: 100))

        let above = place(CandidateAnchor(rect: NSRect(x: 100, y: 80, width: 20, height: 20)))
        XCTAssertEqual(above.side, .above)
        XCTAssertEqual(above.frame, NSRect(x: 100, y: 105, width: 200, height: 100))
    }

    func testPlacementUsesLeftAndLazilyResolvesRightOnlyWhenNeeded() {
        var trailingResolutionCount = 0
        func place(leadingX: CGFloat) -> CandidatePlacement.Result {
            self.place(
                CandidateAnchor(
                    rect: NSRect(x: leadingX, y: 300, width: 20, height: 20),
                    compositionLeadingX: leadingX,
                    compositionTrailingX: {
                        trailingResolutionCount += 1
                        return leadingX + 20
                    }),
                size: NSSize(width: 200, height: 700))
        }
        let left = place(leadingX: 500)
        XCTAssertEqual(left.side, .left)
        XCTAssertEqual(left.frame.minX, 295)
        XCTAssertEqual(trailingResolutionCount, 0)

        let right = place(leadingX: 100)
        XCTAssertEqual(right.side, .right)
        XCTAssertEqual(right.frame.minX, 125)
        XCTAssertEqual(trailingResolutionCount, 1)
    }

    func testPlacementClampsHorizontalAndTopEdges() {
        let result = place(CandidateAnchor(rect: NSRect(x: 950, y: 770, width: 40, height: 20)))
        XCTAssertEqual(result.side, .below)
        XCTAssertEqual(result.frame.minX, 800)
        XCTAssertEqual(result.frame.maxY, 765)
    }

    func testNavigationStaysOnScreenForAnchoredAndDraggedPlacement() throws {
        let bounds = testScreen.visibleFrame
        for orientation in [CandidateOrientation.horizontal, .vertical] {
            for anchored in [true, false] {
                for duration in [0.0, 0.2] {
                    var configuration = CandidateConfiguration.default
                    configuration.orientation = orientation
                    configuration.animationDuration = duration
                    let anchor = NSRect(x: bounds.maxX - 20, y: bounds.midY, width: 10, height: 20)
                    let controller = CandidateController.showing(
                        (0..<80).map { _ in Candidate(displayString: "字") },
                        configuration: configuration, near: anchored ? anchor : nil)
                    if !anchored {
                        let size = try XCTUnwrap(controller.window?.frame.size)
                        controller.movePanelManually(
                            to: NSPoint(
                                x: bounds.maxX - size.width, y: bounds.minY + 10))
                    }
                    defer { controller.hide() }

                    XCTAssertTrue(controller.navigate(orientation == .horizontal ? .down : .right))
                    controller.finishFrameTransition()
                    for selectedIndex in [0, 79, 0] {
                        controller.selectedCandidateIndex = UInt(selectedIndex)
                        let frame = try XCTUnwrap(controller.window?.frame)
                        XCTAssertGreaterThanOrEqual(frame.minX, bounds.minX - 1)
                        XCTAssertLessThanOrEqual(frame.maxX, bounds.maxX + 1)
                        XCTAssertGreaterThanOrEqual(frame.minY, bounds.minY - 1)
                        XCTAssertLessThanOrEqual(frame.maxY, bounds.maxY + 1)
                    }
                }
            }
        }
    }

    func testSidePlacementReservesExpandedWidthForBothTextOrientations() throws {
        let bounds = testScreen.visibleFrame
        for usesVerticalText in [false, true] {
            for style: NSScroller.Style in [.overlay, .legacy] {
                let configuration = CandidateConfiguration(
                    orientation: .vertical, animationDuration: 10,
                    verticalMaximumVisibleColumns: 2)
                let controller = CandidateController.showing(
                    (0..<30).map { _ in Candidate(displayString: "字") },
                    configuration: configuration, fontSize: floor(bounds.height / 22),
                    scrollerStyle: style)
                defer { controller.hide() }
                let compactSize = controller.state.layout.windowSize
                let anchor = NSRect(
                    x: bounds.minX + compactSize.width + 10, y: bounds.midY,
                    width: 10, height: 20)
                XCTAssertGreaterThan(compactSize.height, bounds.height / 2)
                XCTAssertGreaterThan(
                    controller.state.reservedWindowSize.width, anchor.minX - bounds.minX)
                XCTAssertLessThan(
                    anchor.maxX + 5 + controller.state.reservedWindowSize.width, bounds.maxX)

                controller.move(
                    to: .near(CandidateAnchor(rect: anchor, usesVerticalText: usesVerticalText)))
                XCTAssertEqual(controller.placementSide, .right)
                let compactFrame = try XCTUnwrap(controller.window?.frame)
                XCTAssertTrue(controller.navigate(.right))
                XCTAssertEqual(controller.placementSide, .right)
                XCTAssertTrue(controller.isFrameTransitionActive)
                controller.finishFrameTransition()
                XCTAssertEqual(controller.window?.frame.minX, compactFrame.minX)

                XCTAssertTrue(controller.navigate(.left))
                XCTAssertEqual(controller.placementSide, .right)
                XCTAssertTrue(controller.isFrameTransitionActive)
                controller.finishFrameTransition()
                XCTAssertEqual(controller.window?.frame, compactFrame)
            }
        }
    }

    func testInitialWidthFitsCandidatesBeyondFirstPage() throws {
        let configuration = CandidateConfiguration(
            orientation: .vertical, allowsExpansion: false,
            keys: CandidateSelectionKeys("1"))
        let candidates = (0..<20).map { Candidate(displayString: $0 == 19 ? "ＷＷＷＷ" : "iiii") }
        let controller = CandidateController.showing(
            candidates, configuration: configuration,
            near: NSRect(x: 400, y: 500, width: 20, height: 20))
        defer { controller.hide() }

        let metrics = controller.state.metrics
        let widest = try XCTUnwrap(controller.state.layout.item(for: 19))
        XCTAssertGreaterThan(
            widest.frame.width, ceil(metrics.width(of: "ＷＷＷＷ", font: metrics.candidateFont)))
        XCTAssertEqual(controller.window?.frame.size, controller.state.layout.windowSize)
    }

    private func place(
        _ anchor: CandidateAnchor, size: NSSize = NSSize(width: 200, height: 100)
    ) -> CandidatePlacement.Result {
        let screens = CandidateScreens(all: [screen], main: self.screen)
        return CandidatePlacement(anchor: anchor, screens: { screens })
            .place(size, reserving: size, from: .zero)
    }
}
