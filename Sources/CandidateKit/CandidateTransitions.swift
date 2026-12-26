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

@objc(CKCandidatePlacementSide)
public enum CandidatePlacementSide: Int, Sendable {
    case below
    case above
    case left
    case right
}

// AppKit asks the window server for a visible frame and for the main screen, and every redraw
// needs a screen. Both are evaluated only when they are needed.
internal struct CandidateScreenGeometry {
    let frame: NSRect
    private let resolveVisibleFrame: () -> NSRect
    var visibleFrame: NSRect { resolveVisibleFrame() }

    init(frame: NSRect, visibleFrame: @autoclosure @escaping () -> NSRect) {
        self.frame = frame
        resolveVisibleFrame = visibleFrame
    }
}

/// The screens that the panel can appear on. Tests pass fixed ones instead of `current`.
internal struct CandidateScreens {
    let all: [CandidateScreenGeometry]
    private let resolveMain: () -> CandidateScreenGeometry?
    var main: CandidateScreenGeometry? { resolveMain() }

    init(
        all: [CandidateScreenGeometry],
        main: @autoclosure @escaping () -> CandidateScreenGeometry?
    ) {
        self.all = all
        resolveMain = main
    }

    @MainActor static var current: CandidateScreens {
        func geometry(_ screen: NSScreen) -> CandidateScreenGeometry {
            CandidateScreenGeometry(frame: screen.frame, visibleFrame: screen.visibleFrame)
        }
        return CandidateScreens(
            all: NSScreen.screens.map(geometry),
            main: (NSScreen.main ?? NSScreen.screens.first).map(geometry))
    }

    func screen(containing anchorRect: NSRect) -> CandidateScreenGeometry? {
        all.first { $0.frame.contains(anchorRect.origin) } ?? screen(showingMostOf: anchorRect)
    }

    func screen(showingMostOf rect: NSRect) -> CandidateScreenGeometry? {
        var intersecting: CandidateScreenGeometry?
        var largestArea: CGFloat = 0
        for screen in all {
            let area = intersectionArea(screen.frame, rect)
            if area > largestArea {
                largestArea = area
                intersecting = screen
            }
        }
        return intersecting ?? main
    }

    private func intersectionArea(_ lhs: NSRect, _ rhs: NSRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        return intersection.width * intersection.height
    }
}

/// Decides where the panel goes: beside its anchor, or where it was last put by hand.
@MainActor
internal struct CandidatePlacement {
    struct Result: Equatable {
        var frame: NSRect
        /// Nil without an anchor.
        var side: CandidatePlacementSide?
    }

    static let anchorGap: CGFloat = 5

    /// Nil while the panel stays where it was put by hand.
    var anchor: CandidateAnchor?
    var screens: () -> CandidateScreens = { .current }

    func availableSize(forPanelAt frame: NSRect) -> NSSize {
        let screens = screens()
        let screen =
            if let anchor { screens.screen(containing: anchor.rect) } else {
                screens.screen(showingMostOf: frame)
            }
        guard let size = screen?.visibleFrame.size else {
            return CandidatePanelState.Environment.unbounded.availableSize
        }
        return NSSize(width: max(1, size.width), height: max(1, size.height))
    }

