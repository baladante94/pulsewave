import AppKit
import SwiftUI
import simd

struct HeavyLightUniforms {
    var viewProjection = matrix_identity_float4x4
    var eye = SIMD4<Float>.zero
    var right = SIMD4<Float>.zero
    var up = SIMD4<Float>.zero
    var well = SIMD4<Float>.zero
    var flowerA = SIMD4<Float>.zero
    var flowerB = SIMD4<Float>.zero
    var morph = SIMD4<Float>.zero
    var dust = SIMD4<Float>.zero
    var burst = SIMD4<Float>.zero
    var beat = SIMD4<Float>.zero
    var colorA = SIMD4<Float>.zero
    var colorB = SIMD4<Float>.zero
    var gold = SIMD4<Float>.zero
    var haze = SIMD4<Float>.zero
    var ambient = SIMD4<Float>.zero
    var dustIn = SIMD4<Float>.zero
    var dustOut = SIMD4<Float>.zero
    var lens = SIMD4<Float>.zero
}

struct HeavyLightFrame {
    var uniforms: HeavyLightUniforms
    /// 16 places, then their colours.
    var hits: [SIMD4<Float>]
    /// The heart and six pearls, then their colours, then the dents they press into the silk.
    var lights: [SIMD4<Float>]
    /// Position and colour for each corner, one strip after another.
    var trail: [SIMD4<Float>]
    var trailStarts: [(first: Int, count: Int)]
}

/// Drawn by `HeavyLightView` on the GPU; this owns the camera and turns the motion into something to draw.
final class HeavyLightRenderer: VisualizerRenderer {
    let id = "heavylight"
    let displayName = "Heavy Light"

    // The main window and full screen can share a renderer, each on its own thread.
    private let lock = NSLock()
    private var clock = RestingClock()
    private var motion = HeavyLightMotion()
    private var camera: Camera?
    private var turn: Float = 0
    private var silk: (SIMD3<Float>, SIMD3<Float>)?
    private var seenBursts = 0
    private var well = SIMD4<Float>(0, 2.3, 0, 0.17)

    private struct Camera {
        var tilt: Float, distance: Float, lookHeight: Float, lens: Float

        static func + (a: Camera, b: Camera) -> Camera {
            Camera(tilt: a.tilt + b.tilt, distance: a.distance + b.distance, lookHeight: a.lookHeight + b.lookHeight, lens: a.lens + b.lens)
        }
        static func * (a: Camera, k: Float) -> Camera {
            Camera(tilt: a.tilt * k, distance: a.distance * k, lookHeight: a.lookHeight * k, lens: a.lens * k)
        }
        static func mix(_ a: Camera, _ b: Camera, _ t: Float) -> Camera { a * (1 - t) + b * t }
    }

    func draw(context: inout GraphicsContext, size: CGSize, state: AnalysisResult, theme: ColorTheme) {}

