import Foundation
import simd

/// Must match `Palace` in PalaceShader.swift.
struct PalaceUniforms {
    var figure = SIMD4<Float>.zero
    /// Axis x and y, angle, and how far the shaft has been carried up since the fall went on.
    var turn = SIMD4<Float>.zero
    /// The way the other shaft leads off, and how far this one has parted for it.
    var cross = SIMD4<Float>.zero
    var bend = SIMD2<Float>.zero
    var travel: Float = 0
    var speed: Float = 0
    var stream: Float = 1
    var firstLevel: Float = 0
    var scatter: Float = 0
    var distance: Float = 15
    var pivot: Float = 0
    var crossPivot: Float = 0
    var wind: Float = 0
    var grow: Float = 1
}

struct PalaceFrame {
    struct Shaft {
        var uniforms: PalaceUniforms
        var rooms: [SIMD4<Float>]
    }
    /// The one being fallen through first; a second only while the palace turns.
    var shafts: [Shaft]
}

/// One endless way down, with the blocks around it.
private struct PalaceShaft {
    private struct Room {
        var turn: Float
        var from: Float
        var to: Float
        var progress: Float = 1
        var door: Float
        var doorGoal: Float
        var seed: Float
    }

    private(set) var travel = Double.random(in: 0...2000)
    private var rooms: [Room] = (0..<PalaceMotion.columns * PalaceMotion.levels).map { _ in Self.makeRoom() }
    private var laps = [Int](repeating: .min, count: PalaceMotion.levels)
    private var opening = [Float](repeating: 0, count: PalaceMotion.levels)

    private static func makeRoom() -> Room {
        // Half the blocks stand upright, the rest lie on their sides or hang upside down.
        let turn = (Bool.random() ? 0 : Float(Int.random(in: 1...3))) * .pi / 2
        let door: Float = Float.random(in: 0...1) < 0.6 ? 1 : 0
        return Room(turn: turn, from: turn, to: turn, door: door, doorGoal: door, seed: Float.random(in: 0.001...0.999))
    }

    mutating func advance(by distance: Float, dt: Float, turning: Float, growing: Float) {
        travel += Double(distance)
        for slot in laps.indices {
            // A level that has passed the camera comes back at the bottom as somewhere new.
            let lap = Int(((travel - Double(slot) * PalaceMotion.roomSize - PalaceMotion.roomSize * 1.5) / PalaceMotion.shaftLength).rounded(.up))
            if lap != laps[slot] {
                laps[slot] = lap
                // The way down narrows to a canyon and opens into halls, over and over.
                let depth = Float(lap * PalaceMotion.levels + slot)
                opening[slot] = 30 * pow(max(0, sin(depth * 0.16)), 2) - 3
                for column in 0..<PalaceMotion.columns { rooms[slot * PalaceMotion.columns + column] = Self.makeRoom() }
            }
        }
        for index in rooms.indices {
            if rooms[index].progress >= 1, Float.random(in: 0...1) < turning {
                rooms[index].from = rooms[index].to
                rooms[index].to += (Bool.random() ? 1 : -1) * .pi / 2
                rooms[index].progress = 0
            }
            if Float.random(in: 0...1) < growing { rooms[index].doorGoal = 1 - rooms[index].doorGoal }
            rooms[index].progress = min(1, rooms[index].progress + dt / 0.3)
            let p = rooms[index].progress
            rooms[index].turn = rooms[index].from + (rooms[index].to - rooms[index].from) * PalaceMotion.smooth(p)
            rooms[index].door += (rooms[index].doorGoal - rooms[index].door) * (1 - exp(-dt / 0.1))
        }
    }

    func frame(_ shared: PalaceUniforms) -> PalaceFrame.Shaft {
        var uniforms = shared
        let levels = PalaceMotion.levels
        uniforms.travel = Float(travel.truncatingRemainder(dividingBy: PalaceMotion.shaftLength))
        uniforms.firstLevel = Float(((Int(((travel - 21) / PalaceMotion.roomSize).rounded(.up)) % levels) + levels) % levels)
        let data = rooms.enumerated().map { index, room -> SIMD4<Float> in
            // A turning block slides out first so its corners clear the neighbours.
            let push = 5.5 * 4 * room.progress * (1 - room.progress) - opening[index / PalaceMotion.columns]
            return SIMD4(room.turn, push, room.door, room.seed)
        }
        return PalaceFrame.Shaft(uniforms: uniforms, rooms: data)
    }
}

/// The endless fall, and every so often the Turn: time hangs, the camera moves in, the palace swings a quarter
/// round its runner, and the fall goes on through a way that was a wall a moment ago.
struct PalaceMotion {
    static let columns = 12
    static let levels = 20
    static let parts = 24
    fileprivate static let roomSize = 14.0
    fileprivate static let shaftLength = 280.0

