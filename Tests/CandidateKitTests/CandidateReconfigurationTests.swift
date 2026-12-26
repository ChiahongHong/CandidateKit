import AppKit
import XCTest

@testable import CandidateKit

@MainActor
final class CandidateReconfigurationTests: XCTestCase {
    func testShortcutHintsFollowKeysInDetailAcrossLayouts() throws {
        // Expansion only applies to vertical panels.
        let panels: [(CandidateOrientation, Bool)] = [
            (.horizontal, false), (.vertical, false), (.vertical, true),
        ]
        for (orientation, expandable) in panels {
            let configuration = CandidateConfiguration(
                orientation: orientation, allowsExpansion: expandable,
                keys: CandidateSelectionKeys("123", display: .shifted), animationDuration: 0)
            let controller = CandidateController.showing(
                uniformCandidates(30), configuration: configuration)
            defer { controller.hide() }
            for size: CGFloat in [12, 16, 32] {
                controller.presentAgain { $0.candidateFont = .systemFont(ofSize: size) }
                XCTAssertEqual(
                    controller.state.metrics.indexSlotWidth,
                    controller.state.metrics.indexFont.pointSize + 2)
                for selection in [0, 2, 4, 10, 29] {
                    controller.selectedCandidateIndex = UInt(selection)
                    var hintedIndexes = Set<Int>()
                    for slot in 0..<3 {
                        let index = controller.candidateIndexAtKeyLabelIndex(UInt(slot))
                        guard index != UInt.max else { continue }
                        hintedIndexes.insert(Int(index))
                        let view = try XCTUnwrap(controller.renderer[Int(index)])
                        XCTAssertEqual(view.content.detail, "⇧ \(slot + 1)")
                    }
                    for view in controller.renderer.itemViews
                    where !hintedIndexes.contains(view.candidateIndex) {
                        XCTAssertNil(view.content.detail)
                    }
                }
            }
        }
    }

    func testSelectionKeyChangesUpdateRenderedLabelsAndPageMapping() throws {
        // Expansion only applies to vertical panels.
        let panels: [(CandidateOrientation, Bool)] = [
            (.horizontal, false), (.vertical, false), (.vertical, true),
        ]
        for (orientation, expandable) in panels {
            var configuration = CandidateConfiguration.default
            configuration.orientation = orientation
            configuration.allowsExpansion = expandable
            configuration.animationDuration = 0
            let controller = CandidateController.showing(
                uniformCandidates(30), configuration: configuration)
            defer { controller.hide() }

            for keys in ["asdf", "123456789", "asdfzxcvb"] {
                controller.presentAgain {
                    $0.configuration.keys = CandidateSelectionKeys(keys)
                }
                controller.selectedCandidateIndex = 0
                XCTAssertTrue(controller.showNextPage())
                let expectedLabels = Array(keys).map(String.init)
                for (offset, label) in expectedLabels.enumerated() {
                    let index = controller.candidateIndexAtKeyLabelIndex(UInt(offset))
                    guard index != UInt.max else { continue }
                    let view = try XCTUnwrap(controller.renderer[Int(index)])
                    XCTAssertEqual(view.content.index, label)
                    var confirmedIndex: Int?
                    controller.onConfirmation = { index, _ in confirmedIndex = index }
                    XCTAssertTrue(
                        controller.commitCandidate(matchingIndexLabel: Character(label)))
                    XCTAssertEqual(confirmedIndex, Int(index))
                }
            }
        }
    }

    func testReplacementPublishesOnlyTheFinalSelectionAndLayout() throws {
        let controller = CandidateController.showing(
            uniformCandidates(30), selecting: 20,
            configuration: CandidateConfiguration(orientation: .vertical))
        defer { controller.hide() }
        var selections: [Int] = []
        controller.onSelectionChange = { [weak controller] index, candidate in
            guard let controller else { return }
            selections.append(index)
            XCTAssertEqual(index, 23)
            XCTAssertTrue(candidate === controller.presentation.candidates[index])
            XCTAssertTrue(
                controller.scrollView.documentVisibleRect.intersects(
                    controller.state.layout.item(for: index)!.frame))
        }
        controller.presentAgain {
            $0.candidates = uniformCandidates(24)
            $0.selectedIndex = 23
        }
        XCTAssertEqual(selections, [23])
        XCTAssertEqual(controller.presentation.candidates.count, 24)
    }

    func testEachPresentationReplacesEverythingFromTheOneBefore() throws {
        let controller = CandidateController.showing(
            uniformCandidates(30), selecting: 12, title: "提示",
            configuration: CandidateConfiguration(orientation: .vertical, animationDuration: 0),
            fontSize: 24)
        defer { controller.hide() }
        XCTAssertTrue(controller.state.isExpanded)
        XCTAssertGreaterThan(controller.state.layout.headerHeight, 0)
        XCTAssertEqual(controller.state.metrics.itemHeight, 42)
        XCTAssertEqual(controller.window?.frame.size, controller.state.layout.windowSize)

        var configuration = CandidateConfiguration(
            keys: CandidateSelectionKeys("abc", display: .hidden))
        configuration.handlesIndexLabelKeys = false
        controller.present(
            CandidatePresentation(
                candidates: uniformCandidates(5), configuration: configuration,
                candidateFont: .systemFont(ofSize: 20)),
            at: .mainScreenCenter)

        XCTAssertEqual(controller.presentation.configuration, configuration)
        XCTAssertEqual(controller.state.selection, 0)
        XCTAssertFalse(controller.state.isExpanded)
        XCTAssertEqual(controller.state.layout.headerHeight, 0)
        XCTAssertEqual(controller.state.layout.items.count, 3)
        XCTAssertEqual(controller.state.layout.items.first?.frame.height, 35)
        XCTAssertTrue(controller.keyLabels.isEmpty)
        XCTAssertTrue(controller.renderer.itemViews.allSatisfy { $0.content.index == nil })
        XCTAssertEqual(controller.window?.frame.size, controller.state.layout.windowSize)
    }

