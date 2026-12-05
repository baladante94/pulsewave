import SwiftUI

/// A festival night over water: every kick lets a lantern go, and the skyline of flames follows the song.
final class LanternRenderer: VisualizerRenderer {
    let id = "lanterns"
    let displayName = "Lantern Night"

    private struct Lantern {
        var x: Double
        var y: Double
        var size: Double
        var speed: Double
        var sway: Double
        var tint: Int
    }

    private var lanterns: [Lantern] = []
    private var lastPulse: Float = 0
    private var lastTime: TimeInterval?
    private var released = 0

    func draw(context: inout GraphicsContext, size: CGSize, state: AnalysisResult, theme: ColorTheme) {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(0.1, now - (lastTime ?? now))
        lastTime = now
        let bands = state.spectrumBands
        guard !bands.isEmpty else { return }
        let water = size.height * 0.78

        if state.beatPulse > lastPulse + 0.15 {
            for _ in 0..<(state.beatPulse > 0.85 ? 3 : 1) {
                released += 1
                lanterns.append(Lantern(
                    x: random(released, 1), y: 1, size: 0.55 + random(released, 2) * 0.75,
                    speed: 0.07 + random(released, 3) * 0.08, sway: random(released, 4) * 6.28, tint: released % 5))
            }
        }
        lastPulse = state.beatPulse
        for i in lanterns.indices {
            lanterns[i].y -= lanterns[i].speed * dt * (1 + Double(state.bass))
        }
        lanterns.removeAll { $0.y < -0.15 }
        if lanterns.count > 70 { lanterns.removeFirst(lanterns.count - 70) }

        for star in 0..<90 {
            let flicker = 0.25 + 0.55 * abs(sin(state.phase * 0.8 + Double(star))) * Double(0.3 + state.treble)
            let place = CGRect(x: random(star, 5) * size.width, y: random(star, 6) * water * 0.9, width: 1.8, height: 1.8)
            context.fill(Path(ellipseIn: place), with: .color(.white.opacity(min(0.85, flicker))))
        }

        for lantern in lanterns.sorted(by: { $0.size < $1.size }) {
            let width = size.height * 0.052 * lantern.size
            let x = lantern.x * size.width + sin(lantern.sway + lantern.y * 9) * width * 0.8
            let y = lantern.y * water
            let color = theme.color(forIndex: lantern.tint, count: 5)
            let fade = min(1, max(0, (lantern.y + 0.15) * 2.5))
            draw(lantern: CGPoint(x: x, y: y), width: width, color: color, opacity: fade, pulse: Double(state.beatPulse), context: &context)
            // Its reflection, broken up by the water.
            for slice in 0..<3 {
                let drop = water + (water - y) * 0.28 + Double(slice) * width * 0.45
                guard drop < size.height else { continue }
                let shake = sin(state.phase * 6 + drop * 0.09) * width * 0.25
                context.fill(Path(ellipseIn: CGRect(x: x - width * 0.45 + shake, y: drop, width: width * 0.9, height: width * 0.14)),
                             with: .color(color.opacity(fade * (0.3 - Double(slice) * 0.08))))
            }
        }

        let lamps = 56
        for i in 0..<lamps {
            let band = Int(abs(Double(i) / Double(lamps - 1) * 2 - 1) * Double(bands.count - 1))
            let value = Double(bands[band])
            let x = (Double(i) + 0.5) / Double(lamps) * size.width
            let flame = 4 + value * value * size.height * 0.14
            let rect = CGRect(x: x - 3, y: water - flame, width: 6, height: flame)
            context.fill(Path(ellipseIn: rect), with: .linearGradient(
                Gradient(colors: [theme.color(forIndex: i % 5, count: 5).opacity(0.2), theme.color(forIndex: i % 5, count: 5), .white]),
                startPoint: CGPoint(x: x, y: rect.minY), endPoint: CGPoint(x: x, y: rect.maxY)))
        }
        context.fill(Path(CGRect(x: 0, y: water, width: size.width, height: 1.5)), with: .color(.white.opacity(0.25 + Double(state.beatPulse) * 0.4)))
    }

    private func draw(lantern center: CGPoint, width: Double, color: Color, opacity: Double, pulse: Double, context: inout GraphicsContext) {
        let halo = width * (1.8 + pulse * 0.8)
        context.fill(Path(ellipseIn: CGRect(x: center.x - halo, y: center.y - halo, width: halo * 2, height: halo * 2)),
                     with: .radialGradient(Gradient(colors: [color.opacity(opacity * (0.3 + pulse * 0.25)), .clear]), center: center, startRadius: 0, endRadius: halo))
        var body = Path()
        let h = width * 1.25
        body.move(to: CGPoint(x: center.x - width * 0.36, y: center.y + h * 0.5))
        body.addCurve(to: CGPoint(x: center.x, y: center.y - h * 0.55),
                      control1: CGPoint(x: center.x - width * 0.72, y: center.y - h * 0.05),
                      control2: CGPoint(x: center.x - width * 0.45, y: center.y - h * 0.55))
        body.addCurve(to: CGPoint(x: center.x + width * 0.36, y: center.y + h * 0.5),
                      control1: CGPoint(x: center.x + width * 0.45, y: center.y - h * 0.55),
                      control2: CGPoint(x: center.x + width * 0.72, y: center.y - h * 0.05))
        body.closeSubpath()
        context.fill(body, with: .linearGradient(
            Gradient(colors: [color.opacity(opacity * 0.55), color.opacity(opacity), Color.white.opacity(opacity * 0.9)]),
            startPoint: CGPoint(x: center.x, y: center.y - h * 0.55), endPoint: CGPoint(x: center.x, y: center.y + h * 0.5)))
    }

    /// Repeatable noise, so stars stay put between frames.
    private func random(_ seed: Int, _ salt: Int) -> Double {
        let x = sin(Double(seed) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return x - x.rounded(.down)
    }
}
