import Accelerate
import Foundation

/// Where the beats fall, on the same clock as CADisplayLink, so a look can move with a beat instead of after it.
struct BeatClock {
    var period: Double
    var anchor: Double
    var number: Int
    /// Which beats carry the snare or clap: 0 for even numbers, 1 for odd.
    var backbeat: Int
}

/// Finds the tempo from the last eight seconds of attacks and keeps a steady count locked to it.
final class TempoTracker {
    private static let hop = 256
    private static let window = 8.0
    private static let slowest = 1.0
    private static let fastest = 0.3

    private var rate = 0.0
    private var low1: Float = 0, low2: Float = 0, mid1: Float = 0, mid2: Float = 0
    private var lowSum: Float = 0, highSum: Float = 0
    private var filled = 0
    private var lastLow: [Float] = [], lastHigh: [Float] = []
    private var attacks: [Float] = []
    private var lowAttacks: [Float] = []
    private var highAttacks: [Float] = []
    private var highLevels: [Float] = []
    private var time = 0.0
    private var sinceUpdate = 0
    private var quiet = 0
    private var disagreements = 0
    private var doubts = 0
    private(set) var clock: BeatClock?

    func process(_ samples: [Float], rate newRate: Double, startingAt start: Double) {
        if newRate != rate || abs(start - (time + Double(filled) / max(1, rate))) > 0.25 { reset(rate: newRate, at: start) }
        // Buffers arrive with some jitter; the sample count is steadier.
        time += (start - (time + Double(filled) / rate)) * 0.05
        let a = Float(1 - exp(-2 * Double.pi * 160 / rate))
        let b = Float(1 - exp(-2 * Double.pi * 2500 / rate))
        for sample in samples {
            low1 += a * (sample - low1)
            low2 += a * (low1 - low2)
            mid1 += b * (sample - mid1)
            let rest = sample - mid1
            mid2 += b * (rest - mid2)
            let high = rest - mid2
            lowSum += low2 * low2
            highSum += high * high
            filled += 1
            if filled == Self.hop { closeHop() }
        }
    }

    private func reset(rate: Double, at start: Double) {
        self.rate = rate
        time = start
        filled = 0
        lowSum = 0; highSum = 0; low1 = 0; low2 = 0; mid1 = 0; mid2 = 0
        lastLow = []; lastHigh = []; attacks = []; lowAttacks = []; highAttacks = []; highLevels = []
        sinceUpdate = 0; quiet = 0
        clock = nil
    }

    private func closeHop() {
        let low = log(lowSum / Float(Self.hop) * 1e4 + 0.05), high = log(highSum / Float(Self.hop) * 1e4 + 0.05)
        let highEnergy = sqrt(highSum / Float(Self.hop))
        quiet = lowSum + highSum < 1e-5 * Float(Self.hop) ? quiet + 1 : 0
        lowSum = 0; highSum = 0; filled = 0
        time += Double(Self.hop) / rate
        // Compared with four hops back, a real attack stands out from the ripple of a bass note.
        let lowRise = lastLow.count == 4 ? max(0, low - lastLow[0]) : 0
        let highRise = lastHigh.count == 4 ? max(0, high - lastHigh[0]) : 0
        lastLow = (lastLow + [low]).suffix(4)
        lastHigh = (lastHigh + [high]).suffix(4)
        lowAttacks.append(min(3, lowRise))
        highAttacks.append(min(3, highRise))
        attacks.append(min(3, lowRise) + 0.6 * min(3, highRise))
        highLevels.append(highEnergy)
        let limit = Int(Self.window * rate) / Self.hop
        if attacks.count > limit {
            attacks.removeFirst()
            lowAttacks.removeFirst()
            highAttacks.removeFirst()
            highLevels.removeFirst()
        }
        if Double(quiet * Self.hop) / rate > 1 { clock = nil }
        sinceUpdate += 1
        if sinceUpdate * Self.hop > Int(rate / 4), Double(attacks.count * Self.hop) / rate > 3 {
            sinceUpdate = 0
            update()
        }
    }