    func frame(size: CGSize, state: AnalysisResult, theme: ColorTheme, now: CFTimeInterval) -> HeavyLightFrame {
        lock.lock()
        defer { lock.unlock() }
        let dt = Float(clock.step(to: now, isResting: state.isResting))
        let colors = Self.palette(for: theme)
        motion.advance(dt: dt, now: now, state: state, colors: colors.pearls)
        let isCut = motion.burstCount != seenBursts
        seenBursts = motion.burstCount

        let m = motion
        let isBurst = m.burstAge >= 0, age = max(0, m.burstAge), back = smooth(0, 1, m.back)
        let blend = { (a: Float, b: Float, t: Float) in a + (b - a) * t }

        // The silk: resting under the light, dragged into a well, then a drum skin.
        let calmDepth = m.heavy * (1.35 + 0.25 * m.kick) + 6.6 * m.depthPull + 0.4 * m.hang
        let drumDepth = -3.3 * exp(-age * 1.7) * cos(age * 7.5) + 0.9 * smooth(1.5, 3, age)
        well.x = isBurst ? blend(drumDepth, calmDepth, back) : calmDepth
        well.y = isBurst ? blend(2.6, 2.3, back) : blend(2.3, 1.75, m.depthPull)
        well.z = isBurst ? 0.035 * back : 0.035 * m.heavy + 0.62 * m.depthPull
        well.w = 0.17 + 0.09 * m.voice

        var uniforms = HeavyLightUniforms()
        uniforms.well = well
        let flowers = HeavyLightMotion.flowers
        uniforms.flowerA = flowers[m.flower % flowers.count]
        uniforms.flowerB = flowers[(m.flower + 1) % flowers.count]
        let bounce = 0.17 * m.beatPunch * exp(-m.ripple * 5) * cos(m.ripple * 26)
        uniforms.morph = SIMD4(
            isBurst ? smooth(0.7, 1, m.flowerProgress) : 0,
            isBurst ? (0.10 + bounce) * smooth(0.35, 1.1, age) * (1 - smooth(0, 0.5, m.back)) : 0,
            -age * 0.10,
            Float(m.hits.count)
        )

        var hits = [SIMD4<Float>](repeating: .zero, count: 32)
        for (index, hit) in m.hits.enumerated() {
            hits[index] = SIMD4(hit.place.x, hit.place.y, hit.age, hit.strength)
            hits[16 + index] = SIMD4(hit.color, 0)
        }

        var lights = [SIMD4<Float>](repeating: .zero, count: 21)
        setHeart(&lights, uniforms: uniforms, back: back, color: colors.heart)
        for (index, pearl) in m.pearls.enumerated() where pearl.radius > 0.01 {
            let ground = height(pearl.position.x, pearl.position.z, uniforms)
            let dent = 0.42 * min(1, pearl.press) * pearl.radius / 0.33
            lights[index + 1] = SIMD4(pearl.position.x, ground - dent * 0.8 + pearl.radius * 0.9 + pearl.lift, pearl.position.z, pearl.radius)
            lights[index + 8] = SIMD4(colors.pearls[index] * pearl.glow * (1 + 0.35 * m.kick), 0)
            lights[index + 15] = SIMD4(pearl.position.x, pearl.position.z, dent, 2.6)
        }

        aim(&uniforms, size: size, dt: dt, isCut: isCut, age: isBurst ? age : 10)

        // Colours drift with the song and change at once with the drop.
        let goal = colors.silk(m, step: Int(m.time / 16))
        if var current = silk, !isCut {
            let k = 1 - exp(-dt / 1.1)
            current.0 += (goal.0 - current.0) * k
            current.1 += (goal.1 - current.1) * k
            silk = current
        } else {
            silk = goal
        }
        let (across, along) = silk ?? goal
        let dim = blend(0.55, 1, smooth(0, 5, m.opening) * (1 - m.lift)) * (1 - 0.8 * m.hang) * (1 - 0.35 * m.depthPull)
        uniforms.colorA = SIMD4(across, 0)
        uniforms.colorB = SIMD4(along, 0)
        uniforms.gold = SIMD4(colors.gold, 0)
        uniforms.dustIn = SIMD4(colors.dust.0, 0)
        uniforms.dustOut = SIMD4(colors.dust.1, 0)
        uniforms.ambient = SIMD4(0.80, 0.80, 0.86, 0) * dim
        uniforms.haze = SIMD4((across * 0.035 + along * 0.03 + SIMD3(0.0006, 0.0009, 0.0022)) * (1 - 0.6 * m.hang), 0)
        uniforms.dust = SIMD4(
            m.lift > 0 ? smooth(0, 1, m.lift) : 1 - smooth(2.2, 6.2, m.opening),
            m.lift > 0 ? 0 : smooth(0.6, 3.8, m.opening),
            m.spin,
            isBurst ? 0 : m.depthPull
        )
        uniforms.burst = SIMD4(m.burstAge, m.back, (0.20 + 0.09 * m.kick) * (1 - 0.6 * m.hang), Float(size.height) * uniforms.lens.x)
        uniforms.beat = SIMD4(m.time, m.kick, m.voice, m.sparkle)

        let (trail, starts) = trails(uniforms: uniforms, colors: colors.pearls)
        return HeavyLightFrame(uniforms: uniforms, hits: hits, lights: lights, trail: trail, trailStarts: starts)
    }

    // MARK: - Pieces

