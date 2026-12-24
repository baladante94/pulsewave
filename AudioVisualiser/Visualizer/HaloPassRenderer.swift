import AppKit
import SwiftUI
import simd

struct HaloPassUniforms {
    var viewProjection = matrix_identity_float4x4
    var right = SIMD4<Float>(1, 0, 0, 0)
    var up = SIMD4<Float>(0, 1, 0, 0)
    var colorA = SIMD4<Float>.zero
    var colorB = SIMD4<Float>.zero
    var colorC = SIMD4<Float>.zero
    var colorD = SIMD4<Float>.zero
    var time: Float = 0
    var travel: Float = 0
    var kick: Float = 0
    var hit: Float = 0
    var level: Float = 0
    var pixelScale: Float = 0
    var burst: Float = 0
    var unused: Float = 0
}

struct HaloPassPost {
    var size = SIMD2<Float>.zero
    var bloom: Float = 0.55
    var ca: Float = 0.03
    var warp: Float = 0
    var time: Float = 0
    var blur: Float = 0
    var bars: Float = 0
}

struct HaloPassFrame {
    var uniforms: HaloPassUniforms
    var post: HaloPassPost
    var bands: [Float]
    var history: [UInt8]
    var scene: HaloPassRenderer.Scene
    var palace: PalaceFrame?
}

/// Reports each beat of the clock once, even while the clock is being corrected.
private struct BeatCount {
    private var previous = 0.0
    private var last = -Double.infinity

    mutating func passes(_ clock: BeatClock, at time: Double) -> Int? {
        let position = (time - clock.anchor) / clock.period
        defer { previous = position - position.rounded(.down) }
        guard position - position.rounded(.down) < previous, time - last > clock.period * 0.6 else { return nil }
        last = time
        return clock.number + Int(position.rounded(.down))
    }
}

/// Drawn by `HaloPassView` on the GPU; this owns the camera and the sound history every view shares.
/// Halo Pass, Sound Tunnel and Shifting Palace are separate looks that share the drawing and the easing of sound.
final class HaloPassRenderer: VisualizerRenderer {
    enum Scene { case ring, tunnel, palace }

    let scene: Scene
    var id: String {
        switch scene {
        case .ring: return "halopass"
        case .tunnel: return "soundtunnel"
        case .palace: return "shiftingpalace"
        }
    }
    var displayName: String {
        switch scene {
        case .ring: return "Halo Pass"
        case .tunnel: return "Sound Tunnel"
        case .palace: return "Shifting Palace"
        }
    }

    init(scene: Scene = .ring) {
        self.scene = scene
    }

    static let bandCount = 64
    static let historyRows = 256
    /// Must match `lap` and `rowLength` in the shader.
    private static let lap = 25600.0 / 9.0
    private static let rowLength = lap / (256 * 11)

    // Each view draws on its own thread, and the main window and full screen can share a renderer.
    private let lock = NSLock()
    private var history = [UInt8](repeating: 0, count: 64 * 256)
    private var bands = [Float](repeating: 0, count: 64)

    private var palace = PalaceMotion()
    private var palette: [SIMD4<Float>] = []
    private var swingCount = BeatCount()
    private var beatCount = BeatCount()
    private var sinceBurst: Float = 10
    private var waited: Float = 0

    private var lastTime: CFTimeInterval?
    private var time: Float = 0
    private var travel = 0.0
    private var speed: Float = 10
    private var row = 0
    private var sway: Float = 0
    private var kickGoal: Float = 0
    private var hitGoal: Float = 0
    private var kick: Float = 0
    private var hit: Float = 0
    private var level: Float = 0
    private var lastPulse: Float = 0
    private var lastSnare: Float = 0

    func draw(context: inout GraphicsContext, size: CGSize, state: AnalysisResult, theme: ColorTheme) {}

