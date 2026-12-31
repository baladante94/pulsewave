import Foundation
import simd

func smooth(_ from: Float, _ to: Float, _ x: Float) -> Float {
    let t = min(1, max(0, (x - from) / (to - from)))
    return t * t * (3 - 2 * t)
}

private func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }

/// What the music is doing to the silk. It has no script: the song's own quiet moments and returns decide what happens.
struct HeavyLightMotion {
    enum Phase { case cloud, gathering, flowing, pulling, burst, returning, lifting }

    struct Hit {
        var place: SIMD2<Float>
        var age: Float
        var strength: Float
        var color: SIMD3<Float>
    }

    struct Pearl {
        enum Stage { case waiting, falling, rolling, hopping }
        var stage = Stage.waiting
        var angle: Float = 0
        var landing = 0.0
        var hopStart = 0.0
        var hop = 0
        var position = SIMD3<Float>.zero
        var lift: Float = 0
        var radius: Float = 0
        var glow: Float = 0
        var press: Float = 0
        /// Newest last: where it was, how high above the silk, and when.
        var trail: [SIMD4<Float>] = []
    }

    static let pearlCount = 6
    private static let rings: [Float] = [2.7, 3.7, 4.7, 5.8, 6.9, 8.0]
    /// How many waves cross, how fine they are, which level the dust settles on, how far out of step they start.
    static let flowers: [SIMD4<Float>] = [
        SIMD4(5, 1.55, 0.30, 0), SIMD4(4, 1.7, 0.30, 0), SIMD4(6, 1.8, 0.22, 0), SIMD4(5, 2.3, 0.20, 0),
        SIMD4(7, 1.9, 0.30, 0), SIMD4(6, 2.4, 0.12, 0), SIMD4(7, 2.3, 0.30, 0)
    ]

    private(set) var phase = Phase.cloud
    private(set) var time: Float = 0
    private(set) var hits: [Hit] = []
    private(set) var pearls = (0..<pearlCount).map { Pearl(angle: Float($0) * 2.399 + 0.6) }
    private(set) var kick: Float = 0
    private(set) var sparkle: Float = 0
    private(set) var voice: Float = 0
    /// Seconds into the opening: the light lands at 4, the cloud is gone by 6.2.
    private(set) var opening: Float = 0
    private(set) var pull: Float = 0
    private(set) var hang: Float = 0
    /// Seconds since the drop, or -1.
    private(set) var burstAge: Float = -1
    private(set) var back: Float = 0
    private(set) var lift: Float = 0
    private(set) var spin: Float = 0
    private(set) var flower = 0
    private(set) var flowerProgress: Float = 0
    private(set) var burstCount = 0

    private var beatStart = 0.0
    private var period = 0.5
    private var beatNumber = 0
    private var lastBeat = -Double.infinity
    private var isSteady = false
    private var kickGoal: Float = 0
    private var sinceBeat: Float = 10
    private var punch: Float = 0
    private var lastPulse: Float = 0
    private var lastSnare: Float = 0
    private var onsets: [Double] = []

    private var quiet: Float = 10
    private var heard: Float = 0
    private var bass: Float = 0
    private var usualBass: Float = 0
    private var bassGone: Float = 0
    private var treble: Float = 0
    private var usualTreble: Float = 0
    private var brightFor: Float = 0
    private var peakTreble: Float = 0
    private var sinceAttack: Float = 10

    private var gatherStart = 0.0
    private var landing = 0.0
    private var nextPearl = 0.0
    private var dropAt: Double?
    private var pullSpeed: Float = 0.25
    private var hadBreak = false
    private var held: Float = 0
    private var inPhase: Float = 0
    private var beatsInPhase = 0
    private var flowerStart = 0.0
    private var flowerEnd = 0.0

    var heavy: Float { smooth(3.95, 4.15, opening) * (1 - lift) }
    var depthPull: Float { pow(smooth(0, 1, pull), 1.6) }
    var ripple: Float { sinceBeat }
    var beatPunch: Float { punch }

    // MARK: - Following the music

    /// The beat nearest to a moment, so whatever was planned stays on the beat while the tempo is being corrected.
    private func beat(near moment: Double) -> Double {
        beatStart + ((moment - beatStart) / period).rounded() * period
    }

    private func beat(after moment: Double) -> Double {
        beatStart + ((moment - beatStart) / period).rounded(.up) * period
    }

