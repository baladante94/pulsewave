import SwiftUI

/// A record that plays the song: the cover is the label, the grooves carry the sound and the arm tracks progress.
final class VinylDeckRenderer: VisualizerRenderer {
    let id = "vinyl-deck"
    let displayName = "Vinyl Deck"

    private var angle: Double = 0
    private var lastTime: TimeInterval?

    func draw(context: inout GraphicsContext, size: CGSize, state: AnalysisResult, theme: ColorTheme) {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(0.1, now - (lastTime ?? now))
        lastTime = now
        let loudness = Double(state.bass + state.mid + state.treble) / 3
        if loudness > 0.01 { angle += dt * 2.1 }

        let bands = state.spectrumBands
        guard !bands.isEmpty else { return }
        let pulse = CGFloat(state.beatPulse)
        let radius = min(size.width, size.height) * 0.38 * (1 + pulse * 0.025)
        let center = CGPoint(x: size.width * 0.47, y: size.height * 0.5)

        let glow = theme.color(forIndex: 1, count: 4)
        context.fill(circle(center, radius * 1.9), with: .radialGradient(
            Gradient(colors: [glow.opacity(0.18 + Double(pulse) * 0.3), .clear]), center: center, startRadius: radius * 0.8, endRadius: radius * 1.9))
        context.fill(circle(center, radius), with: .color(Color(white: 0.05)))

        // Each groove belongs to one band: bass at the rim, treble towards the label.
        let grooves = 22
        for g in 0..<grooves {
            let band = g * (bands.count - 1) / (grooves - 1)
            let value = Double(bands[band])
            let base = radius * (0.96 - 0.55 * CGFloat(g) / CGFloat(grooves - 1))
            var path = Path()
            for step in 0...140 {
                let a = Double(step) / 140 * 2 * .pi
                let wobble = sin(a * Double(5 + g % 7) + angle * 3 + Double(g)) * value * value * Double(radius) * 0.028
                let r = base + CGFloat(wobble)
                let point = CGPoint(x: center.x + CGFloat(cos(a)) * r, y: center.y + CGFloat(sin(a)) * r)
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(theme.color(forIndex: g, count: grooves).opacity(0.12 + value * 0.8)), lineWidth: 1 + CGFloat(value) * 1.6)
        }

        // The sheen stays still while the record turns under it.
        context.fill(circle(center, radius), with: .conicGradient(
            Gradient(colors: [.clear, .white.opacity(0.13), .clear, .clear, .white.opacity(0.09), .clear, .clear]),
            center: center, angle: .radians(-0.9)))

        let label = radius * 0.38
        var spinning = context
        spinning.translateBy(x: center.x, y: center.y)
        spinning.rotate(by: .radians(angle))
        let box = CGRect(x: -label, y: -label, width: label * 2, height: label * 2)
        spinning.clip(to: Path(ellipseIn: box))
        if let cover = TrackFeed.cover {
            spinning.draw(Image(decorative: cover, scale: 1), in: box)
        } else {
            spinning.fill(Path(box), with: .linearGradient(
                Gradient(colors: [theme.color(forIndex: 0, count: 3), theme.color(forIndex: 2, count: 3)]),
                startPoint: CGPoint(x: -label, y: -label), endPoint: CGPoint(x: label, y: label)))
            spinning.fill(Path(CGRect(x: -label * 0.6, y: label * 0.45, width: label * 1.2, height: label * 0.08)), with: .color(.black.opacity(0.5)))
        }
        context.fill(circle(center, radius * 0.025), with: .color(Color(white: 0.85)))

        drawArm(context: &context, center: center, radius: radius, kick: pulse)
    }

    private func drawArm(context: inout GraphicsContext, center: CGPoint, radius: CGFloat, kick: CGFloat) {
        let pivot = CGPoint(x: center.x + radius * 1.22, y: center.y - radius * 0.86)
        let progress = CGFloat(TrackFeed.progress)
        let reach = radius * (0.93 - 0.47 * progress)
        let tip = CGPoint(x: center.x + reach * cos(0.42), y: center.y + reach * sin(0.42) - kick * 2)
        var arm = Path()
        arm.move(to: pivot)
        arm.addQuadCurve(to: tip, control: CGPoint(x: pivot.x + radius * 0.04, y: tip.y - radius * 0.12))
        context.stroke(arm, with: .color(Color(white: 0.75)), style: StrokeStyle(lineWidth: radius * 0.028, lineCap: .round))
        context.fill(circle(pivot, radius * 0.085), with: .color(Color(white: 0.3)))
        context.fill(circle(pivot, radius * 0.04), with: .color(Color(white: 0.8)))
        context.fill(circle(tip, radius * 0.035), with: .color(.white))
    }

    private func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }
}