    private func setHeart(_ lights: inout [SIMD4<Float>], uniforms: HeavyLightUniforms, back: Float, color: SIMD3<Float>) {
        let m = motion, isBurst = m.burstAge >= 0
        var radius: Float, glow: Float, y: Float, dent: Float = 0
        if m.opening < 4 {
            let gather = smooth(0.6, 3.8, m.opening)
            radius = 0.42 * pow(gather, 2.2)
            glow = 0.9 * gather * gather
            let fall = max(0, (m.opening - 3.4) / 0.6)
            y = 3.4 - 1.4 * gather - fall * fall * 2.3
        } else {
            let hang = m.hang
            radius = (0.62 + 0.06 * m.kick + 0.12 * m.depthPull) * (1 - hang) + 0.085 * hang
            glow = (1.5 + 0.8 * m.kick + m.depthPull) * (1 - hang) + hang * (2.4 + 0.8 * sin(m.time * 9))
            if isBurst {
                let open = 1 - back
                radius += (0.80 + 0.12 * m.kick - radius) * open
                glow += (2.1 + 1.1 * m.kick + 2.5 * exp(-m.burstAge * 3) - glow) * open
            }
            let fade = 1 - smooth(0.1, 0.8, m.lift)
            radius *= fade
            glow *= fade
            dent = 0.30 * (1 - hang) * fade
            let bump = m.hits.reduce(Float(0)) { sum, hit in
                hit.place == .zero && hit.age < 1.2 ? sum + hit.strength * 0.75 * exp(-hit.age * 6) * cos(hit.age * 15) : sum
            }
            y = height(0, 0, uniforms) - dent + radius * 0.82 - bump
        }
        lights[0] = SIMD4(0, y, 0, radius > 0.004 ? radius : 0)
        lights[7] = SIMD4(simd_mix(color, SIMD3(repeating: 1), SIMD3(repeating: isBurst ? 0.17 : 0)) * glow, 0)
        lights[14] = SIMD4(0, 0, dent, 1.6)
    }

    /// Follows the shader's `height`, without the pleats and ripples.
    private func height(_ x: Float, _ z: Float, _ u: HeavyLightUniforms) -> Float {
        let r = sqrt(x * x + z * z), t = motion.time
        var y = -u.well.x / sqrt(1 + r * r / (u.well.y * u.well.y))
        y += u.well.w * (sin(x * 0.52 + t * 0.7) * cos(z * 0.43 - t * 0.55) + 0.5 * sin(x * 0.9 - z * 0.7 + t * 0.9))
        guard u.morph.y > 0.001 else { return y }
        func flower(_ c: SIMD4<Float>) -> Float {
            var sum: Float = 0
            for wave in 0..<Int(c.x) {
                let angle = u.morph.z + Float(wave) * .pi / c.x
                sum += cos(c.y * (x * cos(angle) + z * sin(angle)) + c.w * sin(Float(wave) * 2.4))
            }
            return sum / sqrt(c.x) - c.z
        }
        let a = flower(u.flowerA)
        return y + u.morph.y * (a + (flower(u.flowerB) - a) * u.morph.x) * exp(-r * r * 0.012)
    }

