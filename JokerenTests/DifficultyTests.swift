import Testing
@testable import Jokeren

/// Laat twee computerspelers met verschillende moeilijkheidsgraden 30 potjes tegen elkaar spelen.
/// Een potje is een heel spel tot 100 strafpunten; wie dan de minste strafpunten heeft, wint.
/// Een potje dat vastloopt of gelijk eindigt, telt voor geen van beide.
/// De spelers wisselen elk potje van plaats, zodat geen van beide steeds als eerste begint.
/// Elk potje heeft een vaste seed, zodat de uitkomst herhaalbaar is.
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

    /// Speelt één heel spel en geeft de index van de winnaar, of nil bij gelijkspel.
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
            // Heel soms kan niemand meer iets: alle sets liggen vol en beide spelers leggen
            // eindeloos af. Zo'n potje telt als gelijkspel.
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
            // Om en om: de moeilijkere speler zit op plaats 0 of 1.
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

    /// Het verschil is klein (Moeilijk wint ongeveer 53% van 1000 potjes), dus 30 potjes zeggen te weinig.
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
        // Gretig pakt de rij 7-8-9-10♥ en houdt dan 10♠ 10♦ over; beter is 7-8-9♥ plus drie tienen.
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