    private func kept(_ planned: Double) -> Double {
        let nearest = beat(near: planned)
        return abs(nearest - planned) < period * 0.2 ? planned + (nearest - planned) * 0.2 : planned
    }

    mutating func advance(dt: Float, now: Double, state: AnalysisResult, colors: [SIMD3<Float>]) {
        time += dt
        inPhase += dt
        sinceBeat += dt
        for index in hits.indices { hits[index].age += dt }
        hits.removeAll { $0.age > 3 }

        let level = state.spectrumBands.max() ?? 0
        quiet = level < 0.03 ? quiet + dt : 0
        heard = level < 0.03 ? 0 : heard + dt
        func ease(_ value: inout Float, to goal: Float, over seconds: Float) { value += (goal - value) * (1 - exp(-dt / seconds)) }
        ease(&voice, to: state.melody, over: 0.25)
        ease(&bass, to: state.bass, over: state.bass > bass ? 0.03 : 0.12)

        // Rare long stretches without bass count as a break, not as the song's new normal.
        let isGone = usualBass > 0.3 && bass < usualBass - 0.18
        bassGone = isGone ? bassGone + dt : 0
        if !isGone || bassGone > 24 { ease(&usualBass, to: state.bass, over: usualBass < state.bass ? 2 : 7) }

        // A riser or a filling-up song shows as treble climbing over its own recent level.
        ease(&treble, to: state.treble, over: 0.35)
        ease(&usualTreble, to: treble, over: 9)
        brightFor = treble > usualTreble + 0.14 ? brightFor + dt : max(0, brightFor - dt * 2)

        let isAttack = state.beatPulse > lastPulse + 0.15
        sinceAttack = isAttack ? 0 : sinceAttack + dt
        lastPulse = state.beatPulse
        if isAttack { onsets.append(now) }
        onsets.removeAll { $0 < now - 8 }
        if state.snarePulse > lastSnare + 0.15 { sparkle = 1 }
        lastSnare = state.snarePulse
        sparkle *= exp(-dt * 12)

        isSteady = state.beatClock != nil
        if let clock = state.beatClock {
            beatStart = clock.anchor
            period = clock.period
        } else if isAttack {
            // Without a steady tempo the attacks set the pace themselves.
            beatStart += (now - beat(near: now)) * 0.6
        }
        let newBeat = Int(((now - beatStart) / period).rounded(.down))
        var isBeat = newBeat != beatNumber && now - lastBeat > period * 0.6
        beatNumber = newBeat
        if isBeat { lastBeat = now }
        // The counted beat only shows when there is something to hear on it.
        ease(&punch, to: min(1, max(0, 1.15 * bass / max(0.25, usualBass) - 0.12)) * (quiet > 0.3 ? 0 : 1), over: 0.12)
        if !isSteady { isBeat = isAttack }
        if isBeat {
            beatsInPhase += 1
            if punch > 0.35 {
                sinceBeat = 0
                kickGoal = isSteady ? punch : max(0.6, state.beatPulse)
            }
        }
        kickGoal *= exp(-dt * 7)
        ease(&kick, to: kickGoal, over: 0.018)
        spin += dt * (0.5 + 0.35 * bass + 2.2 * smooth(0, 1, pull))

        moveOn(dt: dt, now: now, isBeat: isBeat && punch > 0.35)
        movePearls(dt: dt, now: now, colors: colors)
    }

    private mutating func enter(_ next: Phase) {
        phase = next
        inPhase = 0
        beatsInPhase = 0
        held = 0
    }

    private mutating func strike(_ strength: Float, at place: SIMD2<Float> = .zero, _ color: SIMD3<Float> = SIMD3(1, 0.62, 0.25)) {
        hits.insert(Hit(place: place, age: 0, strength: strength, color: color), at: 0)
        if hits.count > 16 { hits.removeLast() }
    }

