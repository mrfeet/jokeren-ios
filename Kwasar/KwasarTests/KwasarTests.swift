import XCTest
#if canImport(KwasarCore)
@testable import KwasarCore
#else
@testable import Kwasar
#endif

final class KwasarTests: XCTestCase {
    private func run(_ game: Game, seconds: Double, stick: Vec = Vec(), until done: (Game) -> Bool = { _ in false }) {
        for _ in 0..<Int(seconds / Game.step) where !done(game) { game.update(Input(stick: stick)) }
    }

    // MARK: Pictures and sound

    func testSpritesAreRectanglesInKnownColours() {
        for sprite in Sprite.allCases {
            XCTAssertEqual(Set(sprite.rows.map(\.count)).count, 1, "\(sprite) has rows of different lengths")
            for letter in sprite.rows.joined() where letter != "." { XCTAssertNotNil(Palette.letters[letter], "\(sprite): \(letter)") }
        }
    }

    func testEveryLetterOnEveryScreenExists() {
        let session = Session()
        var pictures = [session.picture()]
        session.start(.normal)
        pictures.append(session.picture())
        session.pause()
        pictures.append(session.picture())
        for case .glyph(let letter) in pictures.joined().map(\.content) { XCTAssertNotNil(Font.glyphs[letter], "\(letter)") }
    }

    func testSoundIsAudibleAndDoesNotClip() {
        for samples in Synth.Effect.allCases.map(Synth.render) + [Synth.music()] {
            let peak = samples.map(abs).max() ?? 0
            XCTAssertGreaterThan(peak, 0.05)
            XCTAssertLessThan(peak, 1)
        }
    }

    // MARK: Level

    func testThereIsAlwaysRoomToFly() {
        for x in stride(from: 0, to: Level.first.length + 500, by: 4) {
            XCTAssertGreaterThan(Level.first.ceilingY(at: x) - Level.first.floorY(at: x), 60, "at \(x)")
        }
        let xs = Level.first.spawns.map(\.x)
        XCTAssertEqual(xs, xs.sorted())
    }

    // MARK: Power-ups

    func testCapsulesWalkAlongTheBarAndUsingOneEmptiesIt() {
        let game = Game(mode: .normal, width: 416)
        XCTAssertFalse(game.usePower())
        game.collectCapsule()
        XCTAssertEqual(game.slot, .speed)
        game.collectCapsule()
        XCTAssertEqual(game.slot, .missile)
        XCTAssertTrue(game.usePower())
        XCTAssertTrue(game.ship.missile)
        XCTAssertNil(game.slot)
        // A second missile is not possible, and the slot stays lit.
        game.collectCapsule(); game.collectCapsule()
        XCTAssertFalse(game.usePower())
        XCTAssertEqual(game.slot, .missile)
        // After the last slot comes the first.
        for _ in 0..<5 { game.collectCapsule() }
        XCTAssertEqual(game.slot, .speed)
    }

    func testSpeedUpMakesTheShipFaster() {
        func distance(_ speedUps: Int) -> Double {
            let game = Game(mode: .normal, width: 416)
            for _ in 0..<speedUps { game.collectCapsule(); game.usePower() }
            let start = game.ship.position.x
            run(game, seconds: 0.5, stick: Vec(1, 0))
            return game.ship.position.x - start
        }
        XCTAssertGreaterThan(distance(2), distance(0) * 1.4)
    }

    func testDronesFollowTheShip() {
        let game = Game(mode: .normal, width: 416)
        for _ in 0..<5 { game.collectCapsule() }
        game.usePower()
        run(game, seconds: 0.5, stick: Vec(1, 0))
        let drone = game.dronePositions[0]
        XCTAssertLessThan(drone.x, game.ship.position.x - 5)
        run(game, seconds: 0.5)
        XCTAssertEqual(game.dronePositions[0], drone)
    }

    // MARK: Losing ships

    /// Flies into the rock at the bottom until a ship is lost and the next one is there.
    private func crash(_ game: Game) {
        game.skip(to: 1300)
        let lives = game.lives
        run(game, seconds: 8, stick: Vec(0, -1)) { $0.lives < lives }
        XCTAssertEqual(game.lives, lives - 1)
        run(game, seconds: 3) { $0.phase == .playing }
    }