    private enum Stage { case falling, hanging, turning, leaving }

    private var shaft = PalaceShaft()
    private var next: PalaceShaft?
    private var stage = Stage.falling
    private var stageTime: Float = 0
    private var stageBeats = 0
    private var heading = SIMD2<Float>(1, 0)
    private var parting: Float = 0
    private var turned: Float = 0
    private var pivot: Float = 0
    private var left: Float = 0
    private var flow: Float = 1
    private var shake: Float = 0
    private var steady: Float = 1

    /// Runs slow while time hangs; everything that flutters follows it.
    private(set) var clock: Float = 0
    private(set) var roll: Float = 0
    private(set) var fov: Float = 76
    private(set) var bars: Float = 0
    private(set) var blur: Float = 0
    private(set) var jolt = SIMD2<Float>.zero
    /// How many ways the fall has taken, for colours that change with it.
    private(set) var turns = 0

    private var wind: Float = 0
    private var speed: Float = 24
    private var tumble: Float = 0
    private var beats = 0
    private var sinceShot: Float = 0
    private var shot = 0
    private var distance: Float = 15
    private var distanceSpeed: Float = 0
    private var lean: Float = 0
    private var bank: Float = 0
    private var side: Float = 1
    private var swing: Float = 0
    private var swingSpeed: Float = 0
    private var surge: Float = 0
    private var scatter: Float = 0

    fileprivate static func smooth(_ p: Float) -> Float { p * p * p * (p * (p * 6 - 15) + 10) }

    /// `isSwing` comes a moment before the beat so the palace arrives on it; `isBeat` is the beat itself.
    mutating func advance(dt: Float, bass: Float, level: Float, kick: Float, period: Float,
                          isSwing: Bool, isBeat: Bool, isBackbeat: Bool) -> PalaceFrame {
        func ease(_ value: inout Float, to goal: Float, over seconds: Float) {
            value += (goal - value) * (1 - exp(-dt / seconds))
        }
        direct(dt: dt, level: level, period: period, isBeat: isBeat)
        let isFalling = stage == .falling || stage == .leaving

        ease(&flow, to: isFalling ? 1 : 0.035, over: isFalling ? 0.1 : 0.22)
        clock += dt * flow
        ease(&speed, to: 34 + bass * 60 + level * 36, over: 0.5)
        if isBeat && isFalling { surge = max(surge, 55 * (0.4 + bass)) }
        surge *= exp(-dt / (surge > 100 ? 0.5 : 0.16))
        let pace = (speed + surge) * flow
        wind = (wind + dt * pace).truncatingRemainder(dividingBy: Float(Self.shaftLength))

        // The whole palace swings from side to side, reaching the far side on the beat.
        ease(&steady, to: stage == .falling ? 1 : 0, over: 0.25)
        if isSwing { side = -side }
        for _ in 0..<4 {
            let step = dt / 4
            swingSpeed += ((side * (0.75 + 0.5 * min(1, bass * 1.4)) - swing) * 420 - swingSpeed * 30) * step
            swing += swingSpeed * step
        }
        let sway = swing * steady
        // Falling, there is no up: the view tilts with each swing and tumbles slowly all the while.
        tumble += dt * 0.16 * (0.25 + 0.75 * flow)
        roll = tumble - 0.16 * sway
        // It also dips and climbs slowly, so no two swings lead to the same place.
        let bend = onWorld(SIMD2(sway * 0.0021, 0.0005 * steady * sin(clock * 0.37)))

        if isBeat { scatter = 1 }
        scatter *= exp(-dt / 0.22)

        // A new shot every eight beats: close on the runner, then far enough to lose them in the palace.
        sinceShot += dt
        if stage == .falling, (isBeat && beats % 8 == 0) || sinceShot > 9 {
            shot = (shot + 1) % 6
            sinceShot = 0
        }
        let goal: Float
        switch stage {
        case .falling: goal = [15, 7, 28, 10, 36, 8][shot]
        case .hanging: goal = max(5.8, 7.4 - stageTime * 0.4)
        case .turning: goal = 8
        case .leaving: goal = 32
        }
        let pull: Float = stage == .hanging ? 14 : 9
        for _ in 0..<4 {
            let step = dt / 4
            distanceSpeed += ((goal - distance) * pull - distanceSpeed * 2 * pull.squareRoot()) * step
            distance += distanceSpeed * step
        }
        switch stage {
        case .falling: ease(&fov, to: 76, over: 0.8)
        case .hanging: ease(&fov, to: 50, over: 0.7)
        case .turning: ease(&fov, to: 82, over: 0.35)
        case .leaving: ease(&fov, to: 98, over: 0.18)
        }
        ease(&bars, to: isFalling ? 0 : 1, over: 0.3)
        ease(&blur, to: stage == .turning ? 0.09 : min(0.12, pace * 0.0008), over: 0.08)
        shake *= exp(-dt / 0.3)
        jolt = SIMD2(sin(clock * 47), cos(clock * 39)) * shake * 0.5

        // While time hangs the runner rights themself, then dives after the way the palace opened.
        let way = SIMD2(heading.x * cos(roll) + heading.y * sin(roll), -heading.x * sin(roll) + heading.y * cos(roll))
        let isDiving = stage == .turning || stage == .leaving
        ease(&lean, to: stage == .hanging ? -0.5 : isDiving ? 0.3 : 0.05 * sin(clock * 0.9), over: 0.4)
        ease(&bank, to: stage == .hanging ? 0.15 * way.x : isDiving ? 0.5 * way.x : 0.12 * sway, over: isFalling ? 0.12 : 0.35)

        let step = dt * pace
        if var other = next {
            // During the turn both ways are there; once it is done only the new one is fallen through.
            shaft.advance(by: stage == .leaving ? 0 : step, dt: dt, turning: 0, growing: 0)
            other.advance(by: stage == .leaving ? step : 0, dt: dt, turning: isBeat && stage == .leaving ? 0.3 : 0,
                          growing: isBackbeat && stage == .leaving ? 0.45 : 0)
            next = other
            if stage == .leaving { left += step }
        } else {
            shaft.advance(by: step, dt: dt, turning: isBeat ? 0.24 : 0, growing: isBackbeat ? 0.45 : 0)
        }

        var shared = PalaceUniforms()
        // The runner hangs almost still and only leans into the turn; the palace does the moving.
        let place = onWorld(SIMD2(0.35 * sway, (-1 + 0.2 * sin(clock * 0.8)) * min(1, distance / 12) * (1 - bars) + 0.12 * bars))
        shared.figure = SIMD4(place.x, place.y, bank, lean)
        shared.bend = bend
        shared.speed = pace
        shared.scatter = scatter * flow
        shared.distance = distance
        shared.wind = wind
        shared.stream = (0.8 + speed / 110 + 0.35 * kick) * (0.45 + 0.55 * flow)
        guard let next else { return PalaceFrame(shafts: [shaft.frame(shared)]) }

        // A quarter turn about this axis carries the new way from the side to straight ahead.
        let axis = SIMD2(-heading.y, heading.x)
        var old = shared, new = shared
        old.turn = SIMD4(axis.x, axis.y, turned * .pi / 2, left)
        old.cross = SIMD4(heading.x, heading.y, 0, parting)
        old.pivot = pivot
        old.crossPivot = pivot
        new.turn = SIMD4(axis.x, axis.y, (turned - 1) * .pi / 2, 0)
        new.cross = SIMD4(-heading.x, -heading.y, 0, 1)
        new.pivot = pivot
        new.crossPivot = pivot + left
        new.grow = parting
        return PalaceFrame(shafts: [shaft.frame(old), next.frame(new)])
    }

