import SwiftUI

extension BorderEdgeView {
    func draw(_ style: BorderStyle, samples: [Sample], state: AnalysisResult, context: inout GraphicsContext) {
        let pulse = CGFloat(state.beatPulse)
        let limit = base * Self.maxGrowth

        func inward(_ item: Sample, _ depth: CGFloat) -> CGPoint {
            outline.inner(item.point, depth: min(max(depth, 0), limit))
        }

        // Bars and dots would fan into diagonals where the outline is mitred, so they skip those spots.
        func isStraight(_ item: Sample, _ depth: CGFloat) -> Bool {
            let place = inward(item, depth)
            return abs(place.x - item.point.position.x - item.point.inward.dx * min(depth, limit)) < 2
                && abs(place.y - item.point.position.y - item.point.inward.dy * min(depth, limit)) < 2
        }

        switch style {
        case .ribbon:
            ribbon(samples, spreads: [(2.4, 0.09), (1.75, 0.16), (1.3, 0.3), (1.0, 1.0)], context: &context)

        case .comets:
            let tails = samples.map { item in
                Sample(point: item.point, depth: base * CGFloat(0.12 + item.comet * (1.5 + Double(pulse) * 1.4)), color: item.color,
                       brightness: min(1, 0.18 + item.comet * 1.2), value: item.value, comet: item.comet)
            }
            ribbon(tails, spreads: [(2.6, 0.12), (1.6, 0.3), (1.0, 1.0)], context: &context)

        case .bars:
            for item in samples {
                let depth = base * CGFloat(0.25 + item.value * item.value * 2.8 + item.comet * 0.6) + base * pulse * 0.5
                guard isStraight(item, depth) else { continue }
                stroke(from: item.point.position, to: inward(item, depth), item: item, width: 5, context: &context)
            }

        case .mirrorBars:
            for item in samples {
                let half = base * CGFloat(0.12 + item.value * item.value * 1.5 + item.comet * 0.3) + base * pulse * 0.25
                let middle = base * 1.9
                guard isStraight(item, middle + half) else { continue }
                stroke(from: inward(item, middle - half), to: inward(item, middle + half), item: item, width: 4.5, context: &context)
            }

        case .dotGrid:
            let size = max(2, base * 0.62)
            for item in samples {
                let lit = Int((item.value * item.value * 4 + item.comet * 2 + Double(pulse)).rounded())
                for row in 0..<5 where isStraight(item, size / 2 + CGFloat(row) * size * 1.35) {
                    let alpha = row == 0 || row < lit ? item.brightness : 0.07
                    dot(at: inward(item, size / 2 + CGFloat(row) * size * 1.35), size: size, color: item.color, alpha: alpha, context: &context)
                }
            }

        case .pulse:
            ribbon(samples.map { $0.with(depth: base * (0.2 + pulse * 0.45)) }, spreads: [(2.2, 0.15), (1.0, 1.0)], context: &context)
            for (index, item) in samples.enumerated() where index % 2 == 0 {
                let depth = base * (0.7 + CGFloat(item.value * item.value) * 3 + pulse * 1.1 + CGFloat(item.comet))
                let size = base * CGFloat(0.35 + item.value * 0.45 + item.comet * 0.4)
                let place = inward(item, depth)
                dot(at: place, size: size * 2.4, color: item.color, alpha: item.brightness * 0.2, context: &context)
                dot(at: place, size: size, color: item.color, alpha: item.brightness, context: &context)
            }

        case .waveform:
            let wave = state.timeDomainSamples
            let peak = wave.reduce(0) { max($0, abs($1)) }
            let gain = peak < 0.004 ? 0 : min(10, 1 / peak)
            let places = samples.map { item -> CGPoint in
                let position = Double(item.point.distance) / 8
                let index = wave.isEmpty ? 0 : (Int(position * 9) + Int(motion.travel * 4000)) % wave.count
                let amplitude = wave.isEmpty ? 0 : CGFloat(wave[index] * gain)
                return inward(item, base * (1.6 + amplitude * (0.8 + CGFloat(item.value) + pulse)))
            }
            line(places, samples: samples, width: base * 1.4, alpha: 0.22, context: &context)
            line(places, samples: samples, width: max(1.5, base * 0.35), alpha: 1, context: &context)

        case .neon:
            context.blendMode = .plusLighter
            for ring in 0..<3 {
                let places = samples.enumerated().map { index, item -> CGPoint in
                    let zig: CGFloat = (index + ring) % 2 == 0 ? 1 : -1
                    let swing = base * (0.12 + CGFloat(item.value) * 0.45 + pulse * 0.35) * zig
                    let depth = base * (0.5 + CGFloat(ring) * (0.75 + pulse * 0.45) + CGFloat(item.value) * 0.9)
                    return inward(item, depth + swing)
                }
                let shifted = samples.indices.map { samples[($0 + ring * 14) % samples.count] }
                line(places, samples: shifted, width: base * 0.9, alpha: 0.18 - Double(ring) * 0.04, context: &context)
                line(places, samples: shifted, width: max(1.2, base * 0.28), alpha: 1 - Double(ring) * 0.28, context: &context)
            }

        case .sorcerer:
            context.blendMode = .plusLighter
            ribbon(samples.map { $0.with(depth: base * 0.35) }, spreads: [(3.0, 0.1), (1.0, 0.9)], context: &context)
            let frame = Int(Date.timeIntervalSinceReferenceDate * 24)
            for strand in 0..<2 {
                let places = samples.enumerated().map { index, item -> CGPoint in
                    let jitter = noise(index * 3 + strand * 977 + frame * 131)
                    let reach = 0.35 + CGFloat(item.value) * 0.8 + pulse * 1.2 + CGFloat(motion.snap) * 1.6
                    return inward(item, base * (0.4 + jitter * reach * (strand == 0 ? 1 : 1.7)))
                }
                line(places, samples: samples, width: strand == 0 ? 1.8 : 1, alpha: strand == 0 ? 0.95 : 0.55, context: &context)
            }
            let burst = max(CGFloat(motion.snap), pulse)
            guard burst > 0.08 else { return }
            for (index, item) in samples.enumerated() where noise(index * 71 + motion.beatCount * 389) > 0.86 {
                let far = base * (0.6 + (1 - burst) * 5 * noise(index + 5))
                stroke(from: inward(item, far), to: inward(item, far + base * burst * 0.9), item: item.with(brightness: Double(burst)), width: 2, context: &context)
            }
        }
    }

