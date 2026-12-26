import AppKit
import XCTest

@testable import CandidateKit

@MainActor
final class CandidateAcceptanceTests: XCTestCase {
    func testEmptyAndSingleCandidateLifecycle() {
        let controller = CandidateController()
        var notifications: [Int] = []
        controller.onSelectionChange = { index, _ in notifications.append(index) }

        controller.present(CandidatePresentation(candidates: []), at: .mainScreenCenter)

        XCTAssertEqual(controller.state.layout.windowSize, .zero)
        XCTAssertEqual(controller.state.layout.documentSize, .zero)
        XCTAssertTrue(controller.state.layout.items.isEmpty)
        XCTAssertEqual(controller.state.selection, -1)
        XCTAssertTrue(notifications.isEmpty)
        XCTAssertFalse(controller.visible)

        controller.present(
            CandidatePresentation(candidates: [Candidate(displayString: "永")]),
            at: .mainScreenCenter)
        defer { controller.hide() }

        XCTAssertEqual(controller.state.selection, 0)
        XCTAssertEqual(notifications, [0])
        XCTAssertFalse(controller.state.layout.hasVerticalScroller)
        XCTAssertEqual(controller.state.layout.cornerRadius, 8)
        XCTAssertEqual(
            controller.state.layout.windowSize.width,
            controller.state.layout.items[0].frame.width
        )

        controller.present(
            CandidatePresentation(candidates: uniformCandidates(3), selectedIndex: 100),
            at: .mainScreenCenter)
        XCTAssertEqual(controller.state.selection, 2)
        XCTAssertEqual(notifications, [0, 2])
    }

    func testPageHoldsOneCandidatePerKey() throws {
        for keys in ["1", "12", "123"] {
            for display: CandidateSelectionKeys.Display in [.leading, .shifted, .hidden] {
                let state = CandidatePanelState(
                    CandidatePresentation(
                        candidates: uniformCandidates(6),
                        configuration: CandidateConfiguration(
                            keys: CandidateSelectionKeys(keys, display: display))))
                XCTAssertEqual(state.layout.items.count, keys.count)
                XCTAssertTrue(
                    state.layout.items.allSatisfy {
                        ($0.textRects.index != nil) == (display == .leading)
                            && ($0.textRects.detail != nil) == (display == .shifted)
                    })
            }
        }
    }

    func testDuplicateLabelsCommitOnlyTheFirstMatch() throws {
        let controller = CandidateController.showing(
            uniformCandidates(3), selecting: 2,
            configuration: CandidateConfiguration(keys: CandidateSelectionKeys("121")))
        var confirmedIndexes: [Int] = []
        controller.onConfirmation = { index, _ in confirmedIndexes.append(index) }

        XCTAssertTrue(controller.commitCandidate(matchingIndexLabel: "1"))

        XCTAssertEqual(confirmedIndexes, [0])
        controller.hide()
    }

    func testVerticalDetailsHideWhenWidestCandidateLeavesNoRoom() throws {
        let configuration = CandidateConfiguration(
            orientation: .vertical,
            keys: CandidateSelectionKeys("1")
        )
        let candidates = [
            Candidate(displayString: String(repeating: "i", count: 30), detail: "d"),
            Candidate(displayString: String(repeating: "Ｗ", count: 13)),
        ]
        let detailFits = VerticalCandidateLayoutEngine.layout(
            candidates: [candidates[0]],
            configuration: configuration,
            metrics: defaultMetrics,
            scrollerStyle: .overlay,
            maximumWidth: 256
        )
        let widestLeavesNoRoom = VerticalCandidateLayoutEngine.layout(
            candidates: candidates,
            configuration: configuration,
            metrics: defaultMetrics,
            scrollerStyle: .overlay,
            maximumWidth: 256
        )
        let noFit = VerticalCandidateLayoutEngine.layout(
            candidates: [
                Candidate(displayString: String(repeating: "W", count: 80), detail: "detail")
            ],
            configuration: configuration,
            metrics: defaultMetrics,
            scrollerStyle: .overlay,
            maximumWidth: 256
        )

        XCTAssertNotNil(detailFits.items[0].textRects.detail)
        XCTAssertNil(widestLeavesNoRoom.items[0].textRects.detail)
        XCTAssertGreaterThan(widestLeavesNoRoom.windowSize.width, detailFits.windowSize.width)
        XCTAssertNil(noFit.items[0].textRects.detail)
    }

    func testNavigationBoundariesAndWrappingAcrossPanelKinds() throws {
        let paged = CandidateController.showing(
            uniformCandidates(8), selecting: 2,
            configuration: CandidateConfiguration(keys: CandidateSelectionKeys("123")))

        XCTAssertTrue(paged.navigate(.right))
        XCTAssertEqual(paged.state.selection, 3)
        XCTAssertTrue(paged.navigate(.left))
        XCTAssertEqual(paged.state.selection, 2)

        paged.selectedCandidateIndex = 1
        XCTAssertTrue(paged.navigate(.pageDown))
        XCTAssertEqual(paged.state.selection, 3)

        paged.selectedCandidateIndex = 7
        XCTAssertFalse(paged.navigate(.right))
        XCTAssertEqual(paged.state.selection, 7)
        XCTAssertTrue(paged.navigate(.itemForward))
        XCTAssertEqual(paged.state.selection, 0)
        XCTAssertTrue(paged.navigate(.itemBackward))
        XCTAssertEqual(paged.state.selection, 7)
        paged.hide()

        var verticalConfiguration = CandidateConfiguration.default
        verticalConfiguration.orientation = .vertical
        verticalConfiguration.allowsExpansion = false
        let vertical = CandidateController.showing(
            uniformCandidates(8), configuration: verticalConfiguration)

        XCTAssertFalse(vertical.navigate(.up))
        XCTAssertEqual(vertical.state.selection, 0)
        XCTAssertTrue(vertical.navigate(.itemBackward))
        XCTAssertEqual(vertical.state.selection, 7)
        XCTAssertFalse(vertical.navigate(.down))
        XCTAssertTrue(vertical.navigate(.itemForward))
        XCTAssertEqual(vertical.state.selection, 0)
        vertical.hide()
    }

