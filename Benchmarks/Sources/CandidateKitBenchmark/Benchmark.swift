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
import CandidateKit

@main
@MainActor
struct Main {
    // Usage: CandidateKitBenchmark PART [SCENARIO...]
    // Without scenarios, every scenario of the part runs. compare.py lists the parts.
    static func main() {
        // App Nap would throttle a background tool, which an active input method never sees.
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical], reason: "Benchmark")
        NSApplication.shared.setActivationPolicy(.accessory)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                let arguments = CommandLine.arguments.dropFirst()
                let benchmark = Benchmark(only: Set(arguments.dropFirst()))
                benchmark.run(part: arguments.first ?? "")
                ProcessInfo.processInfo.endActivity(activity)
                exit(0)
            }
        }
        NSApplication.shared.run()
    }
}

@MainActor
final class Benchmark {
    private let host = BenchmarkHost()
    private let only: Set<String>
    /// Typing leaves pauses between operations. A held key or a fast scroll does not.
    private var pause = 0.0
    private var pace = ""
    private var unusedSeed = 100

    private var controller: CandidateController { host.controller }
    private var window: NSWindow { host.controller.window! }
    private var selection: UInt { host.controller.selectedCandidateIndex }

    init(only: Set<String>) {
        self.only = only
    }

    func run(part: String) {
        let path = part.split(separator: "/").map(String.init)
        if path.first != "memory" { warmUp() }
        switch path.first {
        case "paused":
            (pace, pause) = ("paused", 0.012)
            for count in [9, 200, 469] { measureOperations(count, at: .near, samples: 8) }
        case "continuous":
            (pace, pause) = ("continuous", 0)
            for count in [9, 60, 200, 1000] { measureOperations(count, at: .near, samples: 12) }
            for count in [9, 200] { measureOperations(count, at: .center, samples: 12) }
        case "animation":
            for count in [60, 200, 469] { measureAnimation(count) }
        case "server":
            for load in ["idle", "move", "scroll", "animate"] { measureWindowServer(load) }
        case "memory":
            measureMemory(Panel(kind: Panel.Kind(rawValue: path[1])!, count: Int(path[2])!))
        default:
            fatalError("Unknown part \(part)")
        }
    }

    // MARK: - Single operations

    /// Runs an operation several times and reports it. The time ends when the changes are on their
    /// way to the window server, because an app that draws less can still make that part slower.
    /// Every sample is checked, so an operation that does nothing cannot look fast.
    private func measure(
        _ operation: String, in panel: Panel, samples: Int,
        before: (Int) -> Void = { _ in }, check: (Int) -> Bool, action: (Int) -> Void
    ) {
        let scenario = "\(name(of: panel))/\(operation)"
        guard only.isEmpty || only.contains(scenario) else { return }
        var used: [Usage] = []
        var beforeCommit: [Double] = []
        let unmeasured = 2
        for index in 0..<samples + unmeasured {
            autoreleasepool {
                before(index)
                window.displayIfNeeded()
                CATransaction.flush()
                if pause > 0 { wait(pause) }
                let start = Usage.now()
                action(index)
                window.displayIfNeeded()
                let drawn = Usage.now()
                CATransaction.flush()
                let end = Usage.now()
                precondition(check(index), "\(scenario) did not do its work in sample \(index)")
                guard index >= unmeasured else { return }
                used.append(end - start)
                beforeCommit.append((drawn - start).time)
            }
        }
        report(
            scenario,
            [
                "time": quantile(used.map(\.time), 0.5),
                "slowest tenth": quantile(used.map(\.time), 0.9),
                "before commit": quantile(beforeCommit, 0.5),
                "cpu": quantile(used.map(\.cpu), 0.5),
                "instructions": quantile(used.map(\.instructions), 0.5),
                "cycles": quantile(used.map(\.cycles), 0.5),
            ])
    }

    private func measureOperations(_ count: Int, at position: Panel.Position, samples: Int) {
        for kind in Panel.Kind.allCases {
            let panel = Panel(kind: kind, count: count, position: position)
            guard only.isEmpty || only.contains(where: { $0.hasPrefix(name(of: panel) + "/") })
            else { continue }
            measureShowing(panel, samples: count >= 469 ? max(6, samples / 2) : samples)
            measureMoving(panel, samples: samples)
            if kind == .paged, count > 9 { measureScrolling(panel, samples: samples) }
            if kind == .expandable, count > 9 { measureExpanding(panel, samples: samples) }
        }
        controller.hide()
    }

