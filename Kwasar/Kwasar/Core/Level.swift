import Foundation

struct Vec: Equatable {
    var x = 0.0, y = 0.0
    init(_ x: Double = 0, _ y: Double = 0) { self.x = x; self.y = y }
    var length: Double { (x * x + y * y).squareRoot() }
    static func + (a: Vec, b: Vec) -> Vec { Vec(a.x + b.x, a.y + b.y) }
    static func - (a: Vec, b: Vec) -> Vec { Vec(a.x - b.x, a.y - b.y) }
    static func * (a: Vec, k: Double) -> Vec { Vec(a.x * k, a.y * k) }
    static func += (a: inout Vec, b: Vec) { a = a + b }
}

/// A small seeded generator, so that a level always plays the same way.
struct Random {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    /// A number from 0 up to 1.
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 33) / Double(1 << 31)
    }
    mutating func next(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + next() * (range.upperBound - range.lowerBound)
    }
}

/// Sizes of the playing field. The height is fixed; the width follows the shape of the screen.
enum Field {
    static let height = 192.0
    /// The power bar lies below this line.
    static let bottom = 14.0
    static let tile = 8.0
}

struct Level {
    enum Kind: Equatable {
        /// A row of jellies that wave up and down. Shooting all of them leaves a capsule.
        case swarm(y: Double, count: Int, wave: Double)
        /// Flies at the ship. A carrier always leaves a capsule.
        case hunter(y: Double, carrier: Bool)
        case turret(ceiling: Bool)
    }
    struct Spawn { let x: Double; let kind: Kind }

    /// Where the scrolling stops and the boss appears.
    let length: Double
    let spawns: [Spawn]
    /// Scroll positions where the MSX mode restarts after losing a ship.
    let checkpoints: [Double]
    /// Height in tiles, per column of one tile wide.
    private let floor: [Int], ceiling: [Int]

    func floorY(at x: Double) -> Double { Field.bottom + Double(tiles(floor, x)) * Field.tile }
    func ceilingY(at x: Double) -> Double { Field.height - Double(tiles(ceiling, x)) * Field.tile }
    private func tiles(_ list: [Int], _ x: Double) -> Int {
        let column = Int((x / Field.tile).rounded(.down))
        return list.indices.contains(column) ? list[column] : 0
    }

    static let first: Level = {
        let length = 3200.0
        // x, floor and ceiling in tiles. In between, the ground rises or falls evenly.
        let shape: [(Double, Double, Double)] = [
            (0, 0, 0), (560, 0, 0), (620, 2, 0), (900, 3, 0), (980, 5, 0), (1080, 2, 0), (1200, 2, 2),
            (1400, 4, 3), (1480, 2, 5), (1600, 6, 2), (1720, 3, 3), (1860, 2, 6), (1980, 5, 3), (2100, 2, 2),
            (2300, 1, 1), (2420, 4, 4), (2560, 5, 4), (2700, 3, 5), (2820, 2, 2), (2960, 1, 0), (3060, 0, 0),
        ]
        var random = Random(seed: 7)
        var floor: [Int] = [], ceiling: [Int] = []
        for column in 0..<Int((length + 600) / Field.tile) {
            let x = Double(column) * Field.tile
            var here = (0.0, 0.0)
            if let next = shape.firstIndex(where: { $0.0 > x }), next > 0 {
                let a = shape[next - 1], b = shape[next], t = (x - a.0) / (b.0 - a.0)
                here = (a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t)
            }
            // A little roughness, but never ground where the shape has none.
            func rough(_ h: Double) -> Int { h < 0.5 ? 0 : max(1, Int((h + random.next(in: -0.4...0.4)).rounded())) }
            floor.append(rough(here.0)); ceiling.append(rough(here.1))
        }

        let plan: [(Double, Kind)] = [
            (480, .swarm(y: 130, count: 5, wave: 18)),
            (620, .swarm(y: 65, count: 5, wave: 18)),
            (760, .hunter(y: 100, carrier: true)),
            (800, .turret(ceiling: false)),
            (880, .swarm(y: 140, count: 5, wave: 24)),
            (900, .turret(ceiling: false)),
            (1000, .hunter(y: 150, carrier: false)),
            (1030, .hunter(y: 80, carrier: true)),
            (1110, .turret(ceiling: false)),
            (1160, .swarm(y: 110, count: 6, wave: 30)),
            (1280, .turret(ceiling: true)),
            (1330, .hunter(y: 100, carrier: true)),
            (1390, .turret(ceiling: false)),
            (1470, .swarm(y: 90, count: 5, wave: 14)),
            (1500, .turret(ceiling: true)),
            (1620, .turret(ceiling: false)),
            (1660, .hunter(y: 120, carrier: true)),
            (1700, .hunter(y: 90, carrier: false)),
            (1740, .turret(ceiling: true)),
            (1800, .swarm(y: 95, count: 6, wave: 18)),
            (1880, .turret(ceiling: false)),
            (1990, .turret(ceiling: true)),
            (2020, .hunter(y: 110, carrier: true)),
            (2130, .swarm(y: 130, count: 5, wave: 20)),
            (2190, .swarm(y: 70, count: 5, wave: 20)),
            (2300, .hunter(y: 140, carrier: false)),
            (2330, .hunter(y: 100, carrier: true)),
            (2360, .hunter(y: 60, carrier: false)),
            (2440, .turret(ceiling: false)),
            (2470, .turret(ceiling: true)),
            (2540, .swarm(y: 100, count: 6, wave: 12)),
            (2600, .turret(ceiling: false)),
            (2660, .hunter(y: 105, carrier: true)),
            (2720, .turret(ceiling: true)),
            (2760, .turret(ceiling: false)),
            (2860, .swarm(y: 120, count: 6, wave: 30)),
            (2940, .hunter(y: 60, carrier: true)),
            (3000, .hunter(y: 140, carrier: true)),
            (3080, .swarm(y: 100, count: 6, wave: 40)),
        ]
        return Level(length: length, spawns: plan.map { Spawn(x: $0.0, kind: $0.1) },
                     checkpoints: [0, 1000, 2050, 2900], floor: floor, ceiling: ceiling)
    }()

    private init(length: Double, spawns: [Spawn], checkpoints: [Double], floor: [Int], ceiling: [Int]) {
        self.length = length; self.spawns = spawns; self.checkpoints = checkpoints
        self.floor = floor; self.ceiling = ceiling
    }
}
