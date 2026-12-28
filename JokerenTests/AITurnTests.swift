import Testing
@testable import Jokeren

@MainActor
@Suite("Beurten van de computer")
struct AITurnTests {
    /// These tests check Dutch texts, regardless of the language of the test machine.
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
        #expect(game.discard.count == 2, "de laatste kaart ligt op de aflegstapel")
        #expect(game.melds.map(\.cards.count) == [3])
    }

    /// Opened computer players that could lay their whole hand on the table: one card is discarded instead.
    @Test(arguments: [("9H", "8H"), ("9S 9H", "9D"), ("2C 3C 4C 9S 9H 9D", "5C")], Difficulty.allCases)
    func computerKeepsACardToDiscard(game spec: (hand: String, drawn: String), level: Difficulty) async {
        let game = makeGame(
            hands: [cards("AS HS"), cards(spec.hand, from: 50)],
            stock: cards(spec.drawn, from: 100),
            discard: cards("3D", from: 110),
            melds: [meld("5H 6H 7H", id: 1)],
            opened: [false, true]
        )
        game.players[1].difficulty = level
        game.current = 1
        await game.aiTurn(1)
        #expect(game.discard.count == 2, "er is altijd een kaart afgelegd")
        #expect(game.melds.allSatisfy { analyze($0.cards) != nil })
        // Three nines are the whole hand, so they cannot be laid.
        if spec.drawn == "9D" {
            #expect(game.players[1].hand.count == 2 && game.melds.count == 1)
        } else {
            #expect(game.roundResult?.winner == 1)
        }
    }

    /// Until everyone has had a turn the computer keeps a card after its discard, also with a taken discard.
    @Test(arguments: ["8H", "4H"], Difficulty.allCases)
    func computerCannotWinBeforeEveryoneHadATurn(hand: String, level: Difficulty) async {
        for toCome in [1, 0] {
            let game = makeGame(hands: [cards("AS HS"), cards(hand + " 2C", from: 50)], stock: cards("9H", from: 100),
                                discard: cards("3H", from: 110), melds: [meld("5H 6H 7H", id: 1)], opened: [false, true])
            game.players[1].hand.append(contentsOf: cards("10H", from: 60))
            game.players[1].difficulty = level
            game.current = 1
            game.firstTurnsToCome = toCome
            await game.aiTurn(1)
            #expect(game.discard.last?.id != 110)
            if toCome == 1 {
                #expect(game.roundResult == nil && !game.players[1].hand.isEmpty && game.current == 0)
                #expect(game.firstTurnsToCome == 0)
            }
        }
    }

    @Test func computerGoesDownWithItsWholeHandExceptOneCard() async {
        for level in [Difficulty.normal, .hard] {
            let game = makeGame(hands: [cards("AS HS"), cards("BS BH BD 2C 3C 4C", from: 50)],
                                stock: cards("5C", from: 100), discard: cards("9D", from: 110))
            game.players[1].difficulty = level
            game.current = 1
            await game.aiTurn(1)
            #expect(game.roundResult?.winner == 1)
            #expect(game.melds.map(\.cards.count) == [3, 3] && game.discard.count == 2)
        }
    }

    /// Both cards fit, but the taken one has to be used: that one goes on the table and the other is discarded.
    @Test func computerWinsWithATakenDiscard() async {
        let game = makeGame(hands: [cards("AS HS"), cards("8H", from: 50)], stock: cards("3S", from: 100),
                            discard: cards("4H", from: 110), melds: [meld("5H 6H 7H", id: 1)], opened: [false, true])
        game.current = 1
        await game.aiTurn(1)
        #expect(game.roundResult?.winner == 1)
        #expect(game.discard.map(\.id) == [50] && game.stock.count == 1)
        #expect(game.melds[0].cards.contains { $0.id == 110 })
    }

    /// Three cards are too few for a set and a discard: the computer must not take a card it cannot use.
    @Test func computerLeavesADiscardItCannotUse() async {
        let game = makeGame(hands: [cards("AS HS"), cards("9S 9H", from: 50)], stock: cards("3S", from: 100),
                            discard: cards("9D", from: 110), melds: [meld("5H 6H 7H", id: 1)], opened: [false, true])
        game.current = 1
        await game.aiTurn(1)
        #expect(game.stock.isEmpty && game.players[1].hand.count == 2)
    }

    /// Without "Take joker into hand" a swapped joker cannot be the last card either.
    @Test func computerUndoesASwapWithItsLastCard() async {
        let game = makeGame(hands: [cards("AS HS"), cards("6H", from: 50)], stock: cards("2C", from: 100),
                            discard: cards("3D", from: 110),
                            melds: [meld("5H * 7H", id: 1), meld("2S 2H 2D", id: 2, from: 510)], opened: [false, true])
        game.jokerToHand = false
        game.current = 1
        await game.aiTurn(1)
        #expect(game.roundResult?.winner == 1)
        #expect(!game.discard.contains { $0.isJoker } && game.discard.count == 2)
        #expect(game.melds.allSatisfy { analyze($0.cards) != nil })
    }
}

@MainActor
@Suite("Hele rondes tussen computerspelers")
struct SimulationTests {
    /// These tests check Dutch texts, regardless of the language of the test machine.
    init() { Language.current = .dutch }

    /// Four computer players play a round to the end. After that all 108 cards must still
    /// exist exactly once and every meld on the table must be valid.
    @Test(arguments: 1...20)
    func roundKeepsAllCardsAndValidMelds(run: Int) async throws {
        let game = Game()
        game.aiPauseScale = 0
        game.players = (0..<4).map { Player(id: $0, isHuman: false) }
        game.started = true
        game.newRound()

        var steps = 0
        while game.roundResult == nil && steps < 2_000_000 {
            await Task.yield()
            steps += 1
        }
        let result = try #require(game.roundResult, "de ronde eindigde niet (run \(run))")
        #expect(game.firstTurnsToCome == 0)

        let ids = game.allCards.map(\.id)
        #expect(ids.count == 108)
        #expect(Set(ids).count == 108)
        for table in game.melds {
            #expect(analyze(table.cards) != nil)
        }
        if let winner = result.winnerName {
            #expect(game.players.first { $0.name == winner }?.hand.isEmpty == true)
            #expect(game.events.prefix(2).map(\.t) == [.wentOutAndWon, .discarded], "winnen kan alleen door af te leggen")
        }
    }
}
