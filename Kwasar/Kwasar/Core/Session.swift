import Foundation

/// Something to draw. The picture is listed from back to front; `position` is the middle.
struct Drawable {
    enum Content: Equatable {
        case sprite(Sprite)
        case glyph(Character)
        case box
    }
    var content: Content
    var position: Vec
    var size: Vec
    /// For boxes and letters.
    var color = Palette.white
    var alpha = 1.0
    var flipped = false
}

/// The whole app apart from iOS: the screens, the touches, the game and the picture.
final class Session {
    enum Screen: Equatable { case title, playing, paused, over, won }

    private(set) var screen = Screen.title
    private(set) var game: Game
    private(set) var highScore: Int
    /// Called with a new high score, to store it.
    var saveHighScore: (Int) -> Void = { _ in }

    private(set) var width = 416.0
    private var left = 0.0, right = 0.0
    private var effects = Effects()
    private var clock = 0.0
    private var ended = 0.0
    /// Time since the boss went down: the explosions come first, then the score.
    private var wonFor = 0.0
    private var leftover = 0.0
    private var drag = Vec()
    private var stick = Vec()
    private var flying: Int?
    private var stars: [(x: Double, y: Double, depth: Double)] = []

    init(highScore: Int = 0) {
        self.highScore = highScore
        game = Game(mode: .normal, width: width)
        var random = Random(seed: 3)
        stars = (0..<70).map { _ in (random.next(), random.next(in: Field.bottom...Field.height), random.next(in: 0.15...1)) }
    }

    /// The width of the screen and the parts that a notch covers, in field units.
    func layout(width: Double, left: Double, right: Double) {
        self.width = width; self.left = left; self.right = right
        game.width = width
        game.leftInset = left
    }

    func start(_ mode: Mode) {
        game = Game(mode: mode, width: width)
        game.leftInset = left
        effects = Effects()
        flying = nil; drag = Vec(); ended = 0; leftover = 0; wonFor = 0
        screen = .playing
    }

    func pause() { if screen == .playing { screen = .paused; releaseFinger() } }
    func resume() { if screen == .paused { screen = .playing } }

    // MARK: Input

    struct Button { let label: String; let center: Vec; let size: Vec }

    var powerButton: Button { Button(label: "POWER", center: Vec(width - right - 26, 32), size: Vec(46, 40)) }
    var pauseButton: Button { Button(label: "II", center: Vec(width - right - 14, 180), size: Vec(24, 20)) }
    var menu: [(Button, () -> Void)] {
        let x = width / 2, size = Vec(110, 24)
        switch screen {
        case .title: return [
            (Button(label: "NORMAAL", center: Vec(x - 62, 62), size: size), { self.start(.normal) }),
            (Button(label: "MSX-MODUS", center: Vec(x + 62, 62), size: size), { self.start(.msx) }),
        ]
        case .paused: return [
            (Button(label: "VERDER", center: Vec(x - 62, 80), size: size), { self.resume() }),
            (Button(label: "STOPPEN", center: Vec(x + 62, 80), size: size), { self.finish(.title) }),
        ]
        // Not right away: a player who is still tapping should see the score first.
        case .over, .won: return clock - ended < 0.8 ? [] : [
            (Button(label: "OPNIEUW", center: Vec(x - 62, 56), size: size), { self.start(self.game.mode) }),
            (Button(label: "MENU", center: Vec(x + 62, 56), size: size), { self.finish(.title) }),
        ]
        case .playing: return []
        }
    }

    private func inside(_ point: Vec, _ button: Button, margin: Double = 4) -> Bool {
        abs(point.x - button.center.x) <= button.size.x / 2 + margin && abs(point.y - button.center.y) <= button.size.y / 2 + margin
    }

    func touchBegan(_ id: Int, at point: Vec) {
        guard screen == .playing else {
            menu.first { inside(point, $0.0) }?.1()
            return
        }
        if inside(point, powerButton, margin: 6) { game.usePower() }
        else if inside(point, pauseButton) { pause() }
        else if flying == nil { flying = id }
    }