    // Short pieces, each shaded along its own direction, so colour matches wherever two panels meet.
    private func ribbon(_ samples: [Sample], spreads: [(CGFloat, Double)], context: inout GraphicsContext) {
        // Antialiasing would leave a visible seam between neighbouring translucent pieces.
        let hardEdges = FillStyle(antialiased: false)
        for (spread, strength) in spreads {
            let inner = samples.map { outline.inner($0.point, depth: min($0.depth * spread, base * Self.maxGrowth)) }
            for first in stride(from: 0, to: samples.count - 1, by: 5) {
                let last = min(first + 5, samples.count - 1)
                var path = Path()
                path.addLines(samples[first...last].map(\.point.position))
                for i in (first...last).reversed() { path.addLine(to: inner[i]) }
                path.closeSubpath()
                context.fill(path, with: shading(samples[first], samples[last], from: samples[first].point.position, to: samples[last].point.position, alpha: strength), style: hardEdges)
            }
        }
    }

    private func line(_ places: [CGPoint], samples: [Sample], width: CGFloat, alpha: Double, context: inout GraphicsContext) {
        for first in stride(from: 0, to: places.count - 1, by: 10) {
            let last = min(first + 10, places.count - 1)
            var path = Path()
            path.addLines(Array(places[first...last]))
            context.stroke(path, with: shading(samples[first], samples[last], from: places[first], to: places[last], alpha: alpha),
                           style: StrokeStyle(lineWidth: width, lineCap: .butt, lineJoin: .round))
        }
    }

    private func shading(_ a: Sample, _ b: Sample, from: CGPoint, to: CGPoint, alpha: Double) -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: [tint(a.color, a.brightness * alpha), tint(b.color, b.brightness * alpha)]), startPoint: from, endPoint: to)
    }

    private func stroke(from: CGPoint, to: CGPoint, item: Sample, width: CGFloat, context: inout GraphicsContext) {
        var path = Path()
        path.move(to: from)
        path.addLine(to: to)
        context.stroke(path, with: .color(tint(item.color, item.brightness)), lineWidth: width)
    }

    private func dot(at centre: CGPoint, size: CGFloat, color: SIMD3<Double>, alpha: Double, context: inout GraphicsContext) {
        context.fill(Path(ellipseIn: CGRect(x: centre.x - size / 2, y: centre.y - size / 2, width: size, height: size)), with: .color(tint(color, alpha)))
    }

    private func tint(_ color: SIMD3<Double>, _ alpha: Double) -> Color {
        Color(.sRGB, red: color.x, green: color.y, blue: color.z, opacity: alpha)
    }

    private func noise(_ seed: Int) -> CGFloat {
        let x = sin(Double(seed % 100_000) * 12.9898) * 43758.5453
        return CGFloat(x - x.rounded(.down))
    }
}
