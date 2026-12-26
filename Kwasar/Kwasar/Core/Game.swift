import Foundation

enum Mode: String, CaseIterable {
    /// Losing a ship costs part of the power-ups, and the game goes on where it was.
    case normal
    /// Losing a ship costs everything, and sends you back to the last checkpoint.
    case msx
}

enum PowerUp: Int, CaseIterable {
    case speed, missile, double, laser, drone, shield
    var label: String {
        switch self {
        case .speed: "SNEL"
        case .missile: "RAKET"
        case .double: "DUBBEL"
        case .laser: "LASER"
        case .drone: "DRONE"
        case .shield: "SCHILD"
        }
    }
}

/// Things that happened during a step, for the sound and the explosions.
enum GameEvent: Equatable {
    case shot, laser, hit(Vec), blast(Vec, big: Bool), capsule, powerUp, shieldHit, shipLost(Vec)
    case bossArrives, bossDown(Vec), points(Vec, Int)
}

/// What the player asks for during one step.
struct Input {
    /// How far the finger moved, in field units.
    var drag = Vec()
    /// Direction of a controller or the keyboard, from -1 to 1.
    var stick = Vec()
}

/// The rules of the game, without any drawing, sound or iOS.
final class Game {
    static let step = 1.0 / 120
    static let shipSize = Vec(24, 11)
    static let maxSpeed = 5, maxDrones = 2, shieldStrength = 3

    enum Weapon { case single, double, laser }
    enum Phase: Equatable { case playing, lost(Double), over, won }

    struct Ship {
        var position = Vec(60, 104)
        var speed = 0
        var missile = false
        var weapon = Weapon.single
        var drones = 0
        var shield = 0
        /// Seconds during which nothing can hit the ship.
        var safe = 2.0
        /// Up, level or down, for the picture.
        var tilt = 0.0
    }
    struct Shot {
        enum Kind { case normal, up, laser, missile }
        var kind: Kind
        var position: Vec
        var struck: Set<Int> = []
        var halfWidth: Double { kind == .laser ? 20 : 4 }
        var damage: Int { kind == .laser || kind == .missile ? 2 : 1 }
    }
    struct Enemy {
        enum Kind: Equatable { case jelly, hunter, carrier, turret(ceiling: Bool) }
        let id: Int
        let kind: Kind
        var position: Vec
        var health: Int
        var baseY = 0.0, wave = 0.0, formation: Int?
        var age = 0.0, reload = 1.0, flash = 0.0
        var size: Vec {
            switch kind {
            case .jelly: Vec(12, 11)
            case .hunter, .carrier: Vec(16, 10)
            case .turret: Vec(14, 10)
            }
        }
    }
    struct Bullet { var position: Vec; var velocity: Vec }
    struct Boss {
        static let plateCount = 6, coreHealth = 60, radius = 14.0, orbit = 27.0
        var position: Vec
        var plates = Array(repeating: 8, count: Boss.plateCount)
        var health = Boss.coreHealth
        var age = 0.0, angle = 0.0, aim = 2.0, ring = 4.0, flash = 0.0
        func platePosition(_ index: Int) -> Vec {
            let a = angle + Double(index) / Double(Self.plateCount) * 2 * .pi
            return position + Vec(cos(a), sin(a)) * Self.orbit
        }
    }

    let mode: Mode
    let level: Level
    /// Width of the field; follows the screen.
    var width: Double
    /// Room on the left that a notch may cover.
    var leftInset = 0.0
    /// For tests and pictures: the ship cannot be hit.
    var invincible = false

    private(set) var phase = Phase.playing
    private(set) var ship = Ship()
    private(set) var lives = 3
    private(set) var score = 0
    private(set) var scroll = 0.0
    private(set) var time = 0.0
    /// The slot of the power bar that is lit.
    private(set) var slot: PowerUp?
    private(set) var shots: [Shot] = []
    private(set) var enemies: [Enemy] = []
    private(set) var bullets: [Bullet] = []
    private(set) var capsules: [Vec] = []
    private(set) var boss: Boss?
    private var events: [GameEvent] = []

    private var nextSpawn = 0, nextID = 0
    private var formations: [Int: Int] = [:]
    private var trail: [Vec] = []
    private var pendingDrag = Vec()
    private var gunReload = 0.0, missileReload = 0.0
    private let scrollSpeed = 36.0
    private var bulletSpeed: Double { mode == .msx ? 88 : 68 }