    /// The first finger flies the ship, by how far it moves and not by where it is.
    func touchMoved(_ id: Int, by distance: Vec) {
        if id == flying { drag += distance * 1.25 }
    }

    func touchEnded(_ id: Int) { if id == flying { releaseFinger() } }

    private func releaseFinger() {
        flying = nil
        drag = Vec()
        game.endDrag()
    }

    func setStick(_ direction: Vec) { stick = direction }

    /// The main button of a controller, or the space bar.
    func pressMain() {
        if screen == .playing { game.usePower() } else { menu.first?.1() }
    }

    func pressPause() { screen == .playing ? pause() : resume() }

    // MARK: Time

    /// Moves everything forward and returns what happened, for the sound.
    func advance(_ seconds: Double) -> [GameEvent] {
        // After a hiccup the game slows down rather than jumping ahead.
        let seconds = min(seconds, 0.1)
        clock += seconds
        guard screen != .paused else { return [] }
        var happened: [GameEvent] = []
        leftover += seconds
        while leftover >= Game.step {
            leftover -= Game.step
            guard screen != .title else { continue }
            game.update(Input(drag: drag, stick: stick))
            drag = Vec()
            happened += game.takeEvents()
        }
        effects.add(happened)
        effects.advance(seconds)
        if screen == .playing {
            if game.phase == .over { finish(.over) }
            if game.phase == .won {
                wonFor += seconds
                if wonFor > 2 { finish(.won) }
            }
        }
        return happened
    }

    private func finish(_ next: Screen) {
        screen = next
        ended = clock
        releaseFinger()
        if game.score > highScore {
            highScore = game.score
            saveHighScore(highScore)
        }
    }

    // MARK: Picture

    func picture() -> [Drawable] {
        var out: [Drawable] = []
        out.reserveCapacity(400)
        drawStars(&out)
        if screen == .title {
            drawTitle(&out)
        } else {
            drawGround(&out)
            drawGame(&out)
            effects.draw(&out)
            drawStatus(&out)
            switch screen {
            case .paused: drawPanel(&out, "PAUZE", [])
            case .over: drawPanel(&out, "GAME OVER", ["SCORE \(game.score)"])
            case .won: drawPanel(&out, "GEHAALD!", ["SCORE \(game.score)", "DE WACHTER IS VERSLAGEN"])
            default: break
            }
        }
        for (button, _) in menu { draw(button, &out) }
        return out
    }

    private func sprite(_ sprite: Sprite, _ position: Vec, alpha: Double = 1, scale: Double = 1, flipped: Bool = false) -> Drawable {
        Drawable(content: .sprite(sprite), position: position,
                 size: Vec(Double(sprite.width), Double(sprite.height)) * scale, alpha: alpha, flipped: flipped)
    }

    private func box(_ position: Vec, _ size: Vec, _ color: RGB, alpha: Double = 1) -> Drawable {
        Drawable(content: .box, position: position, size: size, color: color, alpha: alpha)
    }

    private func text(_ text: String, _ out: inout [Drawable], x: Double, y: Double, color: RGB = Palette.white,
                      scale: Double = 1, centered: Bool = false) {
        var x = centered ? x - Font.width(of: text, scale: scale) / 2 : x
        for letter in text {
            if letter != " " {
                out.append(Drawable(content: .glyph(letter), position: Vec(x + 2.5 * scale, y),
                                    size: Vec(5, 7) * scale, color: color))
            }
            x += Double(Font.advance) * scale
        }
    }

    private func draw(_ button: Button, _ out: inout [Drawable]) {
        out.append(box(button.center, button.size, Palette.sky))
        out.append(box(button.center, button.size - Vec(2, 2), RGB(0x141A3C)))
        text(button.label, &out, x: button.center.x, y: button.center.y, centered: true)
    }

