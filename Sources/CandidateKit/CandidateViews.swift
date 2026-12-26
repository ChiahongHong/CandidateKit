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
import QuartzCore

internal struct CandidatePanelDragTracker {
    private(set) var didDrag = false
    private var startingPointerLocation: NSPoint?
    private var pointerOffset = NSPoint.zero

    mutating func begin(pointerLocation: NSPoint, windowOrigin: NSPoint) {
        startingPointerLocation = pointerLocation
        pointerOffset = NSPoint(
            x: pointerLocation.x - windowOrigin.x,
            y: pointerLocation.y - windowOrigin.y
        )
        didDrag = false
    }

    mutating func updatedWindowOrigin(pointerLocation: NSPoint) -> NSPoint? {
        guard let startingPointerLocation else {
            return nil
        }
        let deltaX = pointerLocation.x - startingPointerLocation.x
        let deltaY = pointerLocation.y - startingPointerLocation.y
        guard
            didDrag
                || hypot(deltaX, deltaY) > CandidateStyle.Interaction.dragActivationDistance
        else {
            return nil
        }
        didDrag = true
        return NSPoint(
            x: pointerLocation.x - pointerOffset.x,
            y: pointerLocation.y - pointerOffset.y
        )
    }

    mutating func end() -> Bool {
        let shouldSuppressClick = didDrag
        startingPointerLocation = nil
        pointerOffset = .zero
        didDrag = false
        return shouldSuppressClick
    }
}

internal final class CandidatePanel: NSPanel {
    private var dragTracker = CandidatePanelDragTracker()
    var onManualMove: ((NSPoint) -> Void)?

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = NSWindow.Level(Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            dragTracker.begin(
                pointerLocation: convertPoint(toScreen: event.locationInWindow),
                windowOrigin: frame.origin
            )
        case .leftMouseDragged:
            let pointerLocation = convertPoint(toScreen: event.locationInWindow)
            if let origin = dragTracker.updatedWindowOrigin(pointerLocation: pointerLocation) {
                onManualMove?(origin)
                return
            }
        case .leftMouseUp:
            if dragTracker.end() {
                return
            }
        default:
            break
        }
        super.sendEvent(event)
    }
}

internal final class CandidateBackdropView: NSView {
    @Invalidating(.layout) var cornerRadius = CandidateStyle.Decoration.defaultCornerRadius

    private let effectView: NSView
    private let contentView: NSView
    private let glassContentContainer: NSView?
    private let appearanceCorrectionView: NSVisualEffectView?
    private let maskLayer = CAShapeLayer()

