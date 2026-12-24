import simd

/// Colours made for Shifting Palace: lanterns, haze, the rarer second windows, and the pale light below.
enum PalacePalette: String, CaseIterable, Identifiable {
    case everChanging, jade, moonlight, plum, reef, aurora, rose, dusk, ink, matchApp

    static let key = "palaceColors"
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .everChanging: return "Ever-Changing"
        case .jade: return "Jade & Gold"
        case .moonlight: return "Moonlight"
        case .plum: return "Plum Blossom"
        case .reef: return "Coral Reef"
        case .aurora: return "Aurora"
        case .rose: return "Wine & Rose"
        case .dusk: return "Violet Dusk"
        case .ink: return "Ink & Paper"
        case .matchApp: return "Match App Colors"
        }
    }

    /// The palettes Ever-Changing walks through, one for each new direction.
    static let journey: [PalacePalette] = [.jade, .moonlight, .plum, .reef, .aurora, .rose, .dusk, .ink]

    var colors: [SIMD4<Float>]? {
        switch self {
        case .everChanging, .matchApp: return nil
        case .jade: return [SIMD4(1, 0.50, 0.16, 1), SIMD4(0.07, 0.36, 0.27, 1), SIMD4(0.20, 0.62, 0.44, 1), SIMD4(0.72, 0.86, 0.62, 1)]
        case .moonlight: return [SIMD4(0.36, 0.60, 1, 1), SIMD4(0.03, 0.13, 0.70, 1), SIMD4(1, 0.80, 0.52, 1), SIMD4(0.55, 0.76, 1, 1)]
        case .plum: return [SIMD4(1, 0.36, 0.58, 1), SIMD4(0.26, 0.06, 0.42, 1), SIMD4(0.55, 0.20, 1, 1), SIMD4(1, 0.74, 0.88, 1)]
        case .reef: return [SIMD4(1, 0.34, 0.22, 1), SIMD4(0.02, 0.30, 0.38, 1), SIMD4(0.04, 0.70, 0.74, 1), SIMD4(1, 0.80, 0.66, 1)]
        case .aurora: return [SIMD4(0.32, 1, 0.58, 1), SIMD4(0.03, 0.18, 0.36, 1), SIMD4(0.50, 0.22, 1, 1), SIMD4(0.62, 1, 0.94, 1)]
        case .rose: return [SIMD4(1, 0.72, 0.62, 1), SIMD4(0.36, 0.03, 0.12, 1), SIMD4(1, 0.10, 0.32, 1), SIMD4(1, 0.82, 0.80, 1)]
        case .dusk: return [SIMD4(1, 0.56, 0.24, 1), SIMD4(0.20, 0.09, 0.48, 1), SIMD4(0.38, 0.26, 1, 1), SIMD4(1, 0.72, 0.60, 1)]
        case .ink: return [SIMD4(1, 0.95, 0.86, 1), SIMD4(0.12, 0.12, 0.135, 1), SIMD4(0.55, 0.57, 0.62, 1), SIMD4(1, 0.98, 0.94, 1)]
        }
    }
}