    private func update() {
        let step = Double(Self.hop) / rate
        let count = attacks.count
        // Drums low and high are matched apart, so a busy bass line cannot drown a steady snare and hat.
        let parts = [lowAttacks, highAttacks].compactMap { part -> (values: [Float], power: Float)? in
            let centred = vDSP.add(-vDSP.mean(part), part)
            let power = vDSP.sumOfSquares(centred) / Float(count)
            return power > 1e-4 ? (centred, power) : nil
        }
        guard !parts.isEmpty else { return doubt() }

        let longest = min(count * 2 / 3, Int(Self.slowest * 4 / step) + 2)
        var match = [Float](repeating: 0, count: longest + 1)
        for lag in Int(Self.fastest / step) - 2...longest {
            for part in parts {
                match[lag] += vDSP.dot(part.values[0..<count - lag], part.values[lag..<count]) / Float(count - lag) / part.power
            }
        }
        func strength(_ lag: Double) -> Float {
            let index = Int(lag)
            guard index >= 0, index + 1 <= longest else { return 0 }
            return match[index] + (match[index + 1] - match[index]) * Float(lag - Double(index))
        }

        var best = 0.0, bestScore: Float = 0
        var period = Self.fastest
        while period <= Self.slowest {
            let lag = period / step
            // Three beats on has to match too, or one and a half beats passes for one.
            var score = strength(lag) + 0.7 * strength(lag * 2) + 0.6 * strength(lag * 3) + 0.6 * strength(lag * 4)
            // People tap between about 80 and 160 a minute, given the choice.
            let octaves = log2(period / 0.5)
            score *= Float(exp(-octaves * octaves / 1.6))
            if let clock, abs(period / clock.period - 1) < 0.03 { score *= 1.35 }
            if score > bestScore { best = period; bestScore = score }
            period *= 1.002
        }
        guard bestScore > 0.22 else { return doubt() }

        // Lay the beat over the attacks, newest beats counting most.
        let beats = Int(Double(count) * step / best) - 1
        let slots = Int(best / step)
        guard beats > 2 else { return }
        func fit(_ offset: Double) -> Float {
            var sum: Float = 0, weight: Float = 1
            for beat in 0..<beats {
                let at = Double(count - 1) - offset - Double(beat) * best / step
                let index = Int(at)
                guard index > 0, index + 1 < count else { continue }
                sum += weight * (attacks[index] + (attacks[index + 1] - attacks[index]) * Float(at - Double(index)))
                weight *= 0.93
            }
            return sum
        }
        var bestOffset = 0.0, bestFit: Float = -1
        // An attack is measured against four hops earlier, so it shows about two hops after it happened.
        let delay = 2 * step
        for slot in 0..<slots {
            var value = fit(Double(slot) - 1) * 0.25 + fit(Double(slot)) * 0.5 + fit(Double(slot) + 1) * 0.25
            if let clock {
                let away = (time - Double(slot) * step - delay - clock.anchor) / best
                if abs(away - away.rounded()) < 0.1 { value *= 1.2 }
            }
            if value > bestFit { bestFit = value; bestOffset = Double(slot) }
        }
        let seen = time - bestOffset * step - delay
        doubts = 0

        guard var clock, abs(best / clock.period - 1) < 0.03 else {
            // A new tempo has to hold for a moment before it takes over from one that was working.
            disagreements += 1
            if clock == nil || disagreements > 7 { start(period: best, at: seen, step: step) }
            return
        }
        let passed = ((seen - clock.anchor) / clock.period).rounded()
        let error = seen - (clock.anchor + passed * clock.period)
        if abs(error) > clock.period * 0.15 {
            disagreements += 1
            if disagreements > 4 { start(period: best, at: seen, step: step) }
            return
        }
        disagreements = 0
        clock.anchor += passed * clock.period + error * 0.3
        clock.number += Int(passed)
        clock.period += (best - clock.period) * 0.2
        clock.backbeat = backbeat(clock, step: step)
        self.clock = clock
    }

    private func start(period: Double, at anchor: Double, step: Double) {
        disagreements = 0
        var next = BeatClock(period: period, anchor: anchor, number: 0, backbeat: 1)
        next.backbeat = backbeat(next, step: step)
        clock = next
    }

    private func doubt() {
        doubts += 1
        if doubts > 12 { clock = nil }
    }

    private func backbeat(_ clock: BeatClock, step: Double) -> Int {
        var sums: [Float] = [0, 0]
        for beat in 0..<Int(Double(attacks.count) * step / clock.period) - 1 {
            let at = attacks.count - 1 - Int((time - (clock.anchor - Double(beat) * clock.period)) / step - 2)
            guard at > 3, at + 3 < highLevels.count else { continue }
            sums[abs(clock.number - beat) % 2] += highLevels[at...at + 3].max() ?? 0
        }
        // Only a clear difference moves it, so it does not flip about in even patterns.
        let current = clock.backbeat
        return sums[1 - current] > sums[current] * 1.15 ? 1 - current : current
    }
}
