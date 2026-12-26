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
