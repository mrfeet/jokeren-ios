import AVFoundation
import Testing
@testable import Jokeren

@MainActor
@Suite("Vuurwerk bij spelwinst")
struct FireworksTests {
    /// You discard your last card; Anna is left with a five.
    private func finish(myScore: Int, annaScore: Int, endScore: Int = 100) throws -> RoundResult {
        let game = makeGame(hands: [cards("2C"), cards("5H", from: 50)], stock: cards("4S 7D", from: 100),
                            opened: [true, true], phase: .play, endScore: endScore)
        game.players[0].score = myScore
        game.players[1].score = annaScore
        game.select("2C")
        game.humanDiscard()
        return try #require(game.roundResult)
    }

    @Test func winningTheGame() throws {
        #expect(try finish(myScore: 10, annaScore: 98).humanWonGame)
    }

    @Test func winningOnlyTheRound() throws {
        let result = try finish(myScore: 10, annaScore: 20)
        #expect(result.humanWon && !result.gameOver)
        #expect(!result.humanWonGame)
    }

    @Test func winningTheLastRoundButNotTheGame() throws {
        let result = try finish(myScore: 100, annaScore: 20)
        #expect(result.humanWon && result.gameOver)
        #expect(!result.humanWonGame)
    }

    @Test func sharedWinCounts() throws {
        let result = try finish(myScore: 100, annaScore: 95)
        #expect(result.gameOver && !result.humanSoleChampion)
        #expect(result.humanWonGame)
    }

    @Test func fireworksStop() {
        let fireworks = Fireworks()
        #expect(!fireworks.rockets.isEmpty)
        #expect((8...14).contains(fireworks.duration))
    }

    @Test func everyKindOfBurstComesBy() {
        let kinds = Fireworks().rockets.prefix(6).map(\.kind)
        #expect(Set(kinds) == Set(Fireworks.Kind.allCases))
    }

    @Test func everyShowIsDifferent() {
        #expect(Fireworks().rockets.map(\.x) != Fireworks().rockets.map(\.x))
    }

    /// Sparks fly outwards from the bang, droop, and are out when their time is up.
    @Test func sparksFallAndGoOut() {
        for rocket in Fireworks().rockets {
            for spark in rocket.sparks {
                let start = Fireworks.offset(of: spark, kind: rocket.kind, age: 0)
                #expect(abs(start.dx) < 0.001 && abs(start.dy) < 0.001)
                #expect(Fireworks.offset(of: spark, kind: rocket.kind, age: spark.life).dy > spark.reach.dy - 0.05)
                #expect(Fireworks.glow(of: spark, kind: rocket.kind, age: 0.1) > 0)
                #expect(Fireworks.glow(of: spark, kind: rocket.kind, age: spark.life) == 0)
            }
        }
    }

    /// The tune is in the app, and ends together with the fireworks.
    @Test func tuneFitsTheFireworks() throws {
        let tune = try AVAudioPlayer(contentsOf: #require(VictoryMusic.url))
        #expect(abs(tune.duration - Fireworks().duration) < 1)
    }

    /// The tune has a beat every 0.6 seconds (100 per minute); the main show bursts exactly on it.
    @Test func burstsAreOnTheBeat() {
        for rocket in Fireworks().rockets.prefix(13) {
            let beats = rocket.burst / 0.6
            #expect(abs(beats - beats.rounded()) < 0.01)
        }
    }

    /// You feel every bang at the moment you see it, and the finale is the strongest.
    @Test func everyBangIsFelt() throws {
        let fireworks = Fireworks()
        let taps = fireworks.taps
        #expect(taps.map(\.time) == fireworks.rockets.map(\.burst).sorted())
        #expect(taps.allSatisfy { $0.strength > 0 && $0.strength <= 1 })
        #expect(try #require(taps.last).strength > #require(taps.first).strength)
    }

    /// Only the voice may be heard in silent mode, and it stays audible while the tune plays.
    @Test func voiceAndTuneShareTheAudio() {
        #expect(AudioSession.mode(for: []) == nil)
        #expect(AudioSession.mode(for: [.music]) == .music)
        #expect(AudioSession.mode(for: [.effect]) == .music)
        #expect(AudioSession.mode(for: [.voice]) == .voice)
        #expect(AudioSession.mode(for: [.voice, .effect]) == .voice)
        #expect(AudioSession.mode(for: [.voice, .music]) == .voice)
    }
}