    private func measureShowing(_ panel: Panel, samples: Int) {
        let shown: (Int) -> Bool = { [self] _ in controller.visible && selection == 0 }
        for seed in 0...1 { show(panel, seed: seed) }
        measure(
            "open", in: panel, samples: samples,
            before: { [self] _ in controller.hide() },
            check: shown,
            action: { [self] in host.update(panel, seed: $0 % 2) })
        measure(
            "open-new-text", in: panel, samples: samples,
            before: { [self] _ in
                controller.hide()
                unusedSeed += 1
            },
            check: shown,
            action: { [self] _ in host.update(panel, seed: unusedSeed) })
        // The input method hides and presents again for every update.
        measure(
            "update", in: panel, samples: samples,
            check: shown,
            action: { [self] in host.update(panel, seed: $0 % 2) })
        measure(
            "hide", in: panel, samples: samples,
            before: { [self] in host.update(panel, seed: $0 % 2) },
            check: { [self] _ in !controller.visible },
            action: { [self] _ in controller.hide() })
    }

    private func measureMoving(_ panel: Panel, samples: Int) {
        show(panel)
        measureMoves("move", in: panel, samples: samples) {
            $0 % 8 < 4 ? .itemForward : .itemBackward
        }
        guard panel.count > 9 else { return }
        // Every ninth step reaches the next page or column.
        show(panel)
        measureMoves("walk", in: panel, samples: 27) { _ in .itemForward }
        show(panel)
        // The first step to the right only expands an expandable panel.
        if panel.kind == .expandable { _ = controller.navigate(.right) }
        measureMoves("page", in: panel, samples: samples) { $0 % 4 < 2 ? .pageDown : .pageUp }
        show(panel)
        measureMoves("end-home", in: panel, samples: samples) { $0 % 2 == 0 ? .end : .home }
    }

    private func measureMoves(
        _ operation: String, in panel: Panel, samples: Int, step: (Int) -> CandidateNavigation
    ) {
        var last = selection
        measure(
            operation, in: panel, samples: samples,
            check: { _ in moved(from: &last) },
            action: { [self] in _ = controller.navigate(step($0)) })
    }

    private func measureScrolling(_ panel: Panel, samples: Int) {
        // New text, so that no row has been drawn before.
        unusedSeed += 1
        show(panel, seed: unusedSeed)
        let clipView = scrollView.contentView
        let rowPitch = (clipView.documentRect.height + 1) / CGFloat(panel.count)
        for operation in ["scroll-new-row", "scroll-seen-row"] {
            clipView.scroll(to: .zero)
            var last = controller.candidateIndexAtKeyLabelIndex(0)
            measure(
                operation, in: panel, samples: samples,
                check: { [self] _ in
                    defer { last = controller.candidateIndexAtKeyLabelIndex(0) }
                    return controller.candidateIndexAtKeyLabelIndex(0) != last
                },
                action: { clipView.scroll(to: NSPoint(x: 0, y: CGFloat($0 + 1) * rowPitch)) })
        }
        // Less than a row at a time, so the labels stay on the same candidates.
        clipView.scroll(to: NSPoint(x: 0, y: 2 * rowPitch))
        measure(
            "scroll-pixel", in: panel, samples: samples * 2,
            check: { _ in clipView.bounds.minY > 2 * rowPitch },
            action: {
                clipView.scroll(to: NSPoint(x: 0, y: 2 * rowPitch + 1 + CGFloat($0 % 5)))
            })

        show(panel)
        var last = selection
        measure(
            "click", in: panel, samples: samples,
            check: { _ in moved(from: &last) },
            action: { [self] in
                let row = NSPoint(x: 20, y: (CGFloat(3 + $0 % 2) + 0.5) * rowPitch)
                click(at: clipView.documentView!.convert(row, to: nil))
            })
    }

    private func measureExpanding(_ panel: Panel, samples: Int) {
        var width: CGFloat = 0
        measure(
            "expand", in: panel, samples: samples,
            before: { [self] in
                host.update(panel, seed: $0 % 2)
                width = window.frame.width
            },
            check: { [self] _ in window.frame.width > width },
            action: { [self] _ in _ = controller.navigate(.right) })
        measure(
            "collapse", in: panel, samples: samples,
            before: { [self] in
                host.update(panel, seed: $0 % 2)
                _ = controller.navigate(.right)
                width = window.frame.width
            },
            check: { [self] _ in window.frame.width < width },
            action: { [self] _ in _ = controller.navigate(.left) })

        show(panel)
        _ = controller.navigate(.right)
        measureMoves("expanded-move", in: panel, samples: samples) { $0 % 2 == 0 ? .down : .up }
        measureMoves("expanded-column", in: panel, samples: samples) {
            $0 % 2 == 0 ? .right : .left
        }
    }

    // MARK: - Animation, window server, and memory

