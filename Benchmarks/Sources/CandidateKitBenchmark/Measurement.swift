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

import Darwin
import Foundation

/// What the process has used so far. Subtract two readings to get the cost of the work in between.
struct Usage {
    /// Microseconds.
    var time: Double
    /// Microseconds on this thread, which leaves out waiting.
    var cpu: Double
    /// Thousands. A busy or slow processor changes the times, but hardly changes these two.
    var instructions: Double
    var cycles: Double
    /// Megabytes.
    var memory: Double

    static func now() -> Usage {
        var info = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return Usage(
            time: microseconds(CLOCK_UPTIME_RAW),
            cpu: microseconds(CLOCK_THREAD_CPUTIME_ID),
            instructions: Double(info.ri_instructions) / 1000,
            cycles: Double(info.ri_cycles) / 1000,
            memory: Double(info.ri_phys_footprint) / 1_048_576)
    }

    static func - (after: Usage, before: Usage) -> Usage {
        Usage(
            time: after.time - before.time,
            cpu: after.cpu - before.cpu,
            instructions: after.instructions - before.instructions,
            cycles: after.cycles - before.cycles,
            memory: after.memory - before.memory)
    }

    private static func microseconds(_ clock: clockid_t) -> Double {
        Double(clock_gettime_nsec_np(clock)) / 1000
    }
}

/// CPU time in milliseconds that the window server has used, which includes drawing other apps.
func windowServerTime() throws -> Double {
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/ps")
    process.arguments = ["-axo", "time=,comm="]
    process.standardOutput = output
    try process.run()
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    guard let line = text.split(separator: "\n").first(where: { $0.hasSuffix("/WindowServer") }),
        let time = line.split(separator: " ").first
    else { throw CocoaError(.featureUnsupported) }
    return time.split(separator: ":").reduce(0) { $0 * 60 + (Double($1) ?? 0) } * 1000
}

func quantile(_ values: [Double], _ share: Double) -> Double {
    let sorted = values.sorted()
    return sorted[min(sorted.count - 1, Int(Double(sorted.count) * share))]
}

/// Prints one scenario as a line of JSON for compare.py.
func report(_ scenario: String, _ metrics: [String: Double]) {
    let data = try? JSONSerialization.data(
        withJSONObject: ["scenario": scenario, "metrics": metrics], options: .sortedKeys)
    print(String(decoding: data ?? Data(), as: UTF8.self))
}