    func testVerticalScrollerStyleChangeKeepsSelectionVisible() {
        var configuration = CandidateConfiguration.default
        configuration.orientation = .vertical
        configuration.allowsExpansion = false
        let controller = CandidateController.showing(
            uniformCandidates(40), selecting: 20, configuration: configuration)
        defer { controller.hide() }
        controller.scrollView.contentView.scroll(to: NSPoint(x: 0, y: 100))
        let targetStyle: NSScroller.Style =
            controller.scrollView.scrollerStyle == .overlay ? .legacy : .overlay

        controller.handlePreferredScrollerStyleChange(to: targetStyle)

        XCTAssertEqual(controller.scrollView.scrollerStyle, targetStyle)
        XCTAssertEqual(controller.state.selection, 20)
        let selectedItem = controller.state.layout.item(for: 20)!
        XCTAssertTrue(controller.scrollView.documentVisibleRect.contains(selectedItem.frame))
    }

    func testLongMenuTitleFitsWhenScreenHasRoom() throws {
        for orientation in [CandidateOrientation.horizontal, .vertical] {
            let configuration = CandidateConfiguration(orientation: orientation)
            let controller = CandidateController.showing(
                [Candidate(displayString: "增加權重"), Candidate(displayString: "取消")],
                title: "您想要提升 \"舊家\" 這個詞彙的權重嗎？", configuration: configuration)
            defer { controller.hide() }
            for fontSize: CGFloat in [16, 24, 32] {
                controller.presentAgain { $0.candidateFont = .systemFont(ofSize: fontSize) }
                controller.backdropView.layoutSubtreeIfNeeded()
                let title = controller.contentView.titleView
                let cell = try XCTUnwrap(title.cell)
                XCTAssertLessThan(
                    controller.state.header.minimumWidth,
                    controller.state.environment.availableSize.width)
                XCTAssertGreaterThanOrEqual(title.frame.width, cell.cellSize.width)
                XCTAssertTrue(cell.expansionFrame(withFrame: title.bounds, in: title).isEmpty)
            }
            controller.presentAgain { $0.title = String(repeating: "提示", count: 200) }
            XCTAssertLessThanOrEqual(
                controller.state.layout.windowSize.width,
                controller.state.environment.availableSize.width)
        }
    }

    func testTooltipReservesHeaderWithoutChangingViewportHeight() throws {
        // Expansion only applies to vertical panels.
        let panels: [(CandidateOrientation, Bool)] = [
            (.horizontal, false), (.vertical, false), (.vertical, true),
        ]
        for (orientation, expandable) in panels {
            var configuration = CandidateConfiguration.default
            configuration.orientation = orientation
            configuration.allowsExpansion = expandable
            configuration.animationDuration = 0
            let controller = CandidateController.showing(
                uniformCandidates(30), configuration: configuration)
            defer { controller.hide() }
            let initialSize = controller.state.layout.windowSize
            controller.presentAgain { $0.title = "聯想詞" }
            controller.backdropView.layoutSubtreeIfNeeded()

            XCTAssertEqual(controller.contentView.titleView.stringValue, "聯想詞")
            XCTAssertFalse(controller.contentView.titleView.isHidden)
            XCTAssertGreaterThan(controller.state.layout.headerHeight, 0)
            XCTAssertEqual(controller.state.layout.viewportSize.height, initialSize.height)
            XCTAssertEqual(
                controller.scrollView.frame.maxY, controller.state.layout.viewportSize.height)
            XCTAssertGreaterThanOrEqual(
                controller.contentView.titleView.frame.minY, controller.scrollView.frame.maxY)
            XCTAssertTrue(
                controller.contentView.bounds.contains(controller.contentView.titleView.frame))

            controller.selectedCandidateIndex = 29
            controller.finishFrameTransition()
            controller.backdropView.layoutSubtreeIfNeeded()
            let last = try XCTUnwrap(controller.state.layout.item(for: 29))
            XCTAssertTrue(controller.scrollView.documentVisibleRect.intersects(last.frame))
            XCTAssertEqual(
                controller.state.layout.viewportSize.height,
                controller.scrollView.frame.height)
            if controller.state.layout.hasVerticalScroller {
                XCTAssertEqual(
                    controller.scrollView.documentVisibleRect.maxY, last.frame.maxY,
                    accuracy: 1)
            }

            controller.selectedCandidateIndex = 0
            if controller.state.isExpanded { XCTAssertTrue(controller.navigate(.left)) }
            controller.finishFrameTransition()
            controller.presentAgain { $0.title = "" }
            XCTAssertTrue(controller.contentView.titleView.isHidden)
            XCTAssertEqual(controller.state.layout.windowSize.height, initialSize.height)
        }
    }

    private func uniformCandidates(_ count: Int) -> [Candidate] {
        (0..<count).map { Candidate(displayString: "\($0)") }
    }
}