    private func drawStars(_ out: inout [Drawable]) {
        let travelled = screen == .title ? clock * 20 : game.scroll + clock * 6
        for star in stars {
            var x = (star.x * width - travelled * star.depth * 0.6).truncatingRemainder(dividingBy: width)
            if x < 0 { x += width }
            let color = star.depth > 0.75 ? Palette.white : star.depth > 0.4 ? Palette.sky : Palette.dark
            out.append(box(Vec(x, star.y), star.depth > 0.85 ? Vec(1.5, 1.5) : Vec(1, 1), color))
        }
    }

    private func drawGround(_ out: inout [Drawable]) {
        let tile = Field.tile, rocks: [Sprite] = [.rockA, .rockB, .rockC]
        let first = Int((game.scroll / tile).rounded(.down))
        for column in first...(first + Int(width / tile) + 1) {
            let x = Double(column) * tile - game.scroll + tile / 2
            let floor = game.level.floorY(at: Double(column) * tile + 1), ceiling = game.level.ceilingY(at: Double(column) * tile + 1)
            let rock = rocks[(column * 7 + column / 3) % 3]
            if floor > Field.bottom {
                if floor > tile { out.append(box(Vec(x, (floor - tile) / 2), Vec(tile, floor - tile), Palette.rock)) }
                out.append(sprite(rock, Vec(x, floor - tile / 2)))
            }
            if ceiling < Field.height {
                let above = Field.height - ceiling - tile
                if above > 0 { out.append(box(Vec(x, Field.height - above / 2), Vec(tile, above), Palette.rock)) }
                out.append(sprite(rock, Vec(x, ceiling + tile / 2), flipped: true))
            }
        }
    }

    private func drawGame(_ out: inout [Drawable]) {
        for capsule in game.capsules { out.append(sprite(.capsule, capsule + Vec(0, sin(clock * 5) * 1.2))) }
        for enemy in game.enemies {
            // An enemy that is hit turns see-through for a moment.
            let alpha = enemy.flash > 0 ? 0.45 : 1
            switch enemy.kind {
            case .jelly: out.append(sprite(Int(enemy.age * 5) % 2 == 0 ? .jellyA : .jellyB, enemy.position, alpha: alpha))
            case .hunter: out.append(sprite(.hunter, enemy.position, alpha: alpha))
            case .carrier: out.append(sprite(.carrier, enemy.position, alpha: alpha))
            case .turret(let ceiling): out.append(sprite(.turret, enemy.position, alpha: alpha, flipped: ceiling))
            }
        }
        if let boss = game.boss {
            out.append(sprite(boss.flash > 0 ? .coreHurt : .coreClosed, boss.position))
            for index in boss.plates.indices where boss.plates[index] > 0 {
                out.append(sprite(.plate, boss.platePosition(index), alpha: boss.plates[index] > 3 ? 1 : 0.7))
            }
        }
        for shot in game.shots {
            switch shot.kind {
            case .normal: out.append(sprite(.shot, shot.position))
            case .up: out.append(sprite(.shotUp, shot.position))
            case .missile: out.append(sprite(.missile, shot.position))
            case .laser:
                out.append(box(shot.position, Vec(40, 3), Palette.blue))
                out.append(box(shot.position, Vec(40, 1), Palette.cyan))
            }
        }
        switch game.phase {
        case .playing, .won:
            for drone in game.dronePositions { out.append(sprite(.drone, drone)) }
            let ship = game.ship
            let blink = ship.safe > 0.4 && Int(clock * 10) % 2 == 0
            let alpha = blink ? 0.35 : 1
            let flame = Int(clock * 16) % 2 == 0 ? Sprite.flameA : .flameB
            out.append(sprite(flame, ship.position + Vec(-12 - Double(flame.width) / 2, 0), alpha: alpha))
            let tilted = abs(ship.tilt) > 0.45
            out.append(sprite(tilted ? .shipUp : .ship, ship.position, alpha: alpha, flipped: tilted && ship.tilt < 0))
            if ship.shield > 0 {
                let color = ship.shield == 3 ? Palette.cyan : ship.shield == 2 ? Palette.yellow : Palette.coral
                for index in 0..<10 {
                    let a = Double(index) / 10 * 2 * .pi + clock * 3
                    out.append(box(ship.position + Vec(cos(a) * 19, sin(a) * 11), Vec(3, 3), color, alpha: 0.85))
                }
            }
        case .lost, .over: break
        }
        // On top, so that the danger is never hidden.
        for bullet in game.bullets { out.append(sprite(.enemyBullet, bullet.position)) }
    }