    init(contentView: NSView) {
        self.contentView = contentView
        if #available(macOS 26.0, *), let glassView = Self.makeStableGlassView() {
            let container = NSView()
            let correctionView = NSVisualEffectView()
            correctionView.material = .hudWindow
            correctionView.blendingMode = .behindWindow
            correctionView.state = .active
            correctionView.isHidden = true
            container.addSubview(correctionView)
            container.addSubview(contentView)
            glassView.contentView = container
            effectView = glassView
            glassContentContainer = container
            appearanceCorrectionView = correctionView
        } else {
            let visualEffectView = NSVisualEffectView()
            visualEffectView.material = .hudWindow
            visualEffectView.blendingMode = .behindWindow
            visualEffectView.state = .active
            visualEffectView.addSubview(contentView)
            effectView = visualEffectView
            glassContentContainer = nil
            appearanceCorrectionView = nil
        }

        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.mask = maskLayer
        addSubview(effectView)
    }

    required init?(coder: NSCoder) {
        nil
    }

    @available(macOS 26.0, *)
    private static func makeStableGlassView() -> NSGlassEffectView? {
        let glass = NSGlassEffectView()
        // This undocumented mode keeps glass in its inherited light/dark scheme.
        // Fall back to HUD vibrancy if either accessor disappears in a future OS.
        guard glass.responds(to: NSSelectorFromString("_adaptiveAppearance")),
            glass.responds(to: NSSelectorFromString("set_adaptiveAppearance:"))
        else { return nil }
        glass.setValue(1, forKey: "_adaptiveAppearance")
        glass.style = .regular
        return glass
    }

    var effectAppearanceName: NSAppearance.Name {
        effectView.effectiveAppearance.name
    }

    var isAppearanceCorrectionActive: Bool {
        appearanceCorrectionView?.isHidden == false
    }

    var appearanceCorrectionName: NSAppearance.Name? {
        appearanceCorrectionView?.effectiveAppearance.name
    }

    func synchronizeAppearance(_ appearance: NSAppearance?) {
        self.appearance = appearance
        effectView.appearance = appearance
        if #available(macOS 26.0, *), let glassView = effectView as? NSGlassEffectView {
            // Let glass propagate its adaptive appearance to the content hierarchy.
            // Adaptation is disabled at construction, so the inherited scheme stays stable.
            glassView.tintColor = nil
            appearanceCorrectionView?.appearance = appearance
            appearanceCorrectionView?.isHidden = !Self.requiresAppearanceCorrection(
                clientAppearance: appearance,
                systemAppearance: NSApplication.shared.effectiveAppearance
            )
        }
        effectView.needsDisplay = true
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        effectView.frame = bounds
        if #available(macOS 26.0, *), let glassView = effectView as? NSGlassEffectView {
            glassView.cornerRadius = 0
            glassView.contentView?.frame = glassView.bounds
            glassContentContainer?.frame = glassView.bounds
            appearanceCorrectionView?.frame = glassView.bounds
            contentView.frame = glassView.bounds
        } else {
            contentView.frame = effectView.bounds
        }
        updateMask()
    }

    static func requiresAppearanceCorrection(
        clientAppearance: NSAppearance?,
        systemAppearance: NSAppearance
    ) -> Bool {
        guard let clientAppearance else {
            return false
        }
        return isDark(clientAppearance) != isDark(systemAppearance)
    }

    private static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private func updateMask() {
        let rect = bounds
        let radius = min(cornerRadius, rect.height / 2, rect.width / 2)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + radius),
            control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - radius, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - radius),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + radius, y: rect.minY),
            control: CGPoint(x: rect.minX, y: rect.minY)
        )
        path.closeSubpath()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        maskLayer.frame = rect
        maskLayer.path = path
        CATransaction.commit()
    }
}

internal final class CandidateContentView: NSView {
    let titleView = NSTextField(labelWithString: "")
    let scrollView: NSScrollView
    private var headerHeight: CGFloat = 0
    private var padding: CGFloat = 0

    init(scrollView: NSScrollView) {
        self.scrollView = scrollView
        super.init(frame: .zero)
        titleView.lineBreakMode = .byTruncatingTail
        titleView.textColor = .secondaryLabelColor
        addSubview(titleView)
        addSubview(scrollView)
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ header: CandidateHeader) {
        titleView.stringValue = header.title
        titleView.toolTip = header.title.isEmpty ? nil : header.title
        titleView.font = header.font
        padding = header.padding
        headerHeight = header.height
        titleView.isHidden = header.title.isEmpty
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let contentHeight = max(0, bounds.height - headerHeight)
        scrollView.frame = NSRect(x: 0, y: 0, width: bounds.width, height: contentHeight)
        titleView.frame = NSRect(
            x: padding, y: contentHeight + padding / 2,
            width: max(0, bounds.width - padding * 2), height: max(0, headerHeight - padding))
    }
}