    private func aim(_ uniforms: inout HeavyLightUniforms, size: CGSize, dt: Float, isCut: Bool, age: Float) {
        let m = motion
        var goal: Camera
        if m.burstAge >= 0, m.phase == .burst {
            // Circles from low over the drum skin to straight above the flower.
            let stops = [Camera(tilt: 0.88, distance: 17, lookHeight: 0.1, lens: 1.6), Camera(tilt: 0.42, distance: 13.5, lookHeight: 0.9, lens: 1.7),
                         Camera(tilt: 0.95, distance: 16.4, lookHeight: 0, lens: 1.6), Camera(tilt: 1.32, distance: 17.5, lookHeight: 0, lens: 1.65)]
            let at = max(0, m.burstAge - 2.2) / 3, index = Int(at)
            goal = .mix(stops[index % 4], stops[(index + 1) % 4], smooth(0, 1, at - Float(index)))
        } else {
            let resting = Camera(tilt: 0.23, distance: 12.5, lookHeight: 1.7, lens: 1.9)
            let landed = Camera(tilt: 0.42, distance: 12, lookHeight: -0.1, lens: 1.85)
            let flowing = Camera(tilt: 0.49 + 0.05 * sin(m.time * 0.13), distance: 13.7 + 0.7 * sin(m.time * 0.09 + 1), lookHeight: -0.7, lens: 1.8)
            let falling = Camera(tilt: 0.72, distance: 10.5, lookHeight: -2.4, lens: 1.6)
            let deep = Camera(tilt: 0.95 + 0.07 * m.hang, distance: 8.2 - 1.3 * m.hang, lookHeight: -4.6 - 0.7 * m.hang, lens: 1.45)
            goal = .mix(resting, landed, smooth(0.5, 5, m.opening))
            goal = .mix(goal, flowing, smooth(4.5, 6.2, m.opening))
            goal = .mix(goal, .mix(falling, deep, smooth(0.55, 1, m.pull)), smooth(0, 0.6, m.pull))
            goal = .mix(goal, resting, smooth(0, 1, m.lift))
        }
        if isCut {
            camera = Camera(tilt: 0.90, distance: 11.5, lookHeight: 0.4, lens: 1.35)
        } else if let current = camera {
            camera = .mix(current, goal, 1 - exp(-dt / (m.phase == .burst && age < 1.5 ? 0.28 : 0.8)))
        } else {
            camera = goal
        }
        turn += dt * (m.phase == .burst ? 0.21 : 0.09 + 0.08 * m.pull)

        let view = camera ?? goal
        let aspect = Float(size.width / max(1, size.height))
        let distance = view.distance * (aspect < 1.2 ? 1.55 - 0.55 * min(1, max(0, (aspect - 0.5) / 0.7)) : 1)
        let shake = exp(-age * 3.2) * 0.02
        let around = turn + shake * sin(age * 41), tilt = view.tilt + shake * sin(age * 53)
        let eye = SIMD3(cos(around) * cos(tilt) * distance, sin(tilt) * distance + min(view.lookHeight, 0) * 0.35, sin(around) * cos(tilt) * distance)
        let forward = simd_normalize(SIMD3(0, view.lookHeight, 0) - eye)
        let right = simd_normalize(simd_cross(forward, SIMD3(0, 1, 0)))
        let up = simd_cross(right, forward)
        let near: Float = 0.1, far: Float = 140
        let projection = simd_float4x4(columns: (
            SIMD4(view.lens / aspect, 0, 0, 0),
            SIMD4(0, view.lens, 0, 0),
            SIMD4(0, 0, far / (near - far), -1),
            SIMD4(0, 0, far * near / (near - far), 0)
        ))
        let toView = simd_float4x4(columns: (
            SIMD4(right.x, up.x, -forward.x, 0),
            SIMD4(right.y, up.y, -forward.y, 0),
            SIMD4(right.z, up.z, -forward.z, 0),
            SIMD4(-simd_dot(right, eye), -simd_dot(up, eye), simd_dot(forward, eye), 1)
        ))
        uniforms.viewProjection = projection * toView
        uniforms.eye = SIMD4(eye, 1)
        uniforms.right = SIMD4(right, 0)
        uniforms.up = SIMD4(up, 0)
        uniforms.lens = SIMD4(view.lens, aspect, 0.001 + 0.012 * exp(-age * 2.5), 0.25 * exp(-age * 4.5))
    }

    private func trails(uniforms: HeavyLightUniforms, colors: [SIMD3<Float>]) -> ([SIMD4<Float>], [(first: Int, count: Int)]) {
        var points: [SIMD4<Float>] = []
        var starts: [(first: Int, count: Int)] = []
        let eye = SIMD3(uniforms.eye.x, uniforms.eye.y, uniforms.eye.z)
        for (index, pearl) in motion.pearls.enumerated() where pearl.radius > 0.01 && pearl.trail.count > 2 {
            let line = pearl.trail.reversed().map { SIMD3($0.x, height($0.x, $0.z, uniforms) + $0.y, $0.z) }
            starts.append((points.count / 2, line.count * 2))
            for (step, place) in line.enumerated() {
                let along = line[max(0, step - 1)] - line[min(line.count - 1, step + 1)]
                let across = simd_cross(along, eye - place)
                let side = simd_length_squared(across) > 1e-12 ? simd_normalize(across) : .zero
                let left = 1 - Float(step) / Float(line.count - 1)
                let width = pearl.radius * 0.75 * pow(left, 0.8)
                let color = colors[index] * (pow(left, 1.7) * pearl.glow * 0.85)
                for edge: Float in [-1, 1] {
                    points.append(SIMD4(place + side * width * edge, 1))
                    points.append(SIMD4(color, edge))
                }
            }
        }
        return (points, starts)
    }

    // MARK: - Colours

    private struct Palette {
        var pearls: [SIMD3<Float>]
        var gold: SIMD3<Float>
        var heart: SIMD3<Float>
        /// The coloured grains in a flower, towards the middle and towards the edge.
        var dust: (SIMD3<Float>, SIMD3<Float>)
        /// Two silks for each moment: one seen across the thread, one along it.
        var calm: [(SIMD3<Float>, SIMD3<Float>)]
        var pull: (SIMD3<Float>, SIMD3<Float>)
        var burst: [(SIMD3<Float>, SIMD3<Float>)]