    private mutating func moveOn(dt: Float, now: Double, isBeat: Bool) {
        let isSilent = quiet > 1.2
        hang += ((phase == .pulling && pull > 0.97 ? (quiet > 0.4 ? 0.85 : 0.35) : 0) - hang) * (1 - exp(-dt / 0.35))
        if phase != .pulling, burstAge < 0 { pull = max(0, pull - dt / 1.6) }

        switch phase {
        case .cloud:
            guard heard > 0.15 else { return }
            enter(.gathering)
            gatherStart = now
            landing = beat(after: now + 3.4)

        case .gathering:
            if isSilent {
                opening = max(0, opening - dt * 3)
                if opening == 0 { enter(.cloud) }
                return
            }
            landing = kept(landing)
            opening = max(opening, 4 * Float(1 - (landing - now) / (landing - gatherStart)))
            guard now >= landing else { return }
            opening = 4
            strike(1.05)
            startFlowing(now)

        case .flowing:
            opening = min(6.2, opening + dt)
            if isBeat { strike(0.22 + 0.16 * punch) }
            if isSilent, opening >= 6.2 { return enter(.lifting) }
            nextPearl = kept(nextPearl)
            if let index = pearls.firstIndex(where: { $0.stage == .waiting }), nextPearl - now < 1.2 {
                pearls[index].stage = .falling
                pearls[index].landing = nextPearl
                pearls[index].trail = []
                nextPearl += period * (period < 0.42 ? 8 : 4)
            }
            guard inPhase > 7, burstAge < 0 else { return }
            // Bass that stops dead is the breath before a drop; bass that fades is a longer break.
            if bassGone > 0.4, bass < usualBass - 0.32 || quiet > 0.2 {
                startPulling(over: 1.2)
            } else if bassGone > 1.2 || brightFor > 1 && onsets.count > 6 {
                startPulling(over: 4)
            } else if inPhase > 22, beatsInPhase >= 32, onsets.count > 6 {
                // Nothing stopped for a long while, so it builds by itself and drops on a beat.
                let drop = beat(near: now + max(1, (4.5 / (4 * period)).rounded()) * 4 * period)
                startPulling(over: Float(drop - now))
                dropAt = drop
            }

        case .pulling:
            pull = min(1, pull + dt * pullSpeed)
            if isBeat { strike(0.34 + 0.2 * pull) }
            held = pull >= 1 ? held + dt : 0
            peakTreble = max(peakTreble, treble)
            if bassGone > 0.3, !hadBreak {
                hadBreak = true
                // The breath before a drop is short, so the rest of the way down has to be quick.
                if bass < usualBass - 0.32 || quiet > 0.2 { pullSpeed = max(pullSpeed, (1 - pull) / 0.8) }
            }
            let isBack = bassGone == 0 && sinceAttack < 0.25 && (hadBreak || treble < peakTreble - 0.2)
            // A planned drop is off when the song stops first; it then waits for the song.
            if quiet > 0.3 {
                dropAt = nil
                hadBreak = true
            }
            if let planned = dropAt {
                let drop = kept(planned)
                dropAt = drop
                pullSpeed = (1 - pull) / max(0.02, Float(drop - now))
                if now >= drop { burst(now) }
            } else if isBack {
                if pull > 0.5 { return burst(now) }
                dropAt = beat(after: now + 0.4)
            } else if quiet > 1.6 {
                enter(.lifting)
            } else if held > 4, !hadBreak {
                dropAt = beat(after: now + 0.1)
            } else if held > 22 {
                enter(.flowing)
            }

        case .burst:
            burstAge += dt
            if isBeat { strike(0.30) }
            flowerEnd = kept(flowerEnd)
            flowerProgress = Float((now - flowerStart) / (flowerEnd - flowerStart))
            if flowerProgress >= 1 {
                flower += 1
                flowerProgress = 0
                flowerStart = flowerEnd
                flowerEnd += 4 * beatLength
            }
            let isTired = beatsInPhase >= 64 || inPhase > 45 || inPhase > 14 && bassGone > 1.5
            if isSilent || isTired { enter(.returning) }

        case .returning:
            burstAge += dt
            back = min(1, back + dt / 3)
            if isSilent { lift = min(1, lift + dt / 2.4) }
            guard back >= 1 else { return }
            burstAge = -1
            back = 0
            if lift > 0 { enter(.lifting) } else { startFlowing(now) }

        case .lifting:
            lift = min(1, lift + dt / 2.4)
            guard lift >= 1 else { return }
            opening = 0
            lift = 0
            pull = 0
            resetPearls()
            enter(.cloud)
        }
    }

    /// Long enough for a flower to be seen, whatever the tempo.
    private var beatLength: Double { period < 0.4 ? period * 2 : period }

    private mutating func startPulling(over seconds: Float) {
        pullSpeed = 1 / seconds
        dropAt = nil
        hadBreak = false
        peakTreble = 0
        enter(.pulling)
    }