    func testKeyboardPolicyFiltersModifiersAndCanBeDisabled() throws {
        let controller = CandidateController.showing(uniformCandidates(3))
        var confirmations: [Int] = []
        controller.onConfirmation = { index, _ in confirmations.append(index) }

        XCTAssertFalse(
            controller.handleKeyEvent(
                try XCTUnwrap(keyEvent(keyCode: 124, characters: "\u{F703}", modifiers: .command))
            )
        )
        XCTAssertFalse(
            controller.handleKeyEvent(
                try XCTUnwrap(keyEvent(keyCode: 124, characters: "\u{F703}", modifiers: .control))
            )
        )
        XCTAssertFalse(
            controller.handleKeyEvent(
                try XCTUnwrap(keyEvent(keyCode: 36, characters: "\r", modifiers: .shift))
            )
        )
        XCTAssertFalse(
            controller.handleKeyEvent(
                try XCTUnwrap(keyEvent(keyCode: 36, characters: "\r", modifiers: .option))
            )
        )
        XCTAssertTrue(
            controller.handleKeyEvent(
                try XCTUnwrap(keyEvent(keyCode: 36, characters: "\r", modifiers: []))
            )
        )
        XCTAssertFalse(
            controller.handleKeyEvent(
                try XCTUnwrap(keyEvent(keyCode: 18, characters: "1", modifiers: .option))
            )
        )
        XCTAssertTrue(
            controller.handleKeyEvent(
                try XCTUnwrap(keyEvent(keyCode: 18, characters: "1", modifiers: []))
            )
        )
        XCTAssertEqual(confirmations, [0, 0])

        controller.selectedCandidateIndex = 2
        XCTAssertTrue(
            controller.handleKeyEvent(
                try XCTUnwrap(keyEvent(keyCode: 48, characters: "\t", modifiers: []))
            )
        )
        XCTAssertEqual(controller.state.selection, 0)
        XCTAssertTrue(
            controller.handleKeyEvent(
                try XCTUnwrap(keyEvent(keyCode: 48, characters: "\t", modifiers: .shift))
            )
        )
        XCTAssertEqual(controller.state.selection, 2)
        XCTAssertFalse(
            controller.handleKeyEvent(
                try XCTUnwrap(keyEvent(keyCode: 48, characters: "\t", modifiers: .option))
            )
        )
        XCTAssertEqual(controller.state.selection, 2)
        controller.hide()

        var disabledConfiguration = CandidateConfiguration.default
        disabledConfiguration.handlesIndexLabelKeys = false
        let disabled = CandidateController.showing(
            uniformCandidates(3), configuration: disabledConfiguration)
        XCTAssertFalse(
            disabled.handleKeyEvent(
                try XCTUnwrap(keyEvent(keyCode: 18, characters: "1", modifiers: []))
            )
        )
        disabled.hide()
    }

    func testDelegateReceivesAbsoluteIndexesAndEmptyDetailsAreOmitted() {
        let delegate = AcceptanceDelegate()
        let candidates = [("甲", ""), ("乙", "reading"), ("丙", "")].map {
            Candidate(displayString: $0.0, detail: $0.1)
        }
        XCTAssertNil(candidates[0].detail)
        XCTAssertEqual(candidates[1].detail, "reading")
        let controller = CandidateController.showing(candidates)
        controller.delegate = delegate

        XCTAssertTrue(controller.navigate(.right))
        controller.confirmSelectedCandidate()

        XCTAssertEqual(delegate.selectedIndexes, [1])
        controller.hide()
    }

    private var defaultMetrics: CandidateMetrics {
        CandidateMetrics(
            requestedCandidateFont: .systemFont(ofSize: 16),
            requestedIndexFont: .systemFont(ofSize: 8)
        )
    }

    private func uniformCandidates(_ count: Int) -> [Candidate] {
        (0..<count).map { _ in Candidate(displayString: "永") }
    }

    private func keyEvent(
        keyCode: UInt16,
        characters: String,
        modifiers: NSEvent.ModifierFlags
    ) -> NSEvent? {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        )
    }
}

@MainActor
private final class AcceptanceDelegate: NSObject, CandidateControllerDelegate {
    var selectedIndexes: [UInt] = []

    func candidateController(
        _ controller: CandidateController,
        requestExplanationFor candidate: String,
        reading: String
    ) -> String? {
        nil
    }

    func candidateController(
        _ controller: CandidateController,
        didSelectCandidateAtIndex index: UInt
    ) {
        selectedIndexes.append(index)
    }
}