    /// The frame for a window size, fitted to the screen. `reservedSize` is the largest size
    /// that the side must have room for, and is only evaluated when there is a side to choose.
    /// `currentFrame` is where the panel is now.
    func place(
        _ windowSize: NSSize, reserving reservedSize: @autoclosure () -> NSSize,
        from currentFrame: NSRect
    ) -> Result {
        let screens = screens()
        guard let anchor else {
            // Manual placement replaces the text anchor, but resizing still respects screen bounds.
            let topLeft = NSPoint(x: currentFrame.minX, y: currentFrame.maxY)
            let bounds = screens.screen(showingMostOf: currentFrame)?.visibleFrame ?? .zero
            return Result(frame: fittedFrame(topLeft, size: windowSize, bounds: bounds))
        }
        let anchorRect = anchor.rect
        let bounds = screens.screen(containing: anchorRect)?.visibleFrame ?? .zero
        let reservedSize = reservedSize()
        let requiredSize = NSSize(
            width: max(windowSize.width, reservedSize.width),
            height: max(windowSize.height, reservedSize.height))
        let usesVerticalText = anchor.usesVerticalText
        let textRect = usesVerticalText ? anchor.compositionRect ?? anchorRect : anchorRect
        let sides: [CandidatePlacementSide] =
            usesVerticalText ? [.left, .right, .below, .above] : [.below, .above, .left, .right]
        let sideTop = anchorRect.maxY
        let gap = Self.anchorGap
        var placement: (CandidatePlacementSide, NSPoint) = (.below, anchorRect.origin)
        for side in sides {
            let point: NSPoint
            let fits: Bool
            switch side {
            case .below:
                point = NSPoint(x: anchorRect.minX, y: textRect.minY - gap)
                fits = point.y - requiredSize.height >= bounds.minY
            case .above:
                point = NSPoint(x: anchorRect.minX, y: textRect.maxY + gap + windowSize.height)
                fits = textRect.maxY + gap + requiredSize.height <= bounds.maxY
            case .left:
                let leadingX =
                    usesVerticalText
                    ? textRect.minX : anchor.compositionLeadingX ?? anchorRect.minX
                point = NSPoint(x: leadingX - gap - windowSize.width, y: sideTop)
                fits = leadingX - gap - requiredSize.width >= bounds.minX
            case .right:
                // Resolve the host's trailing edge only when right-side placement is necessary.
                let trailingX =
                    usesVerticalText
                    ? textRect.maxX : anchor.compositionTrailingX?() ?? anchorRect.maxX
                point = NSPoint(x: trailingX + gap, y: sideTop)
                fits = point.x + requiredSize.width <= bounds.maxX
            }
            placement = (side, point)
            if fits { break }
        }
        return Result(
            frame: fittedFrame(placement.1, size: windowSize, bounds: bounds), side: placement.0)
    }

    private func fittedFrame(_ topLeft: NSPoint, size: NSSize, bounds: NSRect) -> NSRect {
        let x = max(bounds.minX, min(topLeft.x, bounds.maxX - size.width))
        let y = min(bounds.maxY, max(topLeft.y, bounds.minY + size.height))
        return NSRect(x: x, y: y - size.height, width: size.width, height: size.height)
    }
}

extension NSRect {
    static func interpolated(from start: NSRect, to end: NSRect, progress: CGFloat) -> NSRect {
        NSRect(
            x: start.origin.x + (end.origin.x - start.origin.x) * progress,
            y: start.origin.y + (end.origin.y - start.origin.y) * progress,
            width: start.width + (end.width - start.width) * progress,
            height: start.height + (end.height - start.height) * progress
        )
    }
}

@MainActor
internal final class CandidateTransitionDriver {
    private let duration: TimeInterval
    private weak var window: NSWindow?
    private let update: (CGFloat) -> Void
    private let completion: () -> Void
    private var windowDisplayLink: AnyObject?
    private var fallbackTimer: Timer?
    private var startingTime: CFTimeInterval = 0
    private var hasCompleted = false

    init(
        duration: TimeInterval,
        window: NSWindow?,
        update: @escaping (CGFloat) -> Void,
        completion: @escaping () -> Void
    ) {
        self.duration = duration
        self.window = window
        self.update = update
        self.completion = completion
    }

    func start() {
        guard duration > 0 else {
            finish()
            return
        }
        startingTime = CACurrentMediaTime()
        update(0)
        if #available(macOS 14.0, *), let window {
            let displayLink = window.displayLink(
                target: self,
                selector: #selector(windowDisplayLinkDidFire)
            )
            displayLink.add(to: .main, forMode: .common)
            windowDisplayLink = displayLink
            return
        }

        // macOS 13 has no window display link, so a timer drives the frames there.
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fallbackTimer = timer
    }

    func finish() {
        guard !hasCompleted else {
            return
        }
        hasCompleted = true
        stopDisplayLink()
        update(1)
        completion()
    }

    private func tick() {
        guard !hasCompleted else {
            return
        }
        let elapsed = CACurrentMediaTime() - startingTime
        let linearProgress = min(max(elapsed / duration, 0), 1)
        if linearProgress >= 1 {
            finish()
        } else {
            // Ease in and out along a half cosine wave.
            update((1 - cos(.pi * linearProgress)) / 2)
        }
    }

    private func stopDisplayLink() {
        if #available(macOS 14.0, *) {
            (windowDisplayLink as? CADisplayLink)?.invalidate()
        }
        windowDisplayLink = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil
    }

    @objc private func windowDisplayLinkDidFire() {
        tick()
    }
}