    init(mode: Mode, width: Double, level: Level = .first) {
        self.mode = mode; self.width = width; self.level = level
        fillTrail()
    }

    func takeEvents() -> [GameEvent] {
        defer { events.removeAll(keepingCapacity: true) }
        return events
    }

    /// Forgets the part of a drag that the ship has not flown yet, when the finger lifts.
    func endDrag() { pendingDrag = Vec() }

    var dronePositions: [Vec] {
        (0..<ship.drones).map { trail[min(trail.count - 1, ($0 + 1) * Self.trailGap)] }
    }
    private static let trailGap = 22

    // MARK: Power-ups

    func canUse(_ power: PowerUp) -> Bool {
        switch power {
        case .speed: ship.speed < Self.maxSpeed
        case .missile: !ship.missile
        case .double: ship.weapon != .double
        case .laser: ship.weapon != .laser
        case .drone: ship.drones < Self.maxDrones
        case .shield: ship.shield < Self.shieldStrength
        }
    }

    /// Uses the lit slot. Nothing happens, and nothing is lost, if the ship already has it.
    @discardableResult
    func usePower() -> Bool {
        guard phase == .playing, let power = slot, canUse(power) else { return false }
        switch power {
        case .speed: ship.speed += 1
        case .missile: ship.missile = true
        case .double: ship.weapon = .double
        case .laser: ship.weapon = .laser
        case .drone: ship.drones += 1
        case .shield: ship.shield = Self.shieldStrength
        }
        slot = nil
        events.append(.powerUp)
        return true
    }

    func collectCapsule() {
        slot = PowerUp(rawValue: ((slot?.rawValue ?? -1) + 1) % PowerUp.allCases.count)
        score += 100
        events.append(.capsule)
    }

    // MARK: One step

    func update(_ input: Input) {
        let dt = Self.step
        time += dt
        switch phase {
        case .over: return
        case .won:
            scroll += scrollSpeed * dt
            moveShip(input, dt)
            return
        case .lost(let left):
            if left <= dt { restart() } else { phase = .lost(left - dt) }
        case .playing:
            moveShip(input, dt)
            fire(dt)
        }
        guard phase != .over else { return }

        var moved = 0.0
        if scroll < level.length {
            moved = min(scrollSpeed * dt, level.length - scroll)
            scroll += moved
        } else if boss == nil, enemies.isEmpty {
            boss = Boss(position: Vec(width + 50, 118))
            events.append(.bossArrives)
        }
        spawn()
        moveShots(dt)
        moveEnemies(dt, moved)
        moveBoss(dt)
        moveBullets(dt)
        moveCapsules(dt, moved)
        if phase == .playing { checkShip() }
    }

    private func moveShip(_ input: Input, _ dt: Double) {
        let speed = 62 + Double(ship.speed) * 24
        // A finger may run ahead of the ship, but not so far that it keeps flying long afterwards.
        pendingDrag += input.drag
        let ahead = pendingDrag.length
        if ahead > 30 { pendingDrag = pendingDrag * (30 / ahead) }

        var move = Vec()
        if input.stick.length > 0.15 {
            move = input.stick * (speed * dt / max(1, input.stick.length))
        } else if pendingDrag.length > 0 {
            move = pendingDrag * min(1, speed * dt / pendingDrag.length)
            pendingDrag = pendingDrag - move
        }
        let old = ship.position
        ship.position.x = min(max(old.x + move.x, leftInset + 14), width - 14)
        ship.position.y = min(max(old.y + move.y, Field.bottom + 6), Field.height - 6)
        let vertical = max(-1, min(1, move.y / (speed * dt)))
        ship.tilt += (vertical - ship.tilt) * min(1, dt * 14)
        // The drones only follow while the ship moves, so you can park them.
        if (ship.position - old).length > 0.01 {
            trail.insert(ship.position, at: 0)
            trail.removeLast()
        }
        ship.safe = max(0, ship.safe - dt)
    }

    private func fillTrail() {
        trail = Array(repeating: ship.position, count: Self.trailGap * Self.maxDrones + 1)
    }

