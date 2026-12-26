import AppKit
import Combine

enum DisplayRole: String, CaseIterable, Identifiable {
    case free, visualizer, lyrics

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .free: return "Free"
        case .visualizer: return "Visualizer"
        case .lyrics: return "Lyrics"
        }
    }
}

extension NSScreen {
    /// Stays the same for a monitor across unplugging and restarts, unlike its display number.
    var displayKey: String {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue(),
              let text = CFUUIDCreateString(nil, uuid)
        else { return localizedName }
        return text as String
    }
}

enum LyricStyle: String, CaseIterable, Identifiable {
    case burst, spotlight, marquee, splitFlap, orbit, typewriter, waveRider

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .burst: return "Burst"
        case .spotlight: return "Spotlight Focus"
        case .marquee: return "Cinema Marquee"
        case .splitFlap: return "Departure Board"
        case .orbit: return "Word Orbit"
        case .typewriter: return "Typewriter"
        case .waveRider: return "Wave Rider"
        }
    }
}

enum DiscCorner: String, CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .topLeft: return "Top left"
        case .topRight: return "Top right"
        case .bottomLeft: return "Bottom left"
        case .bottomRight: return "Bottom right"
        }
    }
}

enum MenuBarStyle: String, CaseIterable, Identifiable {
    case bars, peakBars

    var id: String { rawValue }
    var displayName: String { self == .bars ? "Spectrum Bars" : "Peak Bars" }
}

/// Choices that change rarely, kept apart from the view model so their controls don't redraw with the audio.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var lyricStyle = LyricStyle(rawValue: stored("lyricStyle") ?? "") ?? .burst {
        didSet { save(lyricStyle.rawValue, "lyricStyle") }
    }
    @Published var menuBarStyle = MenuBarStyle(rawValue: stored("menuBarStyle") ?? "") ?? .bars {
        didSet { save(menuBarStyle.rawValue, "menuBarStyle") }
    }
    @Published var shufflesPerSong = UserDefaults.standard.bool(forKey: "shufflePerSong") {
        didSet { save(shufflesPerSong, "shufflePerSong") }
    }
    @Published var borderBrightness = (UserDefaults.standard.object(forKey: "screenBorderBrightness") as? Double) ?? 1 {
        didSet { save(borderBrightness, "screenBorderBrightness") }
    }
    @Published var borderHiddenDisplays = initialBorderHiddenDisplays() {
        didSet { save(borderHiddenDisplays.sorted(), "screenBorderHiddenDisplays") }
    }
    @Published var displayRoles = dictionary("displayRoles") {
        didSet { save(displayRoles, "displayRoles") }
    }
    /// A visualizer id per display; a missing entry follows the main window.
    @Published var displayLooks = dictionary("displayLooks") {
        didSet { save(displayLooks, "displayLooks") }
    }
    /// Never saved, so a restart can't cover a screen by surprise.
    @Published var isShowRunning = false
    @Published var borderFadesWhenQuiet = flag("screenBorderFadesWhenQuiet", default: true) {
        didSet { save(borderFadesWhenQuiet, "screenBorderFadesWhenQuiet") }
    }
    @Published var borderShowsOverFullScreen = flag("screenBorderOverFullScreen", default: true) {
        didSet { save(borderShowsOverFullScreen, "screenBorderOverFullScreen") }
    }
    @Published var discStepsAsideForFullScreen = flag("stepAsideForFullScreen", default: true) {
        didSet { save(discStepsAsideForFullScreen, "stepAsideForFullScreen") }
    }
    @Published var isDiscEnabled = UserDefaults.standard.bool(forKey: "miniDiscEnabled") {
        didSet { save(isDiscEnabled, "miniDiscEnabled") }
    }
    @Published var discCorner = DiscCorner(rawValue: stored("miniDiscCorner") ?? "") ?? .bottomRight {
        didSet { save(discCorner.rawValue, "miniDiscCorner") }
    }
    @Published var usesGlobalShortcuts = flag("globalShortcuts", default: true) {
        didSet { save(usesGlobalShortcuts, "globalShortcuts") }
    }

    func role(of display: String) -> DisplayRole { DisplayRole(rawValue: displayRoles[display] ?? "") ?? .free }

    var hasAssignedDisplay: Bool { NSScreen.screens.contains { role(of: $0.displayKey) != .free } }

    private static func dictionary(_ key: String) -> [String: String] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    /// Carries over the old "main screen only" choice.
    private static func initialBorderHiddenDisplays() -> Set<String> {
        if let saved = UserDefaults.standard.stringArray(forKey: "screenBorderHiddenDisplays") { return Set(saved) }
        guard !flag("screenBorderAllScreens", default: true) else { return [] }
        return Set(NSScreen.screens.dropFirst().map(\.displayKey))
    }

    private static func stored(_ key: String) -> String? { UserDefaults.standard.string(forKey: key) }
    private static func flag(_ key: String, default value: Bool) -> Bool {
        (UserDefaults.standard.object(forKey: key) as? Bool) ?? value
    }
    private func save(_ value: Any, _ key: String) { UserDefaults.standard.set(value, forKey: key) }
}