    private mutating func startFlowing(_ now: Double) {
        resetPearls()
        nextPearl = beat(after: now + 1.8)
        enter(.flowing)
    }

    private mutating func resetPearls() {
        for index in pearls.indices {
            pearls[index].stage = .waiting
            pearls[index].radius = 0
            pearls[index].glow = 0
            pearls[index].trail = []
        }
    }

    private mutating func burst(_ now: Double) {
        burstCount += 1
        burstAge = 0
        back = 0
        pull = 0
        hang = 0
        dropAt = nil
        strike(1.9, SIMD3(1, 0.8, 0.55))
        // The next flower in the row each time, so two drops never look the same.
        flower = (burstCount - 1) * 3
        flowerProgress = 0
        flowerStart = now
        flowerEnd = beat(near: now + 4 * beatLength)
        for index in pearls.indices {
            pearls[index].stage = .hopping
            pearls[index].hop = 0
            pearls[index].hopStart = beat(near: now) + Double(index % 2) * period
            pearls[index].trail = []
        }
        enter(.burst)
    }

    // MARK: - Pearls

    private func slot(_ pearl: Int, _ hop: Int) -> SIMD2<Float> {
        guard hop > 0 else { return .zero }
        let radius: Float = hop % 2 == 1 ? 3.1 : 6.0
        let angle = Float(pearl) * .pi / 3 + Float(hop) * .pi / 6 + 0.2
        return SIMD2(cos(angle), sin(angle)) * radius
    }

    private mutating func movePearls(dt: Float, now: Double, colors: [SIMD3<Float>]) {
        let isFading = 1 - smooth(0, 0.6, max(lift, phase == .returning ? back : 0))
        let hopLength = (period < 0.4 ? 4 : period > 0.75 ? 1 : 2) * period
        for index in pearls.indices {
            var pearl = pearls[index]
            defer { pearls[index] = pearl }
            let radius = Self.rings[index] * (1 - 0.93 * pow(smooth(0, 1, pull), 1.25))
            switch pearl.stage {
            case .waiting:
                continue
            case .falling, .rolling:
                if pearl.stage == .falling {
                    pearl.landing = kept(pearl.landing)
                    let left = Float(pearl.landing - now) / 1.2
                    pearl.lift = 11 * max(0, 1 - (1 - left) * (1 - left))
                    pearl.press = 0
                    if left <= 0 {
                        pearl.stage = .rolling
                        strike(0.62, at: SIMD2(cos(pearl.angle), sin(pearl.angle)) * radius, colors[index])
                    }
                }
                if pearl.stage == .rolling {
                    pearl.angle += dt * 2.5 * pow(radius + 0.25, -1.12) * (1 + 0.5 * pull)
                    pearl.lift = 0
                    pearl.press = 1
                }
                pearl.position = SIMD3(cos(pearl.angle) * radius, 0, sin(pearl.angle) * radius)
                pearl.radius = 0.33 * (1 - 0.75 * smooth(0.6, 1, pull)) * isFading
                pearl.glow = (1 + 0.5 * pull) * (1 - smooth(0.92, 1, pull)) * isFading
            case .hopping:
                var end = kept(pearl.hopStart + hopLength)
                if now >= end {
                    pearl.hop += 1
                    pearl.hopStart = end
                    end += hopLength
                    if isFading > 0.5 { strike(0.40, at: slot(index, pearl.hop), colors[index]) }
                } else if pearl.hop > 0 || now > pearl.hopStart {
                    pearl.hopStart = end - hopLength
                }
                let f = Float(min(1, max(0, (now - pearl.hopStart) / hopLength)))
                let place = slot(index, pearl.hop) * (1 - f) + slot(index, pearl.hop + 1) * f
                pearl.position = SIMD3(place.x, 0, place.y)
                pearl.lift = (pearl.hop == 0 ? 6.2 : 3.3) * 4 * f * (1 - f) * isFading * min(1.4, max(0.6, Float(hopLength)))
                pearl.press = exp(-f * 9) + exp(-(1 - f) * 30)
                pearl.radius = 0.36 * isFading
                pearl.glow = 1.35 * isFading
            }
            pearl.trail.append(SIMD4(pearl.position.x, pearl.lift + pearl.radius * 0.5, pearl.position.z, time))
            let length: Float = pearl.stage == .hopping ? 0.42 : mix(0.9, 0.55, pull)
            pearl.trail.removeAll { $0.w < time - length }
        }
    }
}