    private func fire(_ dt: Double) {
        gunReload -= dt; missileReload -= dt
        let guns = [ship.position] + dronePositions
        if gunReload <= 0 {
            for gun in guns {
                switch ship.weapon {
                case .single: shots.append(Shot(kind: .normal, position: gun + Vec(14, -1)))
                case .double:
                    shots.append(Shot(kind: .normal, position: gun + Vec(14, -1)))
                    shots.append(Shot(kind: .up, position: gun + Vec(8, 5)))
                case .laser: shots.append(Shot(kind: .laser, position: gun + Vec(28, -1)))
                }
            }
            gunReload = ship.weapon == .laser ? 0.34 : ship.weapon == .double ? 0.24 : 0.17
            events.append(ship.weapon == .laser ? .laser : .shot)
        }
        if ship.missile, missileReload <= 0 {
            for gun in guns { shots.append(Shot(kind: .missile, position: gun + Vec(2, -6))) }
            missileReload = 0.8
        }
    }

    private func moveShots(_ dt: Double) {
        shots = shots.compactMap { old in
            var shot = old
            switch shot.kind {
            case .normal: shot.position.x += 300 * dt
            case .up: shot.position += Vec(210, 210) * dt
            case .laser: shot.position.x += 420 * dt
            case .missile:
                let ground = level.floorY(at: scroll + shot.position.x) + 2
                if shot.position.y > ground + 0.5 {
                    shot.position += Vec(60, -110) * dt
                    if shot.position.y < ground { shot.position.y = ground }
                } else {
                    // Slides over the ground, up small steps, until it meets a wall.
                    shot.position.x += 130 * dt
                    let ahead = level.floorY(at: scroll + shot.position.x) + 2
                    if ahead - shot.position.y > Field.tile + 1 { return nil }
                    if ahead > shot.position.y { shot.position.y = ahead }
                }
            }
            guard shot.position.x - shot.halfWidth < width, shot.position.y < Field.height else { return nil }
            if shot.kind != .missile, isRock(shot.position + Vec(shot.halfWidth, 0)) { return nil }
            return strike(&shot) ? nil : shot
        }
    }

    func isRock(_ point: Vec) -> Bool {
        point.y < level.floorY(at: scroll + point.x) - 0.01 && level.floorY(at: scroll + point.x) > Field.bottom
            || point.y > level.ceilingY(at: scroll + point.x) + 0.01
    }

    /// Damages what the shot touches. Returns whether the shot is used up.
    private func strike(_ shot: inout Shot) -> Bool {
        for index in enemies.indices {
            let enemy = enemies[index]
            guard enemy.health > 0, enemy.position.x < width + 4, !shot.struck.contains(enemy.id),
                  abs(enemy.position.x - shot.position.x) < enemy.size.x / 2 + shot.halfWidth,
                  abs(enemy.position.y - shot.position.y) < enemy.size.y / 2 + 2 else { continue }
            enemies[index].health -= shot.damage
            enemies[index].flash = 0.08
            if enemies[index].health <= 0 { destroy(enemies[index]) } else { events.append(.hit(shot.position)) }
            if shot.kind != .laser { return true }
            shot.struck.insert(enemy.id)
        }
        guard var target = boss, target.health > 0, target.position.x < width else { return false }
        // The plates in front catch the shot first.
        let order = target.plates.indices.filter { target.plates[$0] > 0 }
            .sorted { target.platePosition($0).x < target.platePosition($1).x }
        for index in order {
            let plate = target.platePosition(index)
            guard abs(plate.x - shot.position.x) < 6 + shot.halfWidth, abs(plate.y - shot.position.y) < 7 else { continue }
            target.plates[index] -= shot.damage
            target.flash = 0
            if target.plates[index] <= 0 {
                events.append(.blast(plate, big: false))
                award(500, at: plate)
            } else { events.append(.hit(shot.position)) }
            boss = target
            return true
        }
        let gap = shot.position - target.position
        guard abs(gap.x) < Boss.radius + shot.halfWidth - 4, abs(gap.y) < Boss.radius - 2 else { return false }
        target.health -= shot.damage
        target.flash = 0.06
        events.append(.hit(shot.position))
        boss = target
        if target.health <= 0 {
            award(10_000, at: target.position)
            events.append(.bossDown(target.position))
            boss = nil
            bullets.removeAll()
            phase = .won
        }
        return true
    }

    private func destroy(_ enemy: Enemy) {
        events.append(.blast(enemy.position, big: false))
        switch enemy.kind {
        case .jelly: award(100, at: enemy.position)
        case .hunter, .carrier: award(200, at: enemy.position)
        case .turret: award(300, at: enemy.position)
        }
        if enemy.kind == .carrier { capsules.append(enemy.position) }
        if let formation = enemy.formation, let left = formations[formation] {
            formations[formation] = left - 1
            if left == 1 { capsules.append(enemy.position) }
        }
    }

