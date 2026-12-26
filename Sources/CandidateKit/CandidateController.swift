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

@objc(CKCandidateOrientation)
public enum CandidateOrientation: Int, Sendable {
    case horizontal
    case vertical
}

@objc(CKCandidateNavigation)
public enum CandidateNavigation: Int, Sendable {
    case left
    case right
    case up
    case down
    case pageUp
    case pageDown
    case home
    case end
    /// Steps to the previous candidate and wraps from the first to the last, like Shift-Tab.
    case itemBackward
    /// Steps to the next candidate and wraps from the last to the first, like Tab.
    case itemForward
}

public struct CandidateConfiguration: Equatable, Sendable {
    public var orientation: CandidateOrientation
    public var allowsExpansion: Bool
    public var keys: CandidateSelectionKeys
    public var animationDuration: TimeInterval
    public var verticalMaximumVisibleColumns: Int
    /// Whether `handleKeyEvent(_:)` commits the candidate whose index label matches the key.
    public var handlesIndexLabelKeys: Bool

    public init(
        orientation: CandidateOrientation = .horizontal,
        allowsExpansion: Bool = true,
        keys: CandidateSelectionKeys = CandidateSelectionKeys("123456789"),
        animationDuration: TimeInterval = 0.2,
        verticalMaximumVisibleColumns: Int = 5,
        handlesIndexLabelKeys: Bool = true
    ) {
        self.orientation = orientation
        self.allowsExpansion = allowsExpansion
        self.keys = keys
        self.animationDuration = animationDuration
        self.verticalMaximumVisibleColumns = verticalMaximumVisibleColumns
        self.handlesIndexLabelKeys = handlesIndexLabelKeys
    }

    public static var `default`: CandidateConfiguration {
        CandidateConfiguration()
    }
}

@objc(CKCandidate)
public final class Candidate: NSObject {
    @objc public let displayString: String
    @objc public let detail: String?
    @objc public let accessibilityReading: String?

    @objc public init(
        displayString: String, detail: String? = nil, accessibilityReading: String? = nil
    ) {
        self.displayString = displayString
        self.detail = detail?.isEmpty == true ? nil : detail
        self.accessibilityReading = accessibilityReading
        super.init()
    }
}

@objc(CKCandidateKeyLabel)
public final class CandidateKeyLabel: NSObject {
    @objc public let key: String
    @objc public let displayedText: String

    @objc public init(key: String, displayedText: String) {
        self.key = key
        self.displayedText = displayedText
        super.init()
    }
}

@MainActor
@objc(CKCandidateControllerDelegate)
public protocol CandidateControllerDelegate: AnyObject {
    func candidateController(
        _ controller: CandidateController,
        requestExplanationFor candidate: String,
        reading: String
    ) -> String?
    func candidateController(
        _ controller: CandidateController, didSelectCandidateAtIndex index: UInt)
}

@MainActor
@objc(CKCandidateController)
public class CandidateController: NSWindowController {
    @objc public weak var delegate: (any CandidateControllerDelegate)?

    public var onSelectionChange: ((Int, Candidate) -> Void)?
    public var onConfirmation: ((Int, Candidate) -> Void)?

    public var presentation: CandidatePresentation { state.presentation }

    /// Empty while the keys are hidden.
    @objc public var keyLabels: [CandidateKeyLabel] { state.numbering.keyLabels }

    private var previewAccentColor: NSColor?

    @_spi(CandidatePreview)
    public static func previewCandidateItem(_ text: String) -> (
        view: NSView, setColors: (NSColor, NSColor) -> Void
    ) {
        let font = NSFont.systemFont(ofSize: CandidateStyle.Typography.referenceSize)
        let state = CandidatePanelState(
            CandidatePresentation(
                candidates: [Candidate(displayString: text)],
                candidateFont: font, keyLabelFont: font))
        let layoutItem = state.layout.items[0]
        let item = CandidateItemView(candidateIndex: 0, content: state.content(of: layoutItem))
        item.frame = layoutItem.frame
        item.selected = true
        return (
            item,
            { background, foreground in
                item.selectionColors = CandidateSelectionColors(
                    background: background, foreground: foreground)
            }
        )
    }