    private func measureAnimation(_ count: Int) {
        let panel = Panel(kind: .expandable, count: count, animationDuration: 0.2)
        for operation in ["expand", "collapse"] {
            let scenario = "animation/expandable/\(count)/\(operation)"
            guard only.isEmpty || only.contains(scenario) else { continue }
            var samples: [[String: Double]] = []
            for seed in 0...1 {
                show(panel, seed: seed)
                if operation == "collapse" { _ = controller.navigate(.right) }
                wait(0.4)
                samples.append(animate(operation == "expand" ? .right : .left))
            }
            report(scenario, samples[0].merging(samples[1]) { ($0 + $1) / 2 })
        }
        controller.hide()
    }

    private func animate(_ step: CandidateNavigation) -> [String: Double] {
        // Every frame of the animation resizes the window.
        var frames: [Double] = []
        let observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification, object: window, queue: nil
        ) { _ in MainActor.assumeIsolated { frames.append(Usage.now().time) } }
        defer { NotificationCenter.default.removeObserver(observer) }
        let width = window.frame.width
        let start = Usage.now()
        _ = controller.navigate(step)
        window.displayIfNeeded()
        CATransaction.flush()
        let firstFrame = Usage.now()
        wait(0.32)
        let end = Usage.now()
        precondition((window.frame.width > width) == (step == .right), "The panel did not animate")
        return [
            "first frame": (firstFrame - start).time,
            "cpu per frame": (end - firstFrame).cpu / Double(max(1, frames.count - 1)),
            "longest frame": zip(frames, frames.dropFirst()).map { $1 - $0 }.max() ?? 0,
            "instructions": (end - start).instructions,
            "cycles": (end - start).cycles,
        ]
    }

    /// Reports milliseconds of CPU time per second, for 60 operations a second.
    private func measureWindowServer(_ load: String) {
        let scenario = "server/\(load)"
        guard only.isEmpty || only.contains(scenario) else { return }
        show(
            Panel(
                kind: load == "scroll" ? .paged : .expandable, count: 200,
                animationDuration: load == "animate" ? 0.2 : 0))
        if load == "move" { _ = controller.navigate(.right) }
        wait(0.4)
        let clipView = scrollView.contentView
        let seconds = 2.0
        guard let serverStart = try? windowServerTime() else { return }
        let start = Usage.now()
        for index in 0..<Int(seconds * 60) {
            autoreleasepool {
                switch load {
                case "move": _ = controller.navigate(index % 2 == 0 ? .down : .up)
                case "scroll": clipView.scroll(to: NSPoint(x: 0, y: CGFloat(index + 1) * 6))
                case "animate" where index % 24 == 0:
                    _ = controller.navigate(index % 48 == 0 ? .right : .left)
                default: break
                }
                window.displayIfNeeded()
                CATransaction.flush()
                let next = start.time + Double(index + 1) / 60 * 1_000_000
                wait(max(0.001, (next - Usage.now().time) / 1_000_000))
            }
        }
        let used = Usage.now() - start
        guard let serverEnd = try? windowServerTime() else { return }
        report(
            scenario,
            [
                "window server": (serverEnd - serverStart) / seconds,
                "app": used.cpu / 1000 / seconds,
            ])
        controller.hide()
    }

    /// Reports what the first panel of a process adds, so every panel needs a process of its own.
    private func measureMemory(_ panel: Panel) {
        let start = Usage.now()
        show(panel)
        wait(0.3)
        let shown = Usage.now() - start
        _ = controller.navigate(panel.kind == .expandable ? .right : .end)
        wait(0.3)
        let used = Usage.now() - start
        report(
            "memory/\(panel.kind)/\(panel.count)",
            ["memory shown": shown.memory, "memory used": used.memory])
        controller.hide()
    }

    // MARK: - Helpers

    private var scrollView: NSScrollView {
        func find(in view: NSView) -> NSScrollView? {
            view as? NSScrollView ?? view.subviews.lazy.compactMap(find).first
        }
        return find(in: window.contentView!)!
    }

    private func name(of panel: Panel) -> String {
        "\(pace)/\(panel.kind)/\(panel.count)/\(panel.position)"
    }

    /// The first panels pay for loading fonts, materials, and the window server connection.
    private func warmUp() {
        for kind in Panel.Kind.allCases + Panel.Kind.allCases + Panel.Kind.allCases {
            show(Panel(kind: kind, count: 30))
            wait(0.02)
        }
    }

    private func show(_ panel: Panel, seed: Int = 0) {
        host.update(panel, seed: seed)
        window.displayIfNeeded()
        CATransaction.flush()
    }

    private func click(at location: NSPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: 1)
            window.sendEvent(event!)
        }
    }

    private func moved(from last: inout UInt) -> Bool {
        defer { last = selection }
        return selection != last
    }

    private func wait(_ seconds: Double) {
        RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
    }
}
