import Testing
@testable import Jokeren

@MainActor
@Suite("Beurten van de computer")
struct AITurnTests {
    /// Deze tests controleren Nederlandse teksten, ongeacht de taal van de testmachine.
    init() { Language.current = .dutch }

    @Test func computerOpensWhenItCan() async {
        let game = makeGame(
            hands: [cards("2C"), cards("9S 9H 9D BC VC HC 2D", from: 50)],
            stock: cards("4S", from: 100),
            discard: cards("3C", from: 110)
        )
        game.current = 1
        await game.aiTurn(1)
        #expect(game.players[1].opened)
        #expect(game.melds.count == 2)
        #expect(game.players[1].hand.count == 1)
        #expect(game.discard.count == 2)
        #expect(game.current == 0, "daarna is de speler aan de beurt")
    }

    @Test func computerDoesNotOpenBelowMinimum() async {
        let game = makeGame(
            hands: [cards("2C"), cards("2S 3S 4S 8D BH", from: 50)],
            stock: cards("6C", from: 100),
            discard: cards("VD", from: 110)
        )
        game.current = 1
        await game.aiTurn(1)
        #expect(!game.players[1].opened)
        #expect(game.melds.isEmpty)
        #expect(game.players[1].hand.count == 5)
    }

    @Test func computerTakesDiscardThatCompletesMeld() async {
        let game = makeGame(
            hands: [cards("2C"), cards("9S 9H 2D 5C", from: 50)],
            stock: cards("4S", from: 100),
            discard: cards("9D", from: 110),
            opened: [false, true]
        )
        game.current = 1
        await game.aiTurn(1)
        #expect(game.stock.count == 1, "de computer pakte niet van de stapel")
        #expect(game.melds.contains { $0.cards.contains { $0.id == 110 } })
        #expect(game.players[1].hand.count == 1)
    }

    @Test func computerLaysOffAndSwapsJoker() async {
        let game = makeGame(
            hands: [cards("2C"), cards("6H 8H 2S 5D", from: 50)],
            stock: cards("BS", from: 100),
            discard: cards("3C", from: 110),
            melds: [meld("5H * 7H", id: 1)],
            opened: [false, true]
        )
        game.current = 1
        await game.aiTurn(1)
        let table = game.melds[0]
        #expect(table.cards.contains { $0.id == 50 }, "6♥ verving de joker")
        #expect(table.cards.contains { $0.id == 51 }, "8♥ is aangelegd")
    }

    @Test func computerNeverDiscardsJokerIfItHasOtherCards() async {
        let game = makeGame(
            hands: [cards("2C"), cards("* 2S 7D BH", from: 50)],
            stock: cards("4C", from: 100),
            discard: cards("3D", from: 110)
        )
        game.current = 1
        await game.aiTurn(1)
        #expect(!game.discard.contains { $0.isJoker })
        #expect(game.players[1].hand.contains { $0.isJoker })
    }

    @Test func computerGoesOut() async throws {
        let game = makeGame(
            hands: [cards("AS HS"), cards("5H 6H 7H", from: 50)],
            stock: cards("8H", from: 100),
            discard: cards("3D", from: 110),
            opened: [false, true]
        )
        game.current = 1
        await game.aiTurn(1)
        let result = try #require(game.roundResult)
        #expect(result.winnerName == "Anna")
        #expect(game.players[0].score == 21)
    }
}

@MainActor
@Suite("Hele rondes tussen computerspelers")
struct SimulationTests {
    /// Deze tests controleren Nederlandse teksten, ongeacht de taal van de testmachine.
    init() { Language.current = .dutch }

    /// Vier computerspelers spelen een ronde tot het eind. Daarna moeten alle 108 kaarten nog
    /// precies één keer bestaan en moet elke combinatie op tafel geldig zijn.
    @Test(arguments: 1...20)
    func roundKeepsAllCardsAndValidMelds(run: Int) async throws {
        let game = Game()
        game.aiPauseScale = 0
        game.players = (0..<4).map { Player(id: $0, name: Game.names[$0], isHuman: false) }
        game.started = true
        game.newRound()

        var steps = 0
        while game.roundResult == nil && steps < 2_000_000 {
            await Task.yield()
            steps += 1
        }
        let result = try #require(game.roundResult, "de ronde eindigde niet (run \(run))")

        let ids = game.allCards.map(\.id)
        #expect(ids.count == 108)
        #expect(Set(ids).count == 108)
        for table in game.melds {
            #expect(analyze(table.cards) != nil)
        }
        if let winner = result.winnerName {
            #expect(game.players.first { $0.name == winner }?.hand.isEmpty == true)
        }
    }
}
