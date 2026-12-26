import AppKit
import XCTest

@testable import CandidateKit

@MainActor
final class CandidateAccessibilityTests: XCTestCase {
    private func uniformCandidates(_ count: Int) -> [Candidate] {
        (0..<count).map { _ in Candidate(displayString: "天") }
    }

    func testAccessibilityIdentitySelectionAndConfirmationAcrossRebuilds() throws {
        for orientation in [CandidateOrientation.horizontal, .vertical] {
            var configuration = CandidateConfiguration.default
            configuration.orientation = orientation
            configuration.allowsExpansion = false
            configuration.animationDuration = 0
            let controller = CandidateController.showing(
                uniformCandidates(30), configuration: configuration)
            defer { controller.hide() }
            let item = controller.accessibilityItems[20]
            item.setAccessibilityFocused(true)

            XCTAssertEqual(controller.state.selection, 20)
            XCTAssertTrue(controller.accessibilityItems[20] === item)
            XCTAssertTrue(item.isAccessibilitySelected())
            XCTAssertTrue(
                (controller.canvasView.accessibilitySelectedChildren()?.first
                    as? CandidateAccessibilityItem) === item)
            XCTAssertTrue(
                controller.scrollView.documentVisibleRect.intersects(
                    try XCTUnwrap(controller.state.layout.item(for: 20)).frame))

            let view = try XCTUnwrap(controller.renderer[20])
            let window = try XCTUnwrap(controller.window)
            XCTAssertEqual(
                item.accessibilityFrame(),
                window.convertToScreen(view.convert(view.bounds, to: nil)))
            var confirmed: Int?
            controller.onConfirmation = { index, _ in confirmed = index }
            XCTAssertTrue(item.accessibilityPerformPress())
            XCTAssertEqual(confirmed, 20)

            controller.presentAgain { $0.candidates = [Candidate(displayString: "新")] }
            XCTAssertFalse(item.accessibilityPerformPress())
            controller.hide()
            XCTAssertTrue(controller.canvasView.accessibilityVisibleChildren()?.isEmpty == true)
            XCTAssertFalse(controller.accessibilityItems[0].accessibilityPerformPress())
        }
    }

    func testAccessibilityVisibleChildrenAndPageActions() throws {
        var configuration = CandidateConfiguration.default
        configuration.orientation = .vertical
        configuration.allowsExpansion = false
        configuration.animationDuration = 0
        let controller = CandidateController.showing(
            uniformCandidates(100), configuration: configuration)
        defer { controller.hide() }

        let actions = try XCTUnwrap(controller.canvasView.accessibilityCustomActions())
        XCTAssertEqual(
            actions.map(\.name),
            ["Previous Page", "Next Page"].map {
                Bundle.module.localizedString(forKey: $0, value: nil, table: nil)
            })
        XCTAssertEqual(controller.canvasView.accessibilityChildren()?.count, 100)
        XCTAssertLessThan(
            try XCTUnwrap(controller.canvasView.accessibilityVisibleChildren()).count, 100)

        XCTAssertTrue(actions[1].handler?() == true)
        XCTAssertEqual(controller.state.selection, 9)
        XCTAssertTrue(actions[0].handler?() == true)
        XCTAssertEqual(controller.state.selection, 0)
        XCTAssertFalse(controller.state.isExpanded)
    }

    func testActionHintUsesDetailWithoutReplacingAccessibilityReading() throws {
        let delegate = SpokenCandidateDelegate()
        let controller = CandidateController.showing(
            [Candidate(displayString: "中", detail: "⇧ ⏎", accessibilityReading: "ㄓㄨㄥ")],
            configuration: CandidateConfiguration(
                keys: CandidateSelectionKeys("123456789", display: .hidden)))
        controller.delegate = delegate
        defer { controller.hide() }
        XCTAssertEqual(controller.renderer[0]?.content.detail, "⇧ ⏎")
        XCTAssertEqual(controller.accessibilityItems[0].accessibilityLabel(), "中間的中")
        XCTAssertEqual(controller.accessibilityItems[0].accessibilityHelp(), "中")
    }

    func testHelpNamesOnlyTheKeysThatSelectEachCandidate() {
        for expandable in [false, true] {
            let controller = CandidateController.showing(
                uniformCandidates(30),
                configuration: CandidateConfiguration(
                    orientation: .vertical, allowsExpansion: expandable, animationDuration: 0))
            defer { controller.hide() }
            func labeled() -> [Int] {
                controller.accessibilityItems.indices.filter {
                    controller.accessibilityItems[$0].accessibilityHelp() != "天"
                }
            }
            XCTAssertEqual(labeled(), Array(0..<9))
            // An expanded panel numbers the selected column; a paged list numbers its viewport.
            controller.selectedCandidateIndex = 10
            XCTAssertEqual(labeled(), Array(9..<18))
            XCTAssertEqual(controller.accessibilityItems[10].accessibilityHelp(), "2. 天")
            XCTAssertEqual(controller.candidateIndexAtKeyLabelIndex(1), 10)
        }
    }
}

@MainActor
private final class SpokenCandidateDelegate: NSObject, CandidateControllerDelegate {
    var explanationRequests = 0
    func candidateController(
        _ controller: CandidateController, requestExplanationFor candidate: String, reading: String
    ) -> String? {
        explanationRequests += 1
        XCTAssertEqual(reading, "ㄓㄨㄥ")
        return "中間的中"
    }
    func candidateController(
        _ controller: CandidateController, didSelectCandidateAtIndex index: UInt
    ) {}
}
