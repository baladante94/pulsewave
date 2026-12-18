import AppKit
import Carbon.HIToolbox
import Foundation

/// Reads "now playing" title/artist for Music.app and Spotify via AppleScript (both are
/// officially scriptable), falling back to the frontmost browser's active tab title for
/// things like a YouTube video -- there's no public API that exposes a browser tab's media
/// session. Playback is controlled by simulating the hardware media keys, which macOS routes
/// to whatever app currently owns the system's Now Playing session, so it works regardless of
/// which of the above is actually playing.
///
/// Note: direct access to the system-wide Now Playing info via the private MediaRemote
/// framework was tried first and rejected by mediaremoted with "Operation not permitted" --
/// confirmed via Console, not a bug in this app. Apple restricts that API to first-party/
/// entitled apps on this OS version, so this AppleScript + media-key approach is the fix.
@MainActor
final class NowPlayingManager: ObservableObject {
    @Published private(set) var title: String?
    @Published private(set) var artist: String?
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: NSImage?
    /// A player that is open but has stopped answering, which only reopening it cures.
    @Published private(set) var stalledPlayer: String?
    @Published private(set) var lyricsQuery: LyricsQuery?
    private(set) var clock = PlaybackClock()
    /// Dominant colours of the current cover; empty when the player doesn't offer artwork.
    private(set) var artworkColors: [SIMD3<Double>] = []
    private var artworkTrack = ""
    private var artworkAttempts = 0

    private var refreshTimer: Timer?

    private nonisolated static let musicBundleID = "com.apple.Music"
    private nonisolated static let spotifyBundleID = "com.spotify.client"
    private nonisolated static let browsers: [(name: String, bundleID: String, script: String)] = [
        ("Safari", "com.apple.Safari", "get name of current tab of front window"),
        ("Google Chrome", "com.google.Chrome", "get title of active tab of front window"),
        ("Microsoft Edge", "com.microsoft.edgemac", "get title of active tab of front window")
    ]

    init() {
        refresh()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        // Both players announce track changes and seeks, so lyrics needn't wait for the timer.
        for name in ["com.apple.Music.playerInfo", "com.spotify.client.PlaybackStateChanged"] {
            DistributedNotificationCenter.default().addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    // AppleScript blocks until the target app (or a pending permission prompt) answers,
    // so it only ever runs on this queue, never on the main thread.
    private static let scriptQueue = DispatchQueue(label: "nowplaying.applescript", qos: .utility)
    private var isRefreshing = false

    private struct Track: Sendable {
        var title: String?
        var artist: String?
        var isPlaying = false
        var app: String?
        var stalled: String?
        var duration: Double = 0
        var clock = PlaybackClock()

        var key: String { "\(title ?? "")|\(artist ?? "")" }
    }

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        let running = runningBundleIDs()
        Self.scriptQueue.async {
            let track = Self.readTrack(running: running)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.isRefreshing = false
                self.stalledPlayer = track.stalled
                self.title = track.title
                self.artist = track.artist
                self.isPlaying = track.isPlaying
                // A position that couldn't be read keeps the running clock, so the lyrics don't jump to the start.
                let missedPosition = track.app != nil && track.clock.readAt == 0 && track.title == TrackFeed.title
                if !missedPosition { self.clock = track.clock }
                TrackFeed.title = track.title ?? ""
                TrackFeed.artist = track.artist ?? ""
                TrackFeed.clock = self.clock
                TrackFeed.duration = track.duration
                let query = track.app == nil ? nil : track.title.map {
                    LyricsQuery(title: $0, artist: track.artist ?? "", duration: track.duration)
                }
                if query != self.lyricsQuery { self.lyricsQuery = query }
                self.updateArtwork(for: track)
            }
        }
    }

    private nonisolated static func readTrack(running: Set<String>) -> Track {
        for (bundleID, app) in [(musicBundleID, "Music"), (spotifyBundleID, "Spotify")] where running.contains(bundleID) {
            let (answer, failure) = executeReporting("tell application \"\(app)\" to get player state as string")
            if failure == errAETimeout { return Track(stalled: app) }
            guard let state = answer?.stringValue,
                  state == "playing" || state == "paused",
                  let name = runAppleScript("tell application \"\(app)\" to get name of current track"), !name.isEmpty
            else { continue }
            let artist = runAppleScript("tell application \"\(app)\" to get artist of current track")
            var track = Track(title: name, artist: artist, isPlaying: state == "playing", app: app)
            let length = execute("tell application \"\(app)\" to get duration of current track")?.doubleValue ?? 0
            // Spotify reports milliseconds, Music seconds.
            track.duration = app == "Spotify" ? length / 1000 : length
            let asked = ProcessInfo.processInfo.systemUptime
            if let position = execute("tell application \"\(app)\" to get player position")?.doubleValue {
                let read = (asked + ProcessInfo.processInfo.systemUptime) / 2
                track.clock = PlaybackClock(position: position, readAt: read, isRunning: track.isPlaying)
            }
            return track
        }

        for browser in browsers where running.contains(browser.bundleID) {
            guard let tabTitle = runAppleScript("tell application \"\(browser.name)\" to \(browser.script)"), !tabTitle.isEmpty else { continue }
            return Track(title: tabTitle.replacingOccurrences(of: " - YouTube", with: ""), isPlaying: true)
        }

        return Track()
    }

