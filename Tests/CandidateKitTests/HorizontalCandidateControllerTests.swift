import AppKit
import XCTest

@testable import CandidateKit

@MainActor
final class HorizontalCandidateControllerTests: XCTestCase {
    private let screenshotCandidates = [
        "小麥注音", "注音", "因", "音", "陰", "姻", "殷", "茵", "慇", "氤",
        "痕", "暗", "壅", "湮", "惜", "裡", "絪", "袒", "闇", "駰",
        "銦", "蔭", "諳", "垔", "馨", "洇", "湮", "愔", "禋", "絪",
    ].map { Candidate(displayString: $0) }

    func testDefaultMetricsMatchSpecification() {
        let metrics = CandidateMetrics(
            requestedCandidateFont: .systemFont(ofSize: 16),
            requestedIndexFont: .systemFont(ofSize: 8)
        )

        XCTAssertEqual(metrics.itemHeight, 28)
        XCTAssertEqual(metrics.baseCellWidth(showsIndexColumn: true), 42)
    }

    func testNarrowCandidatesKeepTheirDetailInPlaceAndCenterInTheSlot() throws {
        let unlabeled = CandidateConfiguration(
            keys: CandidateSelectionKeys("123456789", display: .hidden))
        for fontSize: CGFloat in [16, 24] {
            let metrics = CandidateMetrics(
                requestedCandidateFont: .systemFont(ofSize: fontSize),
                requestedIndexFont: .systemFont(ofSize: fontSize))
            func item(_ text: String) throws -> CandidateLayoutItem {
                let pages = HorizontalCandidateLayoutEngine.pages(
                    candidates: [Candidate(displayString: text, detail: "⇧ ⏎")],
                    configuration: unlabeled, metrics: metrics)
                return try XCTUnwrap(pages.first?.items.first)
            }
            let fullWidth = try item("永")
            let fullWidthDetail = try XCTUnwrap(fullWidth.textRects.detail)
            // The detail ends one trailing padding before the edge, so no space is left over.
            XCTAssertEqual(
                fullWidth.frame.width - fullWidthDetail.maxX, metrics.trailingPadding)
            for text in ["，", "「", "1", "а"] {
                let narrow = try item(text)
                XCTAssertEqual(narrow.frame, fullWidth.frame, text)
                XCTAssertEqual(narrow.textRects.detail, fullWidthDetail, text)
                let narrowWidth = CandidateMetrics.textWidth(text, font: metrics.candidateFont)
                let glyphWidth = CandidateMetrics.textWidth("永", font: metrics.candidateFont)
                XCTAssertEqual(
                    narrow.textRects.candidate.minX + narrowWidth / 2,
                    fullWidth.textRects.candidate.minX + glyphWidth / 2, accuracy: 0.001, text)
            }
        }
    }

    func testEmptyIndexLabelsRemoveTheReservedColumn() {
        let candidates = (0..<9).map { _ in Candidate(displayString: "永") }
        let pages = HorizontalCandidateLayoutEngine.pages(
            candidates: candidates,
            configuration: CandidateConfiguration(
                keys: CandidateSelectionKeys("123456789", display: .hidden)),
            metrics: defaultMetrics
        )

        XCTAssertEqual(defaultMetrics.baseCellWidth(showsIndexColumn: false), 34)
        XCTAssertEqual(pages.count, 1)
        XCTAssertEqual(pages[0].items.map(\.frame.width), Array(repeating: 34, count: 9))
    }

    func testOneOversizedCandidateAlwaysOccupiesOnePage() {
        let candidates = [Candidate(displayString: String(repeating: "永", count: 100))]
        let pages = HorizontalCandidateLayoutEngine.pages(
            candidates: candidates,
            configuration: .default,
            metrics: defaultMetrics,
            maximumWidth: 1024
        )

        XCTAssertEqual(pages.count, 1)
        XCTAssertEqual(pages[0].items.count, 1)
        XCTAssertEqual(pages[0].items[0].frame.width, 1024)
    }

    func testLongCandidateUsesNaturalWidthWhenItFitsTheScreen() throws {
        let candidate = Candidate(displayString: String(repeating: "永", count: 40))
        let metrics = defaultMetrics
        let pages = HorizontalCandidateLayoutEngine.pages(
            candidates: [candidate], configuration: .default,
            metrics: metrics, maximumWidth: 1024)
        let item = try XCTUnwrap(pages.first?.items.first)
        XCTAssertEqual(
            item.frame.width, metrics.intrinsicWidth(for: candidate, showsIndexColumn: true))
    }

