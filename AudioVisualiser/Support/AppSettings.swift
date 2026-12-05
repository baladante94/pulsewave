import Combine
import Foundation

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
    @Published var borderOnAllScreens = flag("screenBorderAllScreens", default: true) {
        didSet { save(borderOnAllScreens, "screenBorderAllScreens") }
    }
    @Published var borderFadesWhenQuiet = flag("screenBorderFadesWhenQuiet", default: true) {
        didSet { save(borderFadesWhenQuiet, "screenBorderFadesWhenQuiet") }
    }
    @Published var stepsAsideForFullScreen = flag("stepAsideForFullScreen", default: true) {
        didSet { save(stepsAsideForFullScreen, "stepAsideForFullScreen") }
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

    private static func stored(_ key: String) -> String? { UserDefaults.standard.string(forKey: key) }
    private static func flag(_ key: String, default value: Bool) -> Bool {
        (UserDefaults.standard.object(forKey: key) as? Bool) ?? value
    }
    private func save(_ value: Any, _ key: String) { UserDefaults.standard.set(value, forKey: key) }
}