internal final class CandidateCanvasView: NSView {
    weak var candidateController: CandidateController?

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .list }
    override func accessibilityLabel() -> String? {
        let title = candidateController?.presentation.title ?? ""
        return title.isEmpty ? nil : title
    }
    override func accessibilityChildren() -> [Any]? {
        candidateController?.accessibilityChildren ?? []
    }
    override func accessibilityVisibleChildren() -> [Any]? {
        guard let controller = candidateController, controller.visible else { return [] }
        let elements = controller.accessibilityItems
        return controller.state.layout.items
            .filter {
                $0.frame.intersects(visibleRect) && elements.indices.contains($0.candidateIndex)
            }
            .map { elements[$0.candidateIndex] }
    }

    override func accessibilitySelectedChildren() -> [Any]? {
        candidateController?.accessibilityChildren.filter { $0.isAccessibilitySelected() } ?? []
    }
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        candidateController?.accessibilityNavigationActions
    }
    override func setAccessibilitySelectedChildren(_ children: [Any]?) {
        guard let item = children?.first as? CandidateAccessibilityItem,
            item.controller === candidateController
        else { return }
        item.setAccessibilitySelected(true)
    }
    var onAppearanceChange: (() -> Void)?
    @Invalidating(.display) var separatorRects: [NSRect] = []
    @Invalidating(.display) var spotlightRect: NSRect? = nil
    @Invalidating(.display) var spotlightAlpha: CGFloat = 1

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    var spotlightOpacity: CGFloat {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? CandidateStyle.Decoration.darkSpotlightOpacity
            : CandidateStyle.Decoration.lightSpotlightOpacity
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
        onAppearanceChange?()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        if let spotlightRect, spotlightRect.intersects(dirtyRect) {
            NSColor.white.withAlphaComponent(spotlightOpacity * spotlightAlpha).setFill()
            spotlightRect.fill()
        }

        NSColor.separatorColor.setFill()
        for separator in separatorRects where separator.intersects(dirtyRect) {
            separator.fill()
        }
    }
}

/// The fonts and corner radius that every item in a panel shares.
internal struct CandidateItemStyle: Equatable {
    var candidateFont: NSFont
    var indexFont: NSFont
    var detailFont: NSFont
    var cornerRadius: CGFloat
}

/// The texts of an item and where the layout placed them.
internal struct CandidateItemContent: Equatable {
    var candidate: String
    var index: String?
    var detail: String?
    var rects: CandidateTextRects
    var style: CandidateItemStyle
}

internal final class CandidateItemView: NSView {
    let candidateIndex: Int
    var content: CandidateItemContent {
        didSet { if content != oldValue { needsDisplay = true } }
    }
    @Invalidating(.display) var selected = false
    @Invalidating(.display) var selectionColors = CandidateSelectionColors.system
    var onSelect: ((Int) -> Void)?
    var onConfirm: ((Int) -> Void)?

    init(candidateIndex: Int, content: CandidateItemContent) {
        self.candidateIndex = candidateIndex
        self.content = content
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var isOpaque: Bool { false }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {}

    override func draw(_ dirtyRect: NSRect) {
        if selected {
            selectionColors.background.setFill()
            let inset = CandidateStyle.Decoration.selectionInset
            let radius = max(0, content.style.cornerRadius - inset)
            NSBezierPath(
                roundedRect: bounds.insetBy(dx: inset, dy: inset),
                xRadius: radius,
                yRadius: radius
            ).fill()
        }

        let secondaryColor = selected ? selectionColors.foreground : NSColor.secondaryLabelColor
        if let index = content.index, let rect = content.rects.index {
            drawText(
                index, font: content.style.indexFont, color: secondaryColor, rect: rect,
                alignment: .center)
        }
        if let detail = content.detail, let rect = content.rects.detail {
            drawText(detail, font: content.style.detailFont, color: secondaryColor, rect: rect)
        }
        drawText(
            content.candidate,
            font: content.style.candidateFont,
            color: selected ? selectionColors.foreground : .labelColor,
            rect: content.rects.candidate
        )
        super.draw(dirtyRect)
    }

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else {
            return
        }
        if event.clickCount >= 2 {
            onConfirm?(candidateIndex)
        } else {
            onSelect?(candidateIndex)
        }
    }

    private func drawText(
        _ text: String,
        font: NSFont,
        color: NSColor,
        rect: NSRect,
        alignment: NSTextAlignment = .left
    ) {
        guard rect.width > 0 else {
            return
        }
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = alignment
        paragraphStyle.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle,
        ]
        let textHeight = ceil(font.boundingRectForFont.height)
        let drawingRect = NSRect(
            x: rect.minX,
            y: floor(rect.midY - textHeight / 2),
            width: rect.width,
            height: textHeight
        )
        NSAttributedString(string: text, attributes: attributes).draw(
            with: drawingRect,
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        )
    }
}
