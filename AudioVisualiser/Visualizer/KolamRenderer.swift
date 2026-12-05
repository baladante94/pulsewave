import SwiftUI

/// A pulli kolam drawn live: loops weave around a diamond of dots, ring by ring, as the bands light them.
final class KolamRenderer: VisualizerRenderer {
    let id = "kolam"
    let displayName = "Kolam"

    private var beats = 0
    private var lastPulse: Float = 0
    private var pattern = 0
    private var bloom: Double = 1
    private var lastTime: TimeInterval?

    func draw(context: inout GraphicsContext, size: CGSize, state: AnalysisResult, theme: ColorTheme) {
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(0.1, now - (lastTime ?? now))
        lastTime = now
        if state.beatPulse > lastPulse + 0.15 {
            beats += 1
            if beats % 16 == 0 {
                pattern += 1
                bloom = 0
            }
        }
        lastPulse = state.beatPulse
        bloom = min(1, bloom + dt * 0.9)

        let bands = state.spectrumBands
        guard !bands.isEmpty else { return }
        let pulse = Double(state.beatPulse)
        let rings = 4
        let cell = min(size.width, size.height) / CGFloat(rings * 2 + 4) * (1 + CGFloat(pulse) * 0.035)
        var sheet = context
        sheet.translateBy(x: size.width / 2, y: size.height / 2)
        sheet.rotate(by: .radians(sin(state.phase * 0.12) * 0.08))

        for x in -rings...rings {
            for y in -rings...rings where abs(x) + abs(y) <= rings {
                let ring = abs(x) + abs(y)
                let band = min(bands.count - 1, ring * (bands.count - 1) / rings)
                let value = Double(bands[band])
                let reveal = min(1, max(0, bloom * Double(rings + 1) - Double(ring)))
                let place = CGPoint(x: CGFloat(x) * cell, y: CGFloat(y) * cell)
                let color = theme.color(forIndex: (ring + pattern) % (rings + 1), count: rings + 1)

                let dot = cell * CGFloat(0.055 + value * 0.07)
                sheet.fill(Path(ellipseIn: CGRect(x: place.x - dot, y: place.y - dot, width: dot * 2, height: dot * 2)),
                           with: .color(.white.opacity(0.55 + value * 0.45)))

                // Which way a dot is looped depends on its quadrant, so the whole figure stays four-fold symmetric.
                let family = (abs(x) * 3 + abs(y) * 3 + abs(x * y) + pattern) % 4
                let loop = loopPath(family: family, at: place, cell: cell, swell: CGFloat(value) * 0.16 + CGFloat(pulse) * 0.04)
                    .trimmedPath(from: 0, to: reveal)
                sheet.stroke(loop, with: .color(color.opacity(0.16 + value * 0.2)), style: StrokeStyle(lineWidth: cell * 0.2, lineCap: .round, lineJoin: .round))
                sheet.stroke(loop, with: .color(color.opacity(0.45 + value * 0.55)), style: StrokeStyle(lineWidth: cell * CGFloat(0.045 + value * 0.04), lineCap: .round, lineJoin: .round))
            }
        }

        drawBorder(context: &sheet, radius: cell * CGFloat(rings) + cell * 0.95, state: state, theme: theme)
    }

    /// A closed curve around one dot with four petals, pointed or round depending on the family.
    private func loopPath(family: Int, at center: CGPoint, cell: CGFloat, swell: CGFloat) -> Path {
        let turn = family % 2 == 0 ? 0 : Double.pi / 4
        let pinch: CGFloat = family < 2 ? 0.2 : 0.34
        var path = Path()
        for step in 0...64 {
            let a = Double(step) / 64 * 2 * .pi
            let petal = CGFloat(pow(abs(cos(2 * (a - turn))), family < 2 ? 0.6 : 2.4))
            let r = cell * (pinch + (0.68 - pinch) * petal + swell)
            let point = CGPoint(x: center.x + CGFloat(cos(a)) * r, y: center.y + CGFloat(sin(a)) * r)
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    private func drawBorder(context: inout GraphicsContext, radius: CGFloat, state: AnalysisResult, theme: ColorTheme) {
        let bands = state.spectrumBands
        let count = 96
        for i in 0..<count {
            let u = Double(i) / Double(count)
            let value = Double(bands[Int(abs((u * 8).truncatingRemainder(dividingBy: 2) - 1) * Double(bands.count - 1))])
            // Points spaced along the diamond that frames the dots.
            let side = u * 4, t = CGFloat(side - side.rounded(.down))
            let corners = [CGPoint(x: radius, y: 0), CGPoint(x: 0, y: radius), CGPoint(x: -radius, y: 0), CGPoint(x: 0, y: -radius)]
            let a = corners[Int(side) % 4], b = corners[(Int(side) + 1) % 4]
            let lift = 1 + CGFloat(value) * 0.14
            let place = CGPoint(x: (a.x + (b.x - a.x) * t) * lift, y: (a.y + (b.y - a.y) * t) * lift)
            let dot = CGFloat(1.5 + value * 4)
            context.fill(Path(ellipseIn: CGRect(x: place.x - dot, y: place.y - dot, width: dot * 2, height: dot * 2)),
                         with: .color(theme.color(forIndex: i % 5, count: 5).opacity(0.35 + value * 0.65)))
        }
    }
}
