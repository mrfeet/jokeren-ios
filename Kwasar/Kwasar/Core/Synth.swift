import Foundation

/// Makes all sound from short wave forms, like the sound chips in the cartridges of the eighties.
enum Synth {
    static let rate = 22_050.0

    enum Effect: CaseIterable { case shot, laser, hit, blast, capsule, powerUp, shield, lost, boss, victory }

    static func render(_ effect: Effect) -> [Float] {
        switch effect {
        case .shot: sweep(0.07, from: 1500, to: 500, volume: 0.10)
        case .laser: sweep(0.2, from: 2200, to: 700, volume: 0.10)
        case .hit: sweep(0.04, from: 900, to: 700, volume: 0.14)
        case .blast: noise(0.28, pitch: 5000, volume: 0.32)
        case .capsule: notes([76, 81, 88], 0.05, volume: 0.22)
        case .powerUp: notes([64, 69, 73, 76, 81], 0.05, volume: 0.26)
        case .shield: sweep(0.18, from: 300, to: 900, volume: 0.24)
        case .lost: noise(0.9, pitch: 2600, volume: 0.5)
        case .boss: notes([45, 51, 45, 51, 45, 51], 0.16, volume: 0.34)
        case .victory: notes([69, 73, 76, 81, 76, 81, 85, 88], 0.13, volume: 0.3)
        }
    }

    private static func frequency(_ note: Int) -> Double { 440 * pow(2, Double(note - 69) / 12) }

    private static func sweep(_ length: Double, from: Double, to: Double, volume: Double) -> [Float] {
        var phase = 0.0
        let count = Int(length * rate)
        return (0..<count).map { index in
            let t = Double(index) / Double(count)
            phase += (from + (to - from) * t) / rate
            return Float((phase.truncatingRemainder(dividingBy: 1) < 0.5 ? 1 : -1) * volume * (1 - t))
        }
    }

    private static func noise(_ length: Double, pitch: Double, volume: Double) -> [Float] {
        var random = Random(seed: 5), value = 0.0, phase = 0.0
        let count = Int(length * rate)
        return (0..<count).map { index in
            let t = Double(index) / Double(count)
            phase += pitch * (1 - t * 0.8) / rate
            if phase >= 1 { phase -= 1; value = random.next(in: -1...1) }
            return Float(value * volume * (1 - t) * (1 - t))
        }
    }

    private static func notes(_ list: [Int], _ length: Double, volume: Double) -> [Float] {
        var out = [Float](repeating: 0, count: Int(Double(list.count) * length * rate) + 1)
        for (index, note) in list.enumerated() {
            add(note, at: Double(index) * length, length: length, volume: volume, wave: lead, to: &out)
        }
        return out
    }

    // Wave tables of 32 steps.
    private static let lead: [Double] = (0..<32).map { $0 < 12 ? 0.9 : -0.55 }
    private static let bass: [Double] = (0..<32).map { index in
        let x = Double(index) / 32 * 2 * .pi
        return (sin(x) + sin(2 * x) * 0.5 + sin(3 * x) * 0.3) / 1.5
    }

    private static func add(_ note: Int, at start: Double, length: Double, volume: Double, wave: [Double], to out: inout [Float]) {
        let first = Int(start * rate), count = Int(length * rate), pitch = frequency(note)
        for index in 0..<count where first + index < out.count {
            let t = Double(index) / rate
            let fade = min(1, t * 200) * min(1, (length - t) * 100) * (1 - 0.6 * t / length)
            let step = Int(t * pitch * 32) % 32
            out[first + index] += Float(wave[step] * volume * fade)
        }
    }

    /// An own tune of sixteen bars that can be repeated without a gap.
    static func music() -> [Float] {
        let sixteenth = 60.0 / 150 / 4
        let bar = sixteenth * 16
        // The root of every bar, and the melody as (sixteenth, note, length).
        let roots = [45, 45, 41, 43, 45, 45, 41, 40, 38, 38, 45, 45, 41, 43, 40, 40]
        let tune: [[(Int, Int, Int)]] = [
            [(0, 69, 3), (3, 72, 3), (6, 76, 6), (12, 74, 2), (14, 72, 2)],
            [(0, 71, 3), (3, 72, 3), (6, 69, 8)],
            [(0, 69, 3), (3, 72, 3), (6, 77, 6), (12, 76, 2), (14, 74, 2)],
            [(0, 74, 3), (3, 71, 3), (6, 67, 4), (10, 71, 4)],
            [(0, 69, 3), (3, 72, 3), (6, 76, 6), (12, 79, 4)],
            [(0, 81, 6), (6, 79, 3), (9, 76, 6)],
            [(0, 77, 3), (3, 76, 3), (6, 74, 3), (9, 72, 3), (12, 69, 4)],
            [(0, 71, 6), (6, 68, 6), (12, 64, 4)],
            [(0, 74, 4), (4, 77, 4), (8, 81, 6)],
            [(0, 79, 3), (3, 77, 3), (6, 74, 8)],
            [(0, 72, 4), (4, 76, 4), (8, 81, 6)],
            [(0, 79, 3), (3, 76, 3), (6, 72, 8)],
            [(0, 69, 3), (3, 72, 3), (6, 77, 8)],
            [(0, 79, 3), (3, 77, 3), (6, 74, 8)],
            [(0, 76, 4), (4, 80, 4), (8, 83, 8)],
            [(0, 80, 4), (4, 76, 4), (8, 71, 4), (12, 68, 4)],
        ]
        var out = [Float](repeating: 0, count: Int(bar * Double(roots.count) * rate))
        let drum = noise(0.07, pitch: 6000, volume: 0.12), kick = sweep(0.09, from: 160, to: 50, volume: 0.22)
        for (index, root) in roots.enumerated() {
            let start = Double(index) * bar
            for step in 0..<8 {
                add(root - 12 + (step % 4 == 3 ? 12 : 0), at: start + Double(step * 2) * sixteenth, length: sixteenth * 1.8,
                    volume: 0.24, wave: bass, to: &out)
            }
            for (step, note, length) in tune[index] {
                add(note, at: start + Double(step) * sixteenth, length: Double(length) * sixteenth, volume: 0.11, wave: lead, to: &out)
            }
            for beat in 0..<4 {
                mix(kick, at: start + Double(beat * 4) * sixteenth, into: &out)
                mix(drum, at: start + Double(beat * 4 + 2) * sixteenth, into: &out)
            }
        }
        return out
    }

    private static func mix(_ sound: [Float], at start: Double, into out: inout [Float]) {
        let first = Int(start * rate)
        for index in sound.indices where first + index < out.count { out[first + index] += sound[index] }
    }
}