    // Preview-only injection uses the same resolver and item updates as a client accent.
    @_spi(CandidatePreview)
    public func previewAccent(_ color: NSColor?) -> (background: NSColor, foreground: NSColor) {
        previewAccentColor = color
        refreshContentTheme()
        var colors = (resolvedSelectionColors.background, resolvedSelectionColors.foreground)
        canvasView.effectiveAppearance.performAsCurrentDrawingAppearance {
            colors = (
                colors.0.usingColorSpace(.sRGB) ?? colors.0,
                colors.1.usingColorSpace(.sRGB) ?? colors.1
            )
        }
        return colors
    }

    /// `UInt.max` while there are no candidates. Assigned values clamp to the last candidate.
    @objc public var selectedCandidateIndex: UInt {
        get {
            state.selection < 0 ? UInt.max : UInt(state.selection)
        }
        set {
            setSelection(Int(clamping: newValue))
        }
    }

    @objc public var visible: Bool { window?.isVisible == true }

    internal let candidatePanel: CandidatePanel
    internal let backdropView: CandidateBackdropView
    internal let contentView: CandidateContentView
    internal let scrollView: NSScrollView
    internal let canvasView: CandidateCanvasView

    internal private(set) var state: CandidatePanelState
    internal var placement = CandidatePlacement()
    internal let renderer = CandidateRenderer()
    internal var accessibilityItems: [CandidateAccessibilityItem] = []
    internal var isFrameTransitionActive: Bool { frameTransitionDriver != nil }
    internal var frameTransitionDriver: CandidateTransitionDriver?
    public private(set) var placementSide: CandidatePlacementSide?
    internal var resolvedSelectionColors = CandidateSelectionColors.system

