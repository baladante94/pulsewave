import CoreGraphics
import Foundation

/// The song on air, for the looks that draw it. Written and read on the main thread only.
enum TrackFeed {
    nonisolated(unsafe) static var title = ""
    nonisolated(unsafe) static var artist = ""
    nonisolated(unsafe) static var cover: CGImage?
    nonisolated(unsafe) static var duration: Double = 0
    nonisolated(unsafe) static var clock = PlaybackClock()

    static var progress: Double {
        duration > 0 ? min(1, max(0, clock.time() / duration)) : 0
    }
}
