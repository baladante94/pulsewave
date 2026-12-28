import Foundation

/// Frame time that glides to a stop when the music does, so a look comes to rest instead of freezing mid-move.
struct RestingClock {
    private var last: TimeInterval?
    private var pace = 1.0

    mutating func step(to now: TimeInterval, isResting: Bool) -> Double {
        let dt = min(0.1, max(0, now - (last ?? now)))
        last = now
        pace += ((isResting ? 0 : 1) - pace) * (1 - exp(-dt / (isResting ? 0.6 : 0.15)))
        if isResting && pace < 0.01 { pace = 0 }
        return dt * pace
    }
}
