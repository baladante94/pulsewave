import Foundation

enum BorderStyle: String, CaseIterable, Identifiable {
    case ribbon, comets, bars, mirrorBars, dotGrid, pulse, waveform, neon, sorcerer

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .ribbon: return "Liquid Ribbon"
        case .comets: return "Comets"
        case .bars: return "Spectrum Bars"
        case .mirrorBars: return "Mirror Bars"
        case .dotGrid: return "Dot Grid"
        case .pulse: return "Pulse Dots"
        case .waveform: return "Waveform"
        case .neon: return "Trippy Neon"
        case .sorcerer: return "Sorcerer Sparks"
        }
    }
}
