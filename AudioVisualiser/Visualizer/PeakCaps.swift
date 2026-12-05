import Foundation

/// The little dash of an old hi-fi analyser: a bar throws it up, it hangs a moment, then drops back.
final class PeakCaps {
    private(set) var levels: [Double] = []
    private var speeds: [Double] = []
    private var held: [Double] = []
    private var lastTime: TimeInterval?

    private let hang = 0.35
    private let gravity = 1.7

    func advance(to bars: [Float]) -> [Double] {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(0.1, max(0, now - (lastTime ?? now)))
        lastTime = now
        if levels.count != bars.count {
            levels = bars.map(Double.init)
            speeds = Array(repeating: 0, count: bars.count)
            held = speeds
        }
        for i in bars.indices {
            let bar = Double(bars[i])
            if bar >= levels[i] {
                levels[i] = bar
                speeds[i] = 0
                held[i] = hang
            } else if held[i] > 0 {
                held[i] -= dt
            } else {
                speeds[i] += gravity * dt
                levels[i] = max(bar, levels[i] - speeds[i] * dt)
            }
        }
        return levels
    }
}