    func frame(size: CGSize, state: AnalysisResult, theme: ColorTheme, now: CFTimeInterval) -> HaloPassFrame {
        lock.lock()
        defer { lock.unlock() }
        let dt = Float(min(0.1, max(0, now - (lastTime ?? now))))
        lastTime = now
        time += dt
        sinceBurst += dt
        waited += dt

        let isNewBeat = state.beatPulse > lastPulse + 0.15
        lastPulse = state.beatPulse
        // With a steady tempo the beat is known ahead; without one, the attacks themselves have to do.
        var isSwing = isNewBeat, isBeat = isNewBeat, isBackbeat = state.snarePulse > lastSnare + 0.15
        if scene == .palace {
            if let clock = state.beatClock {
                // Fast songs swing on every other beat, or it would only shake.
                let next = swingCount.passes(clock, at: now + 0.13)
                isSwing = next.map { clock.period > 0.45 || abs($0) % 2 != clock.backbeat } ?? false
                let beat = beatCount.passes(clock, at: now)
                isBeat = beat != nil
                isBackbeat = beat.map { abs($0) % 2 == clock.backbeat } ?? false
            }
            if isBeat { kickGoal = 1 }
        } else if isNewBeat {
            kickGoal = 1
        }
        let isSnare = state.snarePulse > lastSnare + 0.15
        if isSnare { hitGoal = 1 }
        lastSnare = state.snarePulse
        level += (state.overallEnergy - level) * min(1, dt * 6)
        // Sound arrives in about 45 steps a second and beats land in one; easing both keeps every frame in motion.
        func ease(_ value: inout Float, to goal: Float, over seconds: Float) {
            value += (goal - value) * (1 - exp(-dt / seconds))
        }
        kickGoal *= exp(-dt / 0.16)
        hitGoal *= exp(-dt / 0.18)
        ease(&kick, to: kickGoal, over: 0.025)
        ease(&hit, to: hitGoal, over: 0.03)
        ease(&sway, to: kickGoal, over: 0.12)
        ease(&speed, to: (18 + state.bass * 30) * (scene == .tunnel ? 1.6 : 1), over: 0.6)
        travel += Double(dt * speed)

        if !state.spectrumBands.isEmpty {
            let last = Float(state.spectrumBands.count - 1)
            for index in bands.indices {
                let position = Float(index) / Float(bands.count - 1) * last
                let low = Int(position), high = min(low + 1, Int(last))
                let goal = state.spectrumBands[low] + (state.spectrumBands[high] - state.spectrumBands[low]) * (position - Float(low))
                ease(&bands[index], to: min(1, max(0, goal)), over: goal > bands[index] ? 0.03 : 0.09)
            }
        }
        record()
        // A burst out of the ring marks a hard hit, rarely enough to stay an event.
        if scene == .ring && isNewBeat && state.beatPulse > 0.9 && waited > 20 {
            sinceBurst = 0
            waited = 0
        }

        var palaceFrame: PalaceFrame?
        var uniforms = HaloPassUniforms()
        var post = HaloPassPost()
        let aspect = Float(size.width / max(1, size.height))

        var eye: SIMD3<Float>
        var target: SIMD3<Float>
        var up: SIMD3<Float>
        var fov: Float
        post.bloom = 0.55 + 0.12 * kick

        switch scene {
        case .ring:
            eye = SIMD3(8 * sin(time * 0.35), 10 + 2 * sin(time * 0.23), -14)
            target = SIMD3(0, 24, -170)
            up = simd_normalize(SIMD3(0.1 * sin(time * 0.35), 1, 0))
            fov = 62 - 5 * sway
            post.ca = 0.03 + 0.05 * kick
            if sinceBurst < 1.8 { uniforms.burst = max(0.001, sinceBurst) }
        case .tunnel:
            let bend = SIMD2<Float>(sin(-30 * 0.021 + time * 0.8), cos(-30 * 0.017 + time * 0.66)) * 1.5
            eye = SIMD3(0.6 * sin(time * 0.8), 0.6 * cos(time * 0.66), 0)
            target = SIMD3(bend.x, bend.y, -30)
            up = SIMD3(sin(time * 0.3), cos(time * 0.3), 0)
            fov = 88 + 9 * sway
            post.ca = 0.05 + 0.08 * kick
            post.warp = 0.16
        case .palace:
            palaceFrame = palace.advance(dt: dt, bass: state.bass, level: level, kick: kick, period: Float(state.beatClock?.period ?? 0.55),
                                         isSwing: isSwing, isBeat: isBeat, isBackbeat: isBackbeat)
            eye = SIMD3(0.8 * sin(time * 0.4) + palace.jolt.x, 0.8 * cos(time * 0.33) + palace.jolt.y, 0)
            target = SIMD3(palace.jolt.y, palace.jolt.x, -60)
            up = SIMD3(-sin(palace.roll), cos(palace.roll), 0)
            fov = palace.fov + 5 * kick * (1 - palace.bars)
            post.ca = 0.006 + 0.012 * kick
            post.blur = palace.blur
            post.bars = palace.bars
            post.bloom = 0.7 + 0.15 * kick
        }

        let forward = simd_normalize(target - eye)
        let right = simd_normalize(simd_cross(forward, up))
        let trueUp = simd_cross(right, forward)
        let y = 1 / tan(fov * .pi / 360)
        let near: Float = 0.5, far: Float = 900
        let projection = simd_float4x4(columns: (
            SIMD4(y / aspect, 0, 0, 0),
            SIMD4(0, y, 0, 0),
            SIMD4(0, 0, far / (near - far), -1),
            SIMD4(0, 0, far * near / (near - far), 0)
        ))
        let view = simd_float4x4(columns: (
            SIMD4(right.x, trueUp.x, -forward.x, 0),
            SIMD4(right.y, trueUp.y, -forward.y, 0),
            SIMD4(right.z, trueUp.z, -forward.z, 0),
            SIMD4(-simd_dot(right, eye), -simd_dot(trueUp, eye), simd_dot(forward, eye), 1)
        ))

        uniforms.viewProjection = projection * view
        uniforms.right = SIMD4(right, 0)
        uniforms.up = SIMD4(trueUp, 0)
        let colors = scene == .palace ? palaceColors(theme: theme, dt: dt) : Self.colors(for: theme)
        uniforms.colorA = colors[0]
        uniforms.colorB = colors[1]
        uniforms.colorC = colors[2]
        uniforms.colorD = colors[3]
        uniforms.time = scene == .palace ? palace.clock : time
        uniforms.travel = Float(travel.truncatingRemainder(dividingBy: Self.lap))
        uniforms.kick = kick
        uniforms.hit = hit
        uniforms.level = level
        uniforms.pixelScale = Float(size.height) * y * 0.5

        post.size = SIMD2(Float(size.width), Float(size.height))
        post.time = time

        return HaloPassFrame(uniforms: uniforms, post: post, bands: bands, history: history, scene: scene, palace: palaceFrame)
    }

