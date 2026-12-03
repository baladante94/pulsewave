import AppKit
import SwiftUI

/// Drawn by `MultiverseView` on the GPU; this only owns the journey state shared by every view.
final class MultiverseRenderer: VisualizerRenderer {
    let id = "multiverse"
    let displayName = "Multiverse Jump"

    private let worldCount: Int32 = 5
    private let jumpDuration: Float = 0.75

    private var lastTime: CFTimeInterval?
    private var time: Float = 0
    private var travel: Float = 0
    private var surge: Float = 0
    private var kick: Float = 0
    private var roll: Float = 0
    private var spin: Float = 0
    private var beat: Int32 = 0
    private var lastSnare: Float = 0
    private var snap: Float = 0
    private var snareCount: Int32 = 0
    private var lastPulse: Float = 0
    private var beatsSinceJump = 0
    private var sinceJump: Float = 0
    private var world: Int32 = 0
    private var previousWorld: Int32 = 0

    func draw(context: inout GraphicsContext, size: CGSize, state: AnalysisResult, theme: ColorTheme) {}

    func uniforms(size: CGSize, state: AnalysisResult, theme: ColorTheme, now: CFTimeInterval) -> [Float] {
        let dt = Float(min(0.1, max(0, now - (lastTime ?? now))))
        lastTime = now

        let isNewBeat = state.beatPulse > lastPulse + 0.15
        lastPulse = state.beatPulse
        if isNewBeat {
            beatsSinceJump += 1
            surge = max(surge, state.beatPulse)
            kick = 1
            beat &+= 1
            spin = (beat % 2 == 0 ? 1 : -1) * 3.2 * state.beatPulse
        }

        if state.snarePulse > lastSnare + 0.15 {
            snap = 1
            snareCount &+= 1
        }
        lastSnare = state.snarePulse

        sinceJump += dt
        // Jump on a hard hit once the current world has had time to land, or force one if the track stays even.
        let hardHit = isNewBeat && state.beatPulse > 0.9 && sinceJump > 5
        let longStay = isNewBeat && (beatsSinceJump >= 16 && sinceJump > 4 || sinceJump > 10)
        if hardHit || longStay {
            previousWorld = world
            world = (world + 1) % worldCount
            sinceJump = 0
            beatsSinceJump = 0
        }

        let jump = world == previousWorld ? 1 : min(1, sinceJump / jumpDuration)
        surge *= exp(-dt * 5)
        spin *= exp(-dt * 6)
        roll += spin * dt
        time += dt
        travel += dt * (0.08 + state.bass * 0.3 + surge * surge * 4.5 + (jump < 1 ? (1 - jump) * 3.5 : 0))
        // Full-screen flash is kept to jumps only, so it never strobes with the beat.
        let flash = world == previousWorld ? 0 : exp(-sinceJump * 7) * 0.6

        var values: [Float] = [
            Float(size.width), Float(size.height),
            time, travel, state.bass, state.mid, state.treble, state.beatPulse,
            jump, flash, kick, roll,
            Float(bitPattern: UInt32(world)), Float(bitPattern: UInt32(previousWorld)),
            Float(bitPattern: UInt32(bitPattern: beat)), Float(bitPattern: UInt32(bitPattern: snareCount)),
            snap, state.melody, 0, 0
        ]
        // Decayed after packing so the beat's first frame is drawn at full strength.
        kick *= exp(-dt * 11)
        snap *= exp(-dt * 9)
        for index in [0, 5, 11] {
            let color = NSColor(theme == .mono ? .white : theme.color(forIndex: index, count: 12))
                .usingColorSpace(.sRGB) ?? .white
            values += [Float(color.redComponent), Float(color.greenComponent), Float(color.blueComponent), 1]
        }
        values += (0..<28).map { $0 < state.spectrumBands.count ? state.spectrumBands[$0] : 0 }
        return values
    }
}
