import SwiftUI

/// The last few seconds of the song as mountain ranges drifting into the distance.
final class RidgelineRenderer: VisualizerRenderer {
    let id = "ridgelines"
    let displayName = "Sound Mountains"

    private var history: [[Float]] = []
    private var lastPush: TimeInterval = 0
    private let depth = 34
    private let interval = 0.085

    func draw(context: inout GraphicsContext, size: CGSize, state: AnalysisResult, theme: ColorTheme) {
        let bands = state.spectrumBands
        guard bands.count > 1 else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastPush >= interval {
            lastPush = now
            history.insert(bands, at: 0)
            if history.count > depth { history.removeLast() }
        }
        let slide = CGFloat(min(1, (now - lastPush) / interval))
        let pulse = CGFloat(state.beatPulse)
        let horizon = size.height * 0.22

        let sun = CGPoint(x: size.width / 2, y: horizon)
        let sunRadius = size.height * (0.1 + pulse * 0.03)
        context.fill(Path(ellipseIn: CGRect(x: sun.x - sunRadius, y: sun.y - sunRadius, width: sunRadius * 2, height: sunRadius * 2)),
                     with: .linearGradient(Gradient(colors: [theme.color(forIndex: 0, count: 3), theme.color(forIndex: 2, count: 3)]),
                                           startPoint: CGPoint(x: sun.x, y: sun.y - sunRadius), endPoint: CGPoint(x: sun.x, y: sun.y + sunRadius)))

        // Far rows first, each one filled so it hides what lies behind it.
        for row in stride(from: history.count - 1, through: 0, by: -1) {
            let age = (CGFloat(row) + slide) / CGFloat(depth)
            let near = max(0, 1 - age)
            let ground = horizon + (size.height * 0.98 - horizon) * pow(near, 1.7)
            let width = size.width * (0.34 + 0.82 * near)
            let height = size.height * (0.06 + 0.24 * near)
            let values = history[row]

            var ridge = Path()
            let steps = 110
            for step in 0...steps {
                let u = CGFloat(step) / CGFloat(steps)
                // Bass sits in the middle and the treble runs out to both sides, so the whole range moves.
                let position = Double(abs(u - 0.5) * 2) * Double(values.count - 1)
                let low = Int(position), high = min(values.count - 1, low + 1)
                let t = Float(position - Double(low))
                let value = CGFloat(values[low] * (1 - t) + values[high] * t)
                let taper = pow(sin(.pi * u), 0.8)
                let grit = sin(u * 90 + CGFloat(row) * 1.7) * 0.05 * value
                let point = CGPoint(x: (size.width - width) / 2 + width * u, y: ground - (value * value + grit + 0.015) * height * taper)
                if step == 0 { ridge.move(to: point) } else { ridge.addLine(to: point) }
            }
            var land = ridge
            land.addLine(to: CGPoint(x: (size.width + width) / 2, y: ground + height))
            land.addLine(to: CGPoint(x: (size.width - width) / 2, y: ground + height))
            land.closeSubpath()
            context.fill(land, with: .color(.black))
            let color = theme.color(forIndex: row, count: depth)
            context.stroke(ridge, with: .color(color.opacity(0.18 * Double(near) + (row == 0 ? Double(pulse) * 0.4 : 0))), lineWidth: 7)
            context.stroke(ridge, with: .color(color.opacity(0.25 + 0.75 * Double(near))), lineWidth: 1 + near * 1.8)
        }
    }
}