        func silk(_ m: HeavyLightMotion, step: Int) -> (SIMD3<Float>, SIMD3<Float>) {
            if m.phase == .burst { return burst[m.flower / 2 % burst.count] }
            let rest = calm[step % calm.count], k = smooth(0.2, 1, m.pull)
            return (rest.0 + (pull.0 - rest.0) * k, rest.1 + (pull.1 - rest.1) * k)
        }
    }

    private static var palettes: [ColorTheme: Palette] = [:]
    private static let paletteLock = NSLock()

    private static func palette(for theme: ColorTheme) -> Palette {
        paletteLock.withLock {
            if let known = palettes[theme] { return known }
            let made = makePalette(for: theme)
            palettes[theme] = made
            return made
        }
    }

    /// Spectrum keeps the look's own jewel colours; other themes bring theirs.
    private static func makePalette(for theme: ColorTheme) -> Palette {
        if theme == .spectrum {
            return Palette(
                pearls: [SIMD3(1, 0.34, 0.16), SIMD3(0.10, 0.85, 0.78), SIMD3(0.62, 0.28, 1), SIMD3(1, 0.26, 0.50), SIMD3(0.28, 1, 0.46), SIMD3(0.24, 0.52, 1)],
                gold: SIMD3(1, 0.66, 0.28),
                heart: SIMD3(1, 0.55, 0.20),
                dust: (SIMD3(1, 0.30, 0.42), SIMD3(0.30, 0.85, 1)),
                calm: [(SIMD3(0.002, 0.034, 0.050), SIMD3(0.034, 0.007, 0.052)), (SIMD3(0.003, 0.034, 0.050), SIMD3(0.022, 0.012, 0.085)), (SIMD3(0.006, 0.016, 0.075), SIMD3(0.085, 0.006, 0.040))],
                pull: (SIMD3(0.012, 0.006, 0.040), SIMD3(0.090, 0.006, 0.018)),
                burst: [(SIMD3(0.085, 0.003, 0.014), SIMD3(0.022, 0.006, 0.085)), (SIMD3(0.012, 0.008, 0.090), SIMD3(0.105, 0.005, 0.030)), (SIMD3(0.003, 0.036, 0.055), SIMD3(0.090, 0.004, 0.050)), (SIMD3(0.050, 0.004, 0.030), SIMD3(0.010, 0.012, 0.075))]
            )
        }
        let colors: [SIMD3<Float>] = (0..<6).map { index in
            let color = NSColor(theme == .mono ? .white : theme.color(forIndex: index, count: 6)).usingColorSpace(.sRGB) ?? .white
            let linear = { (channel: CGFloat) in pow(Float(channel), 2.2) }
            let c = SIMD3(linear(color.redComponent), linear(color.greenComponent), linear(color.blueComponent))
            return c / max(0.05, c.max())
        }
        func silk(_ a: Int, _ b: Int, _ strength: Float) -> (SIMD3<Float>, SIMD3<Float>) {
            // Green reads much brighter than blue at the same strength.
            func dyed(_ c: SIMD3<Float>, _ k: Float) -> SIMD3<Float> { c * k / (0.6 + 2.2 * simd_dot(c, SIMD3(0.21, 0.72, 0.07))) }
            return (dyed(colors[a], 0.055 * strength), dyed(colors[b], 0.085 * strength))
        }
        let gold = simd_mix(SIMD3<Float>(1, 0.66, 0.28), simd_mix(colors[2], SIMD3(repeating: 1), SIMD3(repeating: 0.35)), SIMD3(repeating: theme == .mono ? 1 : 0.6))
        let heart = theme == .mono ? SIMD3<Float>(0.8, 0.8, 0.85) : simd_mix(SIMD3<Float>(1, 0.55, 0.20), colors[2], SIMD3(repeating: 0.45))
        return Palette(pearls: colors, gold: gold, heart: heart, dust: (colors[1], colors[4]), calm: [silk(0, 3, 0.8), silk(1, 5, 0.9), silk(2, 0, 0.9)], pull: silk(5, 4, 1),
                       burst: [silk(3, 0, 1.1), silk(1, 4, 1.1), silk(5, 2, 1.1), silk(0, 5, 1.1)])
    }
}
