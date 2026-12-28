import SwiftUI

enum BorderEdge: CaseIterable {
    case top, right, bottom, left
}

/// Shared by all edges so the ribbon flows continuously around the corners.
final class BorderMotion {
    static let stopCount = 6

    private(set) var travel: Double = 0
    private(set) var snap: Double = 0
    private(set) var beatCount = 0
    private(set) var colors = [SIMD3<Double>](repeating: SIMD3(1, 1, 1), count: BorderMotion.stopCount)
    private var surge: Double = 0
    /// Fades the whole border away once the music has stopped for a moment.
    private(set) var presence: Double = 1
    private var quietFor: Double = 0
    private var lastBeat: Float = 0
    private var lastSnare: Float = 0
    private var clock = RestingClock()
    private var lastTime: TimeInterval?

    func advance(state: AnalysisResult, palette: [SIMD3<Double>], fadesWhenQuiet: Bool, now: TimeInterval) {
        let dt = min(0.1, max(0, now - (lastTime ?? now)))
        lastTime = now
        let drift = clock.step(to: now, isResting: state.isResting)

        let isQuiet = (state.spectrumBands.max() ?? 0) < 0.03
        quietFor = isQuiet ? quietFor + dt : 0
        let target: Double = fadesWhenQuiet && quietFor > 1.5 ? 0 : 1
        presence += (target - presence) * min(1, dt * (target > presence ? 8 : 1.6))

        if state.beatPulse > lastBeat + 0.15 {
            surge = Double(state.beatPulse)
            beatCount += 1
        }
        if state.snarePulse > lastSnare + 0.15 { snap = 1 }
        lastBeat = state.beatPulse
        lastSnare = state.snarePulse

        surge *= exp(-dt * 5)
        snap *= exp(-dt * 8)
        travel += drift * (0.025 + Double(state.bass) * 0.06 + surge * 0.3)

        // Cross-fade so a track change melts into the new cover's colours.
        let blend = min(1, dt * 2.5)
        for i in colors.indices where !palette.isEmpty {
            colors[i] += (palette[i % palette.count] - colors[i]) * blend
        }
    }
}

struct BorderEdgeView: View {
    static let maxGrowth: CGFloat = 6

    @ObservedObject var viewModel: VisualizerViewModel
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var power = PowerSource.shared
    let nowPlaying: NowPlayingManager
    let motion: BorderMotion
    let outline: BorderOutline
    let edge: BorderEdge
    /// This panel's area of the screen, in top-left coordinates.
    let area: CGRect
    let base: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: power.isOnBattery ? 1.0 / 20.0 : 1.0 / 30.0, paused: viewModel.isAsleep)) { timeline in
            Canvas { context, _ in
                motion.advance(state: viewModel.smoothedResult, palette: palette(), fadesWhenQuiet: settings.borderFadesWhenQuiet, now: timeline.date.timeIntervalSinceReferenceDate)
                context.opacity = settings.borderBrightness * motion.presence
                if context.opacity > 0.01 { draw(context: &context) }
            }
        }
        .ignoresSafeArea()
    }

    private func palette() -> [SIMD3<Double>] {
        if viewModel.borderColors == VisualizerViewModel.albumColors, !nowPlaying.artworkColors.isEmpty { return nowPlaying.artworkColors }
        let theme = ColorTheme(rawValue: viewModel.borderColors) ?? viewModel.colorTheme
        return (0..<BorderMotion.stopCount).map { index in
            let color = NSColor(theme == .mono ? .white : theme.color(forIndex: index, count: BorderMotion.stopCount))
                .usingColorSpace(.sRGB) ?? .white
            return SIMD3(color.redComponent, color.greenComponent, color.blueComponent)
        }
    }

    struct Sample {
        let point: BorderOutline.Point
        let depth: CGFloat
        let color: SIMD3<Double>
        let brightness: Double
        let value: Double
        let comet: Double

        func with(depth: CGFloat? = nil, brightness: Double? = nil) -> Sample {
            Sample(point: point, depth: depth ?? self.depth, color: color, brightness: brightness ?? self.brightness, value: value, comet: comet)
        }
    }

    /// The stretch of outline that shows in this panel, in clockwise order even across the start point.
    private func visiblePoints() -> [BorderOutline.Point] {
        let reach = area.insetBy(dx: -24, dy: -24)
        let all = outline.points
        let inside = all.map { point in
            guard reach.contains(point.position) else { return false }
            switch edge {
            case .top, .bottom: return true
            case .left: return point.position.x < area.midX
            case .right: return point.position.x > area.midX
            }
        }
        guard let first = all.indices.first(where: { inside[$0] && !inside[($0 + all.count - 1) % all.count] }) else { return [] }
        return (0..<all.count).lazy.map { (first + $0) % all.count }.prefix { inside[$0] }.map { all[$0] }
    }

    private func draw(context: inout GraphicsContext) {
        let state = viewModel.smoothedResult
        guard state.spectrumBands.count > 1 else { return }

        let samples = visiblePoints().map { sample(at: $0, state: state) }
        guard samples.count > 1 else { return }
        context.translateBy(x: -area.minX, y: -area.minY)
        draw(viewModel.borderStyle, samples: samples, state: state, context: &context)
    }

    private func sample(at point: BorderOutline.Point, state: AnalysisResult) -> Sample {
        let perimeter = Double(outline.length)
        let u = Double(point.distance) / perimeter
        let bands = state.spectrumBands
        let travel = motion.travel
        let pulse = Double(state.beatPulse)

        let position = triangle((u - travel) * 4) * Double(bands.count - 1)
        let low = Int(position), high = min(bands.count - 1, low + 1)
        let t = position - Double(low)
        let ease = t * t * (3 - 2 * t)
        func blurred(_ i: Int) -> Double {
            Double(bands[max(0, i - 1)] + bands[i] * 2 + bands[min(bands.count - 1, i + 1)]) / 4
        }
        let value = blurred(low) * (1 - ease) + blurred(high) * ease

        // Three comets chasing each other clockwise: a soft nose and a long tail.
        let offset = (fraction((u - travel * 2.5) * 3 + 0.5) - 0.5) / 3 * perimeter
        let comet = offset <= 0 ? exp(offset / 280) : exp(-(offset / 60) * (offset / 60))

        let ripple = (0.5 + 0.5 * sin(2 * .pi * (u * 23 - travel * 9))) * (0.3 + value)
        let growth = 0.4 + value * 0.45 + comet * (0.55 + pulse * 1.1) + pulse * 0.5 + ripple * 0.18

        let stop = fraction(u - travel * 1.5) * Double(BorderMotion.stopCount)
        let first = Int(stop) % BorderMotion.stopCount
        var color = motion.colors[first]
        color += (motion.colors[(first + 1) % BorderMotion.stopCount] - color) * (stop - stop.rounded(.down))
        color += (SIMD3(1, 1, 1) - color) * min(1, comet * comet * (0.2 + motion.snap * 0.8))

        return Sample(point: point, depth: base * CGFloat(growth), color: color,
                      brightness: min(1, 0.5 + value * 0.3 + comet * 0.6 + pulse * 0.35),
                      value: value, comet: comet)
    }

    private func fraction(_ x: Double) -> Double { x - x.rounded(.down) }
    private func triangle(_ x: Double) -> Double { abs(fraction(x) * 2 - 1) }
}
