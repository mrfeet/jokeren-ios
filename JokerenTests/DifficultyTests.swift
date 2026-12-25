import Testing
@testable import Jokeren

/// Lets two computer players with different difficulty levels play 30 matches against each other.
/// A match is a whole game up to 100 penalty points; whoever then has the fewest penalty points wins.
/// A match that gets stuck or ends in a tie counts for neither of them.
/// The players change seats every match, so that neither of them always starts first.
/// Every match has a fixed seed, so that the outcome is repeatable.
@MainActor
@Suite("Moeilijkheidsgraden tegen elkaar", .serialized)
struct DifficultyTests {
    init() { Language.current = .dutch }

    static let games = 30

    struct Tally: CustomStringConvertible {
        var easier = 0
        var harder = 0
        var draws = 0
        var description: String { "makkelijker \(easier), moeilijker \(harder), gelijk \(draws)" }
    }

    /// Plays one whole game and returns the index of the winner, or nil for a tie.
    static func playGame(_ levels: [Difficulty], seed: UInt32) async -> Int? {
        let game = Game()
        game.aiPauseScale = 0
        game.nextSeed = seed
        game.players = levels.enumerated().map { Player(id: $0.offset, isHuman: false, difficulty: $0.element) }
        game.minOpen = 30
        game.endScore = 100
        game.started = true

        for _ in 0..<60 {
            game.newRound()
            var steps = 0
            while game.roundResult == nil && steps < 200_000 {
                await Task.yield()
                steps += 1
            }
            // Very rarely nobody can do anything any more: all sets are full and both players keep
            // discarding endlessly. Such a match counts as a tie.
            guard let result = game.roundResult else { return nil }
            if result.gameOver { break }
        }
        let lowest = game.players.map(\.score).min()!
        let winners = game.players.filter { $0.score == lowest }
        return winners.count == 1 ? winners[0].id : nil
    }

    static func match(_ easier: Difficulty, _ harder: Difficulty, games: Int = games) async -> Tally {
        var tally = Tally()
        for n in 0..<games {
            // Alternating: the harder player is in seat 0 or 1.
            let harderSeat = n % 2
            let levels = harderSeat == 0 ? [harder, easier] : [easier, harder]
            let seed = UInt32(1000 + n)
            switch await playGame(levels, seed: seed) {
            case harderSeat: tally.harder += 1
            case nil: tally.draws += 1
            default: tally.easier += 1
            }
        }
        return tally
    }

    @Test func normalBeatsEasy() async {
        let tally = await Self.match(.easy, .normal)
        print("Makkelijk tegen Normaal:", tally)
        #expect(tally.easier <= tally.harder, "Makkelijk won vaker dan Normaal: \(tally)")
    }

    /// The difference is small (Hard wins about 53% of 1000 matches), so 30 matches say too little.
    @Test func hardBeatsNormal() async {
        let tally = await Self.match(.normal, .hard, games: 300)
        print("Normaal tegen Moeilijk:", tally)
        #expect(tally.easier <= tally.harder, "Normaal won vaker dan Moeilijk: \(tally)")
    }

    @Test func hardBeatsEasy() async {
        let tally = await Self.match(.easy, .hard)
        print("Makkelijk tegen Moeilijk:", tally)
        #expect(tally.easier <= tally.harder, "Makkelijk won vaker dan Moeilijk: \(tally)")
    }

    @Test func seededGameIsRepeatable() async {
        let first = await Self.playGame([.normal, .hard], seed: 42)
        let second = await Self.playGame([.normal, .hard], seed: 42)
        #expect(first == second)
    }

    @Test func newGameGivesOpponentsChosenDifficulty() {
        let game = Game()
        game.newGame(opponents: 3, minOpen: 30, endScore: 100, difficulty: .hard)
        game.aiPauseScale = 0
        #expect(game.players.dropFirst().allSatisfy { $0.difficulty == .hard })
    }

    @Test func difficultyNames() {
        #expect(Difficulty.allCases.map { L.difficultyName($0) } == ["Makkelijk", "Normaal", "Moeilijk"])
    }

    @Test func hardSplitsHandBetterThanGreedy() {
        // Greedy takes the run 7-8-9-10♥ and is then left with 10♠ 10♦; better is 7-8-9♥ plus three tens.
        let hand = cards("7H 8H 9H 10H 10S 10D")
        let greedy = findMelds(in: hand).reduce(0) { $0 + $1.cards.count }
        let best = bestMelds(in: hand).reduce(0) { $0 + $1.cards.count }
        #expect(greedy == 4)
        #expect(best == 6)
    }

    @Test func easyComputerNeverTakesDiscard() async {
        let game = makeGame(
            hands: [cards("2C"), cards("9S 9H 2D 5C", from: 50)],
            stock: cards("4S", from: 100),
            discard: cards("9D", from: 110),
            opened: [false, true]
        )
        game.players[1].difficulty = .easy
        game.current = 1
        await game.aiTurn(1)
        #expect(game.stock.isEmpty, "de makkelijke computer pakte van de stapel")
    }
}