    private func equipped(_ mode: Mode) -> Game {
        let game = Game(mode: mode, width: 416)
        for _ in 0..<4 { game.collectCapsule() }
        game.usePower()
        return game
    }

    func testNormalModeKeepsTheWeaponAndThePlace() {
        let game = equipped(.normal)
        crash(game)
        XCTAssertEqual(game.ship.weapon, .laser)
        XCTAssertGreaterThan(game.scroll, 1300)
    }

    func testMSXModeLosesEverythingAndGoesBack() {
        let game = equipped(.msx)
        crash(game)
        XCTAssertEqual(game.ship.weapon, .single)
        XCTAssertEqual(game.scroll, 1000, accuracy: 1)
    }

    func testEveryNewShipStartsInFreeSpace() {
        for checkpoint in Level.first.checkpoints {
            let game = Game(mode: .msx, width: 416)
            game.skip(to: checkpoint)
            let y = (game.level.floorY(at: checkpoint + 50) + game.level.ceilingY(at: checkpoint + 50)) / 2
            XCTAssertFalse(game.isRock(Vec(50, y)))
        }
    }

    func testWithoutSteeringTheGameEnds() {
        let game = Game(mode: .normal, width: 416)
        run(game, seconds: 240) { $0.phase == .over }
        XCTAssertEqual(game.phase, .over)
        XCTAssertEqual(game.lives, 0)
    }

    // MARK: Winning

    func testTheBossCanBeBeatenWithTheFirstWeapon() {
        for width in [341.0, 416] {
            let game = Game(mode: .normal, width: width)
            game.invincible = true
            game.skip(to: game.level.length)
            for _ in 0..<Int(120 / Game.step) where game.phase == .playing {
                let gap = (game.boss?.position.y ?? 104) - game.ship.position.y
                game.update(Input(stick: Vec(0, max(-1, min(1, gap / 5)))))
            }
            XCTAssertEqual(game.phase, .won)
        }
    }

    func testThePowerButtonNeverHidesTheBoss() {
        let session = Session()
        session.start(.normal)
        session.game.invincible = true
        session.game.skip(to: session.game.level.length)
        let top = session.powerButton.center.y + session.powerButton.size.y / 2
        for _ in 0..<(60 * 30) {
            _ = session.advance(1.0 / 60)
            if let boss = session.game.boss { XCTAssertGreaterThan(boss.position.y - Game.Boss.radius, top) }
        }
    }

    // MARK: Touches

    func testTheFirstFingerFliesAndTheSecondUsesThePower() {
        let session = Session()
        session.start(.normal)
        let start = session.game.ship.position
        session.touchBegan(1, at: Vec(80, 100))
        session.touchMoved(1, by: Vec(20, 10))
        for _ in 0..<60 { _ = session.advance(1.0 / 60) }
        XCTAssertEqual(session.game.ship.position.x, start.x + 25, accuracy: 0.1)
        XCTAssertEqual(session.game.ship.position.y, start.y + 12.5, accuracy: 0.1)
        session.game.collectCapsule()
        session.touchBegan(2, at: session.powerButton.center)
        XCTAssertEqual(session.game.ship.speed, 1)
    }

    func testPauseStopsTheGame() {
        let session = Session()
        session.start(.normal)
        session.touchBegan(1, at: session.pauseButton.center)
        XCTAssertEqual(session.screen, .paused)
        let time = session.game.time
        _ = session.advance(0.1)
        XCTAssertEqual(session.game.time, time)
        session.touchBegan(2, at: session.menu[0].0.center)
        XCTAssertEqual(session.screen, .playing)
    }

    func testAHighScoreIsStored() {
        let session = Session()
        var stored = 0
        session.saveHighScore = { stored = $0 }
        session.start(.normal)
        session.game.collectCapsule()
        session.pause()
        session.touchBegan(1, at: session.menu[1].0.center)
        XCTAssertEqual(session.screen, .title)
        XCTAssertEqual(stored, 100)
    }
}
