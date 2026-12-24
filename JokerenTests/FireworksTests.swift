import Testing
@testable import Jokeren

@MainActor
@Suite("Vuurwerk bij spelwinst")
struct FireworksTests {
    /// Jij legt je laatste kaart af; Anna houdt een vijf over.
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
}