    /// Lays down one row of sound per step of distance.
    private func record() {
        let newest = Int(travel / Self.rowLength)
        guard newest > row else { return }
        let line = bands.map { UInt8($0 * 255) }
        for step in max(row + 1, newest - Self.historyRows + 1)...newest {
            let start = step % Self.historyRows * Self.bandCount
            history.replaceSubrange(start..<start + Self.bandCount, with: line)
        }
        row = newest
    }

    /// Eased, so a new palette washes over the palace as it turns.
    private func palaceColors(theme: ColorTheme, dt: Float) -> [SIMD4<Float>] {
        let choice = PalacePalette(rawValue: UserDefaults.standard.string(forKey: PalacePalette.key) ?? "") ?? .everChanging
        let journey = PalacePalette.journey
        let goal: [SIMD4<Float>]
        switch choice {
        case .everChanging: goal = journey[palace.turns % journey.count].colors ?? []
        case .matchApp: goal = Self.colors(for: theme)
        default: goal = choice.colors ?? []
        }
        guard palette.count == goal.count else {
            palette = goal
            return goal
        }
        for index in palette.indices { palette[index] += (goal[index] - palette[index]) * (1 - exp(-dt / 0.45)) }
        return palette
    }

    /// Spectrum keeps the scene's own blue to pink; other themes bring theirs.
    private static func colors(for theme: ColorTheme) -> [SIMD4<Float>] {
        if theme == .spectrum {
            return [SIMD4(0.035, 0.2, 1, 1), SIMD4(0.42, 0.06, 1, 1), SIMD4(1, 0.05, 0.42, 1), SIMD4(1, 0.55, 0.25, 1)]
        }
        return (0..<4).map { index in
            let color = NSColor(theme == .mono ? .white : theme.color(forIndex: index, count: 4))
                .usingColorSpace(.sRGB) ?? .white
            let linear = { (channel: CGFloat) in pow(Float(channel), 2.2) }
            return SIMD4(linear(color.redComponent), linear(color.greenComponent), linear(color.blueComponent), 1)
        }
    }
}