    private func award(_ points: Int, at position: Vec) {
        let before = score
        score += points
        if points >= 500 { events.append(.points(position, points)) }
        // An extra ship at every 20,000 points.
        if score / 20_000 > before / 20_000, points < 10_000 { lives += 1; events.append(.powerUp) }
    }

    private func spawn() {
        while nextSpawn < level.spawns.count, level.spawns[nextSpawn].x <= scroll + width + 10 {
            let item = level.spawns[nextSpawn]
            nextSpawn += 1
            let x = width + 12
            switch item.kind {
            case .swarm(let y, let count, let wave):
                let formation = nextSpawn
                formations[formation] = count
                for index in 0..<count {
                    add(.jelly, Vec(x + Double(index) * 20, y), health: 1, wave: wave, formation: formation,
                        reload: 1.2 + Double(index) * 0.9)
                }
            case .hunter(let y, let carrier):
                add(carrier ? .carrier : .hunter, Vec(x, y), health: 2, reload: 0.9)
            case .turret(let ceiling):
                let ground = ceiling ? level.ceilingY(at: scroll + x) - 5 : level.floorY(at: scroll + x) + 5
                add(.turret(ceiling: ceiling), Vec(x, ground), health: 3, reload: 1)
            }
        }
    }

    private func add(_ kind: Enemy.Kind, _ position: Vec, health: Int, wave: Double = 0, formation: Int? = nil, reload: Double) {
        nextID += 1
        enemies.append(Enemy(id: nextID, kind: kind, position: position, health: health, baseY: position.y,
                             wave: wave, formation: formation, reload: reload))
    }

    private func moveEnemies(_ dt: Double, _ moved: Double) {
        for index in enemies.indices {
            enemies[index].age += dt
            enemies[index].flash -= dt
            enemies[index].reload -= dt
            let enemy = enemies[index]
            var shoots = false
            switch enemy.kind {
            case .jelly:
                enemies[index].position.x -= 58 * dt
                let y = enemy.baseY + sin(enemies[index].position.x / 26) * enemy.wave
                enemies[index].position.y = clear(y, at: enemies[index].position.x)
                // Only one in three jellies shoots, or the screen fills up.
                shoots = enemy.id % 3 == 0
            case .hunter, .carrier:
                let gap = ship.position.y - enemy.position.y
                let chasing = enemy.position.x > ship.position.x + 50
                enemies[index].position.x -= (chasing ? 62 : 120) * dt
                if chasing {
                    let y = enemy.position.y + max(-1, min(1, gap / 10)) * 32 * dt
                    enemies[index].position.y = clear(y, at: enemies[index].position.x)
                }
                shoots = true
            case .turret:
                enemies[index].position.x -= moved
                shoots = true
            }
            if shoots, enemy.reload <= 0, phase == .playing, enemy.position.x < width - 6,
               enemy.position.x > ship.position.x + 30 {
                aim(from: enemy.position, spread: [0])
                enemies[index].reload = mode == .msx ? 1.9 : 2.8
            }
        }
        enemies.removeAll { $0.health <= 0 || $0.position.x < -16 }
    }

    /// Keeps a flying enemy out of the rock.
    private func clear(_ y: Double, at x: Double) -> Double {
        let low = max(level.floorY(at: scroll + x), level.floorY(at: scroll + x - 8)) + 8
        let high = min(level.ceilingY(at: scroll + x), level.ceilingY(at: scroll + x - 8)) - 8
        return min(max(y, low), high)
    }

    private func aim(from position: Vec, spread: [Double]) {
        let gap = ship.position - position
        let angle = atan2(gap.y, gap.x)
        for offset in spread {
            bullets.append(Bullet(position: position, velocity: Vec(cos(angle + offset), sin(angle + offset)) * bulletSpeed))
        }
    }