    public init() {
        state = CandidatePanelState(CandidatePresentation(candidates: []))

        let panel = CandidatePanel()
        let canvas = CandidateCanvasView(frame: .zero)
        let scroll = NSScrollView(frame: .zero)
        let content = CandidateContentView(scrollView: scroll)
        let backdrop = CandidateBackdropView(contentView: content)
        self.candidatePanel = panel
        self.canvasView = canvas
        self.scrollView = scroll
        self.backdropView = backdrop
        self.contentView = content

        super.init(window: panel)

        panel.contentView = backdrop
        panel.onManualMove = { [weak self] origin in
            self?.movePanelManually(to: origin)
        }
        canvas.candidateController = self
        scroll.documentView = canvas
        scroll.drawsBackground = false
        scroll.contentView.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = NSScroller.preferredScrollerStyle
        scroll.contentView.postsBoundsChangedNotifications = true
        canvas.onAppearanceChange = { [weak self] in
            self?.refreshContentTheme()
        }

        NotificationCenter.default.addObserver(
            self, selector: #selector(clipViewBoundsDidChange),
            name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        NotificationCenter.default.addObserver(
            self, selector: #selector(preferredScrollerStyleDidChange),
            name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
        refreshTheme()
    }

    public required init?(coder: NSCoder) {
        nil
    }

    @objc private func clipViewBoundsDidChange(_ notification: Notification) {
        scrollBoundsDidChange()
    }

    @objc private func preferredScrollerStyleDidChange(_ notification: Notification) {
        handlePreferredScrollerStyleChange(to: NSScroller.preferredScrollerStyle)
    }

    internal func refreshTheme() {
        candidatePanel.appearance = presentation.clientAppearance
        backdropView.synchronizeAppearance(presentation.clientAppearance)
        refreshContentTheme()
        candidatePanel.contentView?.needsDisplay = true
        backdropView.needsDisplay = true
        canvasView.needsDisplay = true
        scrollView.needsDisplay = true
        scrollView.verticalScroller?.needsDisplay = true
        scrollView.horizontalScroller?.needsDisplay = true
    }

    internal func refreshContentTheme() {
        // Content inherits the glass appearance, which can differ from the client's scheme.
        resolvedSelectionColors = CandidateThemeResolver.resolvedSelectionColors(
            appearance: canvasView.effectiveAppearance,
            clientBundleIdentifier: presentation.clientBundleIdentifier,
            accentOverride: previewAccentColor
        )
        for case let itemView as CandidateItemView in canvasView.subviews {
            itemView.selectionColors = resolvedSelectionColors
        }
    }

    // Connecting or disconnecting a mouse can change the preferred style while the panel is open.
    internal func handlePreferredScrollerStyleChange(to style: NSScroller.Style) {
        finishFrameTransition()
        scrollView.scrollerStyle = style
        followEnvironment()
    }

    /// Replaces everything that the panel shows, and shows it unless there are no candidates.
    public func present(_ presentation: CandidatePresentation, at position: CandidatePosition) {
        // The panel stays hidden until everything is in place, and VoiceOver announces it as new.
        hide()
        state = CandidatePanelState(presentation, environment: state.environment)
        resetAccessibilityItems()
        scroll(to: .zero)
        refreshTheme()
        guard !presentation.candidates.isEmpty else { return }
        move(to: position)
        emitSelectionChange(from: -1)
        window?.orderFrontRegardless()
        notifyAccessibilityPresentation()
    }

    /// Moves the panel without changing what it shows.
    public func move(to position: CandidatePosition) {
        finishFrameTransition()
        switch position {
        case .near(let anchor):
            placement.anchor = anchor
            render()
        case .mainScreenCenter:
            guard let bounds = placement.screens().main?.visibleFrame, let window else { return }
            // Centering needs the final window size, even while the panel is still hidden.
            if !visible { render() }
            movePanelManually(
                to: NSPoint(
                    x: bounds.midX - window.frame.width / 2,
                    y: bounds.midY - window.frame.height / 2))
        }
    }

    public func hide() {
        finishFrameTransition()
        window?.orderOut(nil)
    }

    internal func movePanelManually(to origin: NSPoint) {
        finishFrameTransition()
        guard let window else { return }
        window.setFrameOrigin(origin)
        // A manual position replaces the composition anchor until the host supplies a new one.
        placement.anchor = nil
        placementSide = nil
        followEnvironment()
    }

    @objc(navigate:)
    @discardableResult
    public func navigate(_ navigation: CandidateNavigation) -> Bool {
        guard visible else {
            return false
        }
        finishFrameTransition()
        let previousSelection = state.selection
        let wasExpanded = state.isExpanded
        guard state.navigate(navigation) else {
            // A key that cannot move the selection still brings it back into view.
            ensureSelectionVisible()
            return false
        }
        if state.isExpanded != wasExpanded {
            animateExpansion()
        } else {
            scrollToPage(from: previousSelection)
            render()
        }
        emitSelectionChange(from: previousSelection)
        return true
    }

    @objc(handleKeyEvent:)
    @discardableResult
    public func handleKeyEvent(_ event: NSEvent) -> Bool {
        guard visible else {
            return false
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) || flags.contains(.control) {
            return false
        }

        if event.charactersIgnoringModifiers == " " && !flags.contains(.option) {
            showNextPage()
            return true
        }

        if event.keyCode == 48 {
            guard !flags.contains(.option) else {
                return false
            }
            return navigate(flags.contains(.shift) ? .itemBackward : .itemForward)
        }

        if !flags.contains(.shift) && !flags.contains(.option) {
            let navigation: CandidateNavigation? =
                switch event.specialKey {
                case .leftArrow: .left
                case .rightArrow: .right
                case .upArrow: .up
                case .downArrow: .down
                case .pageUp: .pageUp
                case .pageDown: .pageDown
                case .home: .home
                case .end: .end
                default: nil
                }
            if let navigation {
                return navigate(navigation)
            }
            if event.keyCode == 36 || event.keyCode == 76 {
                confirmSelectedCandidate()
                return true
            }
        }

        guard presentation.configuration.handlesIndexLabelKeys,
            !flags.contains(.option),
            !flags.contains(.shift),
            let characters = event.charactersIgnoringModifiers,
            characters.count == 1
        else {
            return false
        }
        return commitCandidate(matchingIndexLabel: Character(characters))
    }

    @objc @discardableResult
    public func highlightNextCandidate() -> Bool {
        navigate(presentation.configuration.orientation == .vertical ? .down : .right)
    }

    @objc @discardableResult
    public func highlightPreviousCandidate() -> Bool {
        navigate(presentation.configuration.orientation == .vertical ? .up : .left)
    }

    @objc @discardableResult
    public func showNextPage() -> Bool {
        navigate(.pageDown)
    }

    @objc @discardableResult
    public func showPreviousPage() -> Bool {
        navigate(.pageUp)
    }

    @objc public func candidateIndexAtKeyLabelIndex(_ index: UInt) -> UInt {
        guard visible, let resolved = state.numbering.candidateIndex(atSlot: Int(clamping: index))
        else {
            return UInt.max
        }
        return UInt(resolved)
    }

    public func candidateIndex(forIndexLabel label: Character) -> Int? {
        visible ? state.numbering.candidateIndex(forKey: label) : nil
    }

    @discardableResult
    public func commitCandidate(matchingIndexLabel label: Character) -> Bool {
        guard let index = candidateIndex(forIndexLabel: label) else {
            return false
        }
        confirmCandidate(at: index)
        return true
    }

    @objc public func confirmSelectedCandidate() {
        confirmCandidate(at: state.selection)
    }

    // The screen or the scrollers can change while the panel is open.
    private func followEnvironment() {
        if visible, state.environment != environment { render() }
    }

    private var environment: CandidatePanelState.Environment {
        CandidatePanelState.Environment(
            availableSize: placement.availableSize(forPanelAt: window?.frame ?? .zero),
            scrollerStyle: scrollView.scrollerStyle)
    }

    private func render(scrollOrigin: NSPoint? = nil) {
        state.adapt(to: environment)
        let layout = state.layout
        let origin = scrollOrigin ?? scrollView.contentView.bounds.origin
        contentView.configure(state.header)
        synchronizeItemViews()
        configureScrollers(for: layout)

        updateWindowFrame()
        // AppKit can round fractional window sizes. Match the accepted size during redraws,
        // just as expansion transitions do, so selection changes cannot shift the border.
        let acceptedWindowSize = window?.frame.size ?? layout.windowSize
        layoutContent(size: acceptedWindowSize)
        backdropView.frame = NSRect(origin: .zero, size: acceptedWindowSize)
        scroll(to: layout.clampedScrollOrigin(origin))
        ensureSelectionVisible()
        if visible {
            NSAccessibility.post(element: canvasView, notification: .layoutChanged)
        }
    }

    private func synchronizeItemViews() {
        renderer.synchronize(
            layout: state.layout, selection: state.selection, colors: resolvedSelectionColors,
            canvas: canvasView, content: state.content(of:), makeItem: makeItemView)
        backdropView.cornerRadius = state.layout.cornerRadius
    }

    internal func configureScrollers(for layout: CandidatePanelLayout) {
        scrollView.hasVerticalScroller = layout.hasVerticalScroller
        scrollView.hasHorizontalScroller = layout.hasHorizontalScroller
        scrollView.verticalScrollElasticity = layout.hasVerticalScroller ? .automatic : .none
        scrollView.horizontalScrollElasticity = layout.hasHorizontalScroller ? .automatic : .none
    }

    internal func layoutContent(size: NSSize) {
        contentView.frame = NSRect(origin: .zero, size: size)
        contentView.needsLayout = true
        contentView.layoutSubtreeIfNeeded()
    }

    private func makeItemView(
        candidateIndex: Int, content: CandidateItemContent
    ) -> CandidateItemView {
        let view = CandidateItemView(candidateIndex: candidateIndex, content: content)
        view.onSelect = { [weak self] index in
            guard self?.isFrameTransitionActive == false else { return }
            // A clicked candidate is already on screen, so the viewport stays where it is.
            self?.setSelection(index, alignsViewportToPage: false)
        }
        view.onConfirm = { [weak self] index in
            guard self?.isFrameTransitionActive == false else { return }
            self?.confirmCandidate(at: index)
        }
        return view
    }

    private func updateWindowFrame() {
        let target = targetPlacement
        placementSide = target.side
        applyWindowFramePreservingTopLeft(target.frame, display: true)
    }

    private var targetPlacement: CandidatePlacement.Result {
        placement.place(
            state.layout.windowSize, reserving: state.reservedWindowSize,
            from: window?.frame ?? .zero)
    }

    private func applyWindowFramePreservingTopLeft(_ frame: NSRect, display: Bool = false) {
        guard let window else { return }
        window.setFrame(frame, display: false)
        // Preserve the interpolated top-left after AppKit accepts and rounds the size.
        // Deriving the origin from the requested height alone can move the top edge.
        let topLeft = NSPoint(x: frame.minX, y: frame.maxY)
        if window.frame.minX != topLeft.x || window.frame.maxY != topLeft.y {
            window.setFrameTopLeftPoint(topLeft)
        }
        if display { window.displayIfNeeded() }
    }

    internal func finishFrameTransition() {
        frameTransitionDriver?.finish()
    }

    internal func setSelection(_ requestedIndex: Int, alignsViewportToPage: Bool = true) {
        finishFrameTransition()
        let previousIndex = state.selection
        state.select(requestedIndex)
        guard state.selection != previousIndex else {
            renderer[previousIndex]?.needsDisplay = true
            return
        }
        if visible {
            if alignsViewportToPage { scrollToPage(from: previousIndex) }
            render()
        }
        emitSelectionChange(from: previousIndex)
    }

    internal func confirmCandidate(at index: Int) {
        guard visible, state.candidates.indices.contains(index) else {
            return
        }
        onConfirmation?(index, state.candidates[index])
        delegate?.candidateController(self, didSelectCandidateAtIndex: UInt(index))
    }

    internal func emitSelectionChange(from previousIndex: Int) {
        notifyAccessibilitySelection()
        guard state.selection != previousIndex, state.candidates.indices.contains(state.selection)
        else {
            return
        }
        onSelectionChange?(state.selection, state.candidates[state.selection])
    }

    private func animateExpansion() {
        guard let window else { return }
        state.adapt(to: environment)
        let expanding = state.isExpanded
        let startWindowFrame = window.frame
        let target = targetPlacement
        guard target.side == placementSide else {
            render(scrollOrigin: .zero)
            return
        }

        // The first column stays in place in both layouts, so only the window animates.
        // Expanding shows the new columns at once and lets the growing window reveal them.
        // Collapsing keeps the old columns until the shrinking window has hidden them.
        if expanding {
            synchronizeItemViews()
        }
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.verticalScrollElasticity = .none
        scrollView.horizontalScrollElasticity = .none
        scroll(to: .zero)

        let driver = CandidateTransitionDriver(
            duration: presentation.configuration.animationDuration,
            window: window,
            update: { [weak self] progress in
                guard let self else { return }
                let frame = NSRect.interpolated(
                    from: startWindowFrame,
                    to: target.frame,
                    progress: progress
                )
                applyWindowFramePreservingTopLeft(frame)
                let acceptedWindowSize = window.frame.size
                backdropView.frame = NSRect(origin: .zero, size: acceptedWindowSize)
                layoutContent(size: acceptedWindowSize)
                canvasView.spotlightAlpha = expanding ? progress : 1 - progress
                backdropView.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
            },
            completion: { [weak self] in
                guard let self else { return }
                render(scrollOrigin: .zero)
                if state.layout.hasVerticalScroller || state.layout.hasHorizontalScroller,
                    scrollView.scrollerStyle != .legacy
                {
                    scrollView.flashScrollers()
                }
                backdropView.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                frameTransitionDriver = nil
            }
        )
        frameTransitionDriver = driver
        driver.start()
    }

    private func scroll(to origin: NSPoint) {
        scrollView.contentView.scroll(to: origin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func scrollToPage(from previousSelection: Int) {
        let viewport = scrollView.contentView.bounds
        if let origin = state.pageScrollOrigin(from: previousSelection, in: viewport) {
            scroll(to: origin)
        }
    }

    internal func ensureSelectionVisible() {
        let viewport = scrollView.contentView.bounds
        if let origin = state.layout.scrollOrigin(revealing: state.selection, in: viewport) {
            scroll(to: origin)
        }
    }

    internal func scrollBoundsDidChange() {
        let previousRange = state.numbering.range
        guard state.scroll(toOffset: scrollView.contentView.bounds.minY) else { return }
        // Only the candidates that lose or gain a label look different.
        for index in Set(previousRange).union(state.numbering.range) {
            if let item = state.layout.item(for: index) {
                renderer[index]?.content = state.content(of: item)
            }
        }
    }
}