    private func drawStatus(_ out: inout [Drawable]) {
        text("\(game.score)", &out, x: left + 8, y: 184)
        text("HI \(max(highScore, game.score))", &out, x: width / 2, y: 184, color: Palette.coral, centered: true)
        for index in 0..<max(0, min(game.lives - 1, 6)) { out.append(sprite(.life, Vec(left + 12 + Double(index) * 11, 173))) }

        out.append(box(Vec(width / 2, 7), Vec(width, 14), Palette.black))
        let cell = 40.0
        for power in PowerUp.allCases {
            let x = left + 8 + cell * (Double(power.rawValue) + 0.5), lit = game.slot == power, usable = game.canUse(power)
            out.append(box(Vec(x, 7), Vec(cell - 2, 11), lit ? Palette.yellow : Palette.dark))
            if !lit { out.append(box(Vec(x, 7), Vec(cell - 4, 9), Palette.black)) }
            text(power.label, &out, x: x, y: 7, color: lit ? (usable ? Palette.black : Palette.gray) : usable ? Palette.sky : Palette.dark, centered: true)
        }
        guard screen == .playing else { return }
        let ready = game.slot.map(game.canUse) ?? false
        let button = powerButton
        out.append(box(button.center, button.size, ready ? Palette.yellow : Palette.gray, alpha: ready ? 0.8 : 0.25))
        out.append(box(button.center, button.size - Vec(4, 4), ready ? Palette.red : Palette.black, alpha: ready ? 0.35 : 0.3))
        text("POWER", &out, x: button.center.x, y: button.center.y, color: ready ? Palette.white : Palette.gray, centered: true)
        for x in [-2.5, 2.5] { out.append(box(pauseButton.center + Vec(x, 0), Vec(2.5, 9), Palette.gray)) }
    }

    private func drawPanel(_ out: inout [Drawable], _ title: String, _ lines: [String]) {
        out.append(box(Vec(width / 2, Field.height / 2), Vec(width, Field.height), Palette.black, alpha: 0.65))
        text(title, &out, x: width / 2, y: 136, color: Palette.yellow, scale: 3, centered: true)
        for (index, line) in lines.enumerated() { text(line, &out, x: width / 2, y: 104 - Double(index) * 14, centered: true) }
    }

    private func drawTitle(_ out: inout [Drawable]) {
        text("KWASAR", &out, x: width / 2 + 2, y: 144, color: Palette.blue, scale: 6, centered: true)
        text("KWASAR", &out, x: width / 2, y: 146, color: Palette.cyan, scale: 6, centered: true)
        out.append(sprite(.ship, Vec(width / 2 - 20, 104 + sin(clock * 2) * 3), scale: 1.5))
        out.append(sprite(.drone, Vec(width / 2 - 62, 104 + sin(clock * 2 - 0.7) * 3)))
        out.append(sprite(.jellyA, Vec(width / 2 + 50, 104 + sin(clock * 3) * 6)))
        out.append(sprite(.jellyB, Vec(width / 2 + 70, 104 + sin(clock * 3 + 0.8) * 6)))
        text("HI \(highScore)", &out, x: width / 2, y: 84, color: Palette.coral, centered: true)
        text("SLEEP OM TE VLIEGEN, SCHIETEN GAAT VANZELF", &out, x: width / 2, y: 34, color: Palette.gray, centered: true)
        text("PAK CAPSULES EN TIK OP POWER", &out, x: width / 2, y: 22, color: Palette.gray, centered: true)
    }
}