    private func moveBoss(_ dt: Double) {
        guard var next = boss else { return }
        next.age += dt
        next.flash -= dt
        next.angle += dt * 0.9
        let home = width - 62
        if next.position.x > home {
            next.position.x = max(home, next.position.x - 40 * dt)
        } else {
            // Stays above the POWER button, so that a thumb never hides it.
            next.position.y += (118 + sin(next.age * 0.7) * 32 - next.position.y) * min(1, dt * 2)
            next.aim -= dt; next.ring -= dt
            let angry = next.plates.allSatisfy { $0 <= 0 } || next.health < Boss.coreHealth / 2
            if phase == .playing, next.aim <= 0 {
                aim(from: next.position - Vec(12, 0), spread: [-0.22, 0, 0.22])
                next.aim = angry ? 1.1 : 1.7
            }
            if phase == .playing, next.ring <= 0 {
                let count = mode == .msx ? 14 : 10
                for index in 0..<count {
                    let a = Double(index) / Double(count) * 2 * .pi + next.angle
                    bullets.append(Bullet(position: next.position, velocity: Vec(cos(a), sin(a)) * (bulletSpeed * 0.8)))
                }
                next.ring = angry ? 3.2 : 4.6
            }
        }
        boss = next
    }

    private func moveBullets(_ dt: Double) {
        for index in bullets.indices { bullets[index].position += bullets[index].velocity * dt }
        bullets.removeAll { bullet in
            let p = bullet.position
            return p.x < -4 || p.x > width + 4 || p.y < Field.bottom || p.y > Field.height + 4 || isRock(p)
        }
    }

    private func moveCapsules(_ dt: Double, _ moved: Double) {
        for index in capsules.indices { capsules[index].x -= max(moved, 20 * dt) }
        capsules.removeAll { $0.x < -8 }
        guard phase == .playing else { return }
        capsules.removeAll { capsule in
            let gap = capsule - ship.position
            guard abs(gap.x) < 19, abs(gap.y) < 12 else { return false }
            collectCapsule()
            return true
        }
    }

    private func checkShip() {
        guard ship.safe <= 0, !invincible else { return }
        let p = ship.position
        // The box that can be hit is a lot smaller than the picture.
        func touches(_ other: Vec, _ halfWidth: Double, _ halfHeight: Double) -> Bool {
            abs(other.x - p.x) < 7 + halfWidth && abs(other.y - p.y) < 2.5 + halfHeight
        }
        if [Vec(-8, -3), Vec(-8, 3), Vec(9, -1)].contains(where: { isRock(p + $0) }) { return loseShip() }
        var hits = bullets.count
        bullets.removeAll { touches($0.position, 1, 1) }
        hits -= bullets.count
        for index in enemies.indices where touches(enemies[index].position, enemies[index].size.x / 2 - 2, enemies[index].size.y / 2 - 2) {
            enemies[index].health = 0
            destroy(enemies[index])
            hits += 1
        }
        enemies.removeAll { $0.health <= 0 }
        if let boss {
            if (boss.position - p).length < Boss.radius + 6 { return loseShip() }
            if boss.plates.indices.contains(where: { boss.plates[$0] > 0 && touches(boss.platePosition($0), 4, 4) }) { return loseShip() }
        }
        guard hits > 0 else { return }
        if ship.shield > 0 {
            ship.shield -= 1
            ship.safe = 0.4
            events.append(.shieldHit)
        } else { loseShip() }
    }

    private func loseShip() {
        events.append(.shipLost(ship.position))
        lives -= 1
        phase = .lost(1.6)
        shots.removeAll()
        endDrag()
    }

    private func restart() {
        guard lives > 0 else { phase = .over; return }
        var fresh = Ship()
        bullets.removeAll()
        if mode == .normal {
            fresh.speed = max(0, ship.speed - 1)
            fresh.missile = ship.missile
            fresh.weapon = ship.weapon
            fresh.drones = max(0, ship.drones - 1)
            fresh.safe = 3
        } else {
            slot = nil
            enemies.removeAll(); capsules.removeAll(); formations.removeAll()
            boss = nil
            scroll = level.checkpoints.last { $0 <= scroll } ?? 0
            nextSpawn = level.spawns.firstIndex { $0.x > scroll + width + 10 } ?? level.spawns.count
        }
        fresh.position.x = leftInset + 50
        // Halfway between the ground and the ceiling, so that the new ship does not start in the rock.
        let x = scroll + fresh.position.x
        fresh.position.y = (level.floorY(at: x) + level.ceilingY(at: x)) / 2
        ship = fresh
        fillTrail()
        phase = .playing
    }
}

extension Game {
    /// Starts further on, for tests and pictures.
    func skip(to position: Double) {
        scroll = position
        nextSpawn = level.spawns.firstIndex { $0.x > scroll + width + 10 } ?? level.spawns.count
    }
}