    private func onWorld(_ v: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2(v.x * cos(roll) - v.y * sin(roll), v.x * sin(roll) + v.y * cos(roll))
    }

    /// Moves the Turn along, always changing scene on a beat when there is one.
    private mutating func direct(dt: Float, level: Float, period: Float, isBeat: Bool) {
        stageTime += dt
        if isBeat {
            beats += 1
            stageBeats += 1
        }
        let isFast = period < 0.45
        switch stage {
        case .falling:
            let isDue = isBeat && stageBeats >= (turns == 0 ? 16 : isFast ? 48 : 32)
            guard isDue || stageTime > 26, level > 0.03 else { return }
            next = PalaceShaft()
            heading = [SIMD2(1, 0), SIMD2(0, 1), SIMD2(-1, 0), SIMD2(0, -1)].randomElement()!
            parting = 0
            turned = 0
            left = 0
            enter(.hanging)
        case .hanging:
            parting = Self.smooth(min(1, max(0, stageTime - 0.35) / 1.1))
            guard stageTime > 1.6, isBeat && stageBeats >= (isFast ? 8 : 4) || stageTime > 3.6 else { return }
            pivot = -distance
            turns += 1
            enter(.turning)
        case .turning:
            let p = min(1, stageTime / min(1.3, max(0.8, period * 2)))
            turned = Self.smooth(p)
            guard p >= 1 else { return }
            surge = 190
            shake = 1
            enter(.leaving)
        case .leaving:
            guard left > 150, let next else { return }
            shaft = next
            self.next = nil
            sinceShot = 0
            shot = 2
            enter(.falling)
        }
    }

    private mutating func enter(_ stage: Stage) {
        self.stage = stage
        stageTime = 0
        stageBeats = 0
        if stage == .hanging { pivot = -7 }
    }
}
