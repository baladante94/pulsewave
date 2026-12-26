import Foundation

/// Holds frames back until their sound is heard.
struct FrameDelay<Frame> {
    private var waiting: [(due: TimeInterval, frame: Frame)] = []

    mutating func add(_ frame: Frame, due: TimeInterval) {
        waiting.append((due, frame))
    }

    /// Everything whose time has come, oldest first. A shortened delay never lets a new frame overtake an old one.
    mutating func take(at now: TimeInterval) -> [Frame] {
        let ready = waiting.lastIndex { $0.due <= now }.map { $0 + 1 } ?? 0
        defer { waiting.removeFirst(ready) }
        return waiting.prefix(ready).map(\.frame)
    }
}