    private func updateArtwork(for track: Track) {
        if track.key != artworkTrack {
            artworkTrack = track.key
            artworkAttempts = 0
            artworkColors = []
            artwork = nil
            TrackFeed.cover = nil
        }
        // Streamed covers can arrive a few seconds after the track starts.
        guard artworkColors.isEmpty, artworkAttempts < 5, let app = track.app else { return }
        artworkAttempts += 1
        let key = track.key
        Self.scriptQueue.async {
            guard let data = Self.readArtwork(app: app) else { return }
            let colors = ArtworkPalette.colors(from: data)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.artworkTrack == key else { return }
                self.artworkColors = colors
                self.artwork = NSImage(data: data)
                TrackFeed.cover = self.artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
        }
    }

    private nonisolated static func readArtwork(app: String) -> Data? {
        if app == "Spotify" {
            guard let link = runAppleScript("tell application \"Spotify\" to get artwork url of current track"),
                  let url = URL(string: link), url.scheme == "https" else { return nil }
            return try? Data(contentsOf: url)
        }
        return execute("tell application \"Music\" to get raw data of artwork 1 of current track")?.data
    }

    func togglePlayPause() { control("playpause", key: NX_KEYTYPE_PLAY) }
    func nextTrack() { control("next track", key: NX_KEYTYPE_NEXT) }
    // Music's "previous track" only restarts a shuffled song; "back track" behaves like its own button.
    func previousTrack() { control("previous track", inMusic: "back track", key: NX_KEYTYPE_PREVIOUS) }

    func seek(to seconds: Double) {
        // Moved at once so the bar and lyrics don't snap back while the player catches up.
        clock = PlaybackClock(position: seconds, readAt: ProcessInfo.processInfo.systemUptime, isRunning: isPlaying)
        TrackFeed.clock = clock
        onPlayer { app in
            _ = Self.runAppleScript("tell application \"\(app)\" to set player position to \(Int(seconds.rounded()))")
            DispatchQueue.main.async { [weak self] in self?.refresh() }
        }
    }

    /// The player's own volume from 0 to 100; never answers when neither Music nor Spotify is in use.
    func readVolume(_ answer: @escaping @MainActor @Sendable (Double) -> Void) {
        onPlayer { app in
            guard let volume = Self.execute("tell application \"\(app)\" to get sound volume")?.doubleValue else { return }
            DispatchQueue.main.async { answer(volume) }
        }
    }

    func setVolume(_ volume: Double) {
        onPlayer { app in
            _ = Self.runAppleScript("tell application \"\(app)\" to set sound volume to \(Int(volume.rounded()))")
        }
    }

    private func control(_ command: String, inMusic: String? = nil, key: Int32) {
        onPlayer(otherwise: { sendMediaKey(key) }) { app in
            _ = Self.runAppleScript("tell application \"\(app)\" to \(app == "Music" ? inMusic ?? command : command)")
            DispatchQueue.main.async { [weak self] in self?.refresh() }
        }
    }

    /// Runs on the script queue against whichever of Music or Spotify has a track loaded.
    private func onPlayer(otherwise: (@MainActor @Sendable () -> Void)? = nil, _ work: @escaping @Sendable (String) -> Void) {
        let running = runningBundleIDs()
        Self.scriptQueue.async {
            for (bundleID, app) in [(Self.musicBundleID, "Music"), (Self.spotifyBundleID, "Spotify")] where running.contains(bundleID) {
                let state = Self.runAppleScript("tell application \"\(app)\" to get player state as string")
                guard state == "playing" || state == "paused" else { continue }
                work(app)
                return
            }
            if let otherwise { DispatchQueue.main.async { otherwise() } }
        }
    }

    private func runningBundleIDs() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    private nonisolated static func runAppleScript(_ source: String) -> String? {
        execute(source)?.stringValue
    }

    private nonisolated static func execute(_ source: String) -> NSAppleEventDescriptor? {
        executeReporting(source).result
    }

    private nonisolated static func executeReporting(_ source: String) -> (result: NSAppleEventDescriptor?, failure: Int) {
        var error: NSDictionary?
        guard let script = NSAppleScript(source: "with timeout of 5 seconds\n\(source)\nend timeout") else { return (nil, 0) }
        let result = script.executeAndReturnError(&error)
        guard let error else { return (result, 0) }
        return (nil, error[NSAppleScript.errorNumber] as? Int ?? 0)
    }
}

struct PlaybackClock: Sendable {
    var position: Double = 0
    var readAt: TimeInterval = 0
    var isRunning = false

    func time() -> Double {
        isRunning ? position + ProcessInfo.processInfo.systemUptime - readAt : position
    }
}

// Standard NX_KEYTYPE_* media key codes, used system-wide by every "now playing" style utility
// to simulate hardware media key presses.
private let NX_KEYTYPE_PLAY: Int32 = 16
private let NX_KEYTYPE_NEXT: Int32 = 17
private let NX_KEYTYPE_PREVIOUS: Int32 = 18

private func sendMediaKey(_ key: Int32) {
    sendMediaKeyEvent(key, down: true)
    sendMediaKeyEvent(key, down: false)
}

private func sendMediaKeyEvent(_ key: Int32, down: Bool) {
    let flags = down ? 0xa00 : 0xb00
    let data1 = Int((Int(key) << 16) | (flags << 8))
    guard let event = NSEvent.otherEvent(
        with: .systemDefined,
        location: .zero,
        modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(flags)),
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        subtype: 8,
        data1: data1,
        data2: -1
    ), let cgEvent = event.cgEvent else { return }
    cgEvent.post(tap: .cghidEventTap)
}