    func testLongListAt24PointsFitsAvailableWidth() throws {
        let configuration = CandidateConfiguration.default
        let candidates = (1...201).map { Candidate(displayString: "選字\($0)", detail: "說明") }
        let metrics = CandidateMetrics(
            requestedCandidateFont: .systemFont(ofSize: 24),
            requestedIndexFont: .systemFont(ofSize: 12))
        let firstEightWidth = candidates.prefix(8).reduce(CGFloat.zero) {
            $0 + metrics.intrinsicWidth(for: $1, showsIndexColumn: true)
        }
        for availableWidth in [320, 1024, firstEightWidth, 1920] {
            let pages = HorizontalCandidateLayoutEngine.pages(
                candidates: candidates, configuration: configuration, metrics: metrics,
                maximumWidth: availableWidth)
            XCTAssertEqual(pages.flatMap(\.candidateIndexes), Array(candidates.indices))
            if availableWidth == firstEightWidth {
                XCTAssertEqual(pages[0].items.count, 8)
                XCTAssertEqual(pages[1].candidateIndexes.first, 8)
            }
            for pageIndex in pages.indices {
                let layout = HorizontalCandidateLayoutEngine.layout(
                    pages: pages, pageIndex: pageIndex, metrics: metrics)
                XCTAssertLessThanOrEqual(layout.items.count, configuration.keys.pageSize)
                XCTAssertLessThanOrEqual(layout.windowSize.width, availableWidth)
                XCTAssertEqual(layout.windowSize.width, try XCTUnwrap(layout.items.last).frame.maxX)
                XCTAssertEqual(layout.documentSize.width, layout.windowSize.width)
                XCTAssertEqual(layout.items.map(\.frame), pages[pageIndex].items.map(\.frame))
            }
            // Pages keep their natural widths, so the short last page is narrower than the first.
            let pageWidths = pages.map { $0.items.last?.frame.maxX ?? 0 }
            XCTAssertLessThan(try XCTUnwrap(pageWidths.last), try XCTUnwrap(pageWidths.first))
        }
    }

    func testPagesHonorConfiguredSelectionKeyCount() throws {
        for keys in ["asdf", "123456789", "123456789abcdef"] {
            let configuration = CandidateConfiguration(
                keys: CandidateSelectionKeys(keys), animationDuration: 0)
            let candidates = (0..<(keys.count * 2 + 1)).map {
                Candidate(displayString: String(repeating: "字", count: $0 % 4 + 1))
            }
            let controller = CandidateController.showing(
                candidates, selecting: 2, configuration: configuration)
            defer { controller.hide() }
            for page in 0..<3 {
                let start = page * keys.count
                let indexes = Array(start..<min(start + keys.count, candidates.count))
                XCTAssertEqual(controller.state.layout.items.map(\.candidateIndex), indexes)
                let naturalWidth = try XCTUnwrap(controller.state.layout.items.last).frame.maxX
                XCTAssertEqual(controller.state.layout.windowSize.width, naturalWidth)
                XCTAssertEqual(
                    try XCTUnwrap(controller.window).frame.width, naturalWidth, accuracy: 1)
                for (slot, index) in indexes.enumerated() {
                    XCTAssertEqual(
                        controller.candidateIndexAtKeyLabelIndex(UInt(slot)), UInt(index))
                    let item = try XCTUnwrap(controller.state.layout.item(for: index))
                    XCTAssertEqual(
                        controller.renderer[index]?.content.index, String(Array(keys)[slot]))
                    XCTAssertLessThanOrEqual(
                        item.frame.maxX, controller.state.layout.windowSize.width)
                }
                if page < 2 { XCTAssertTrue(controller.showNextPage()) }
            }
            XCTAssertFalse(controller.showNextPage())
            XCTAssertEqual(controller.candidateIndexAtKeyLabelIndex(1), UInt.max)
        }
    }

    func testPagedNavigationSelectsFirstCandidateOfEachPage() {
        let controller = CandidateController.showing(screenshotCandidates, selecting: 6)
        defer { controller.hide() }

        XCTAssertEqual(screenshotCandidates[controller.state.selection].displayString, "殷")
        XCTAssertTrue(controller.navigate(.down))
        XCTAssertEqual(controller.state.layout.items.first?.candidateIndex, 9)
        XCTAssertEqual(controller.state.selection, 9)
        XCTAssertEqual(screenshotCandidates[controller.state.selection].displayString, "氤")
        XCTAssertEqual(controller.renderer[9]?.content.index, "1")

        XCTAssertTrue(controller.navigate(.up))
        XCTAssertEqual(controller.state.layout.items.first?.candidateIndex, 0)
        XCTAssertEqual(controller.state.selection, 0)
    }

    private var defaultMetrics: CandidateMetrics {
        CandidateMetrics(
            requestedCandidateFont: .systemFont(ofSize: 16),
            requestedIndexFont: .systemFont(ofSize: 8)
        )
    }
}