/// Explosions, sparks and points. Only for show: the rules do not depend on them.
private struct Effects {
    private struct Blast { var position: Vec; var age: Double; var scale: Double }
    private struct Spark { var position: Vec; var velocity: Vec; var life: Double; var color: RGB }
    private struct Label { var position: Vec; var text: String; var life: Double }

    private var blasts: [Blast] = [], sparks: [Spark] = [], labels: [Label] = []
    private var random = Random(seed: 11)

    mutating func add(_ events: [GameEvent]) {
        for event in events {
            switch event {
            case .hit(let p): burst(p, 3, 60, [Palette.white, Palette.yellow])
            case .blast(let p, let big): explode(p, big ? 2 : 1)
            case .shipLost(let p):
                explode(p, 2.5)
                burst(p, 24, 110, [Palette.sky, Palette.white, Palette.coral])
            case .bossDown(let p):
                for index in 0..<14 {
                    let offset = Vec(random.next(in: -34...34), random.next(in: -34...34))
                    // A negative age makes the blasts follow one another.
                    blasts.append(Blast(position: p + offset, age: -Double(index) * 0.09, scale: random.next(in: 1.5...3.5)))
                }
                burst(p, 50, 130, [Palette.yellow, Palette.orange, Palette.white])
            case .points(let p, let points): labels.append(Label(position: p, text: "\(points)", life: 0.9))
            case .shot, .laser, .capsule, .powerUp, .shieldHit, .bossArrives: break
            }
        }
    }

    private mutating func explode(_ p: Vec, _ scale: Double) {
        blasts.append(Blast(position: p, age: 0, scale: scale))
        burst(p, 7, 70, [Palette.orange, Palette.yellow, Palette.red])
    }

    private mutating func burst(_ p: Vec, _ count: Int, _ speed: Double, _ colors: [RGB]) {
        for index in 0..<count {
            let a = random.next(in: 0...(2 * .pi))
            sparks.append(Spark(position: p, velocity: Vec(cos(a), sin(a)) * random.next(in: speed * 0.3...speed),
                                life: random.next(in: 0.2...0.6), color: colors[index % colors.count]))
        }
    }

    mutating func advance(_ dt: Double) {
        for index in blasts.indices { blasts[index].age += dt }
        for index in sparks.indices { sparks[index].position += sparks[index].velocity * dt; sparks[index].life -= dt }
        for index in labels.indices { labels[index].position.y += 14 * dt; labels[index].life -= dt }
        blasts.removeAll { $0.age > 0.36 }
        sparks.removeAll { $0.life <= 0 }
        labels.removeAll { $0.life <= 0 }
    }

    func draw(_ out: inout [Drawable]) {
        for blast in blasts where blast.age >= 0 {
            let sprite: Sprite = blast.age < 0.08 ? .blastA : blast.age < 0.22 ? .blastB : .blastC
            out.append(Drawable(content: .sprite(sprite), position: blast.position, size: Vec(14, 14) * blast.scale))
        }
        for spark in sparks {
            out.append(Drawable(content: .box, position: spark.position, size: Vec(1.5, 1.5), color: spark.color, alpha: min(1, spark.life * 4)))
        }
        for label in labels {
            for (index, letter) in label.text.enumerated() {
                let x = label.position.x + Double(index * Font.advance) - Font.width(of: label.text) / 2 + 2.5
                out.append(Drawable(content: .glyph(letter), position: Vec(x, label.position.y), size: Vec(5, 7), color: Palette.yellow))
            }
        }
    }
}
