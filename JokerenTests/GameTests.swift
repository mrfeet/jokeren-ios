import Testing
@testable import Jokeren

@MainActor
@Suite("Spelverloop voor de speler")
struct GameTests {
    /// These tests check Dutch texts, regardless of the language of the test machine.
    init() { Language.current = .dutch }

    // MARK: Drawing a card

    @Test func drawFromStock() {
        let stock = cards("HS", from: 100)
        let game = makeGame(hands: [cards("2C 3D 4S")], stock: stock)
        game.humanDraw(fromDiscard: false)
        #expect(game.players[0].hand.count == 4)
        #expect(game.stock.isEmpty)
        #expect(game.phase == .play)
        #expect(game.newID == stock[0].id)
        #expect(game.tookID == nil)
    }

    @Test func cannotDrawTwice() {
        let game = makeGame(hands: [cards("2C")], stock: cards("3C 4C", from: 100))
        game.humanDraw(fromDiscard: false)
        game.humanDraw(fromDiscard: false)
        #expect(game.players[0].hand.count == 2)
        #expect(game.stock.count == 1)
    }

    @Test func emptyStockReshufflesDiscardPile() {
        let game = makeGame(hands: [cards("2C")], discard: cards("3D 4D 5D", from: 100))
        game.humanDraw(fromDiscard: false)
        #expect(game.players[0].hand.count == 2)
        #expect(game.discard.map(\.id) == [102], "de bovenste aflegkaart blijft liggen")
        #expect(game.stock.count == 1)
    }

    @Test func noCardsLeftEndsRoundWithoutWinner() throws {
        let game = makeGame(hands: [cards("2C"), cards("AS", from: 50)])
        game.humanDraw(fromDiscard: false)
        let result = try #require(game.roundResult)
        #expect(result.winnerName == nil)
        #expect(game.players[0].score == 2)
        #expect(game.players[1].score == 11)
    }

    // MARK: The discard

    @Test func takenDiscardMustBeUsed() {
        let game = makeGame(hands: [cards("5H 6H 2C")], discard: cards("7H", from: 100))
        game.humanDraw(fromDiscard: true)
        #expect(game.tookID == 100)
        game.select("2C")
        game.humanDiscard()
        #expect(game.warning)
        #expect(game.players[0].hand.count == 4)
        #expect(game.discard.isEmpty)
    }

    @Test func cannotDiscardTheTakenCard() {
        let game = makeGame(hands: [cards("5H 6H 2C")], discard: cards("7H", from: 100))
        game.humanDraw(fromDiscard: true)
        game.select("7H")
        game.humanDiscard()
        #expect(game.warning)
        #expect(game.discard.isEmpty)
    }

    @Test func undoTakeReturnsCard() {
        let game = makeGame(hands: [cards("5H 6H 2C")], discard: cards("7H", from: 100))
        game.humanDraw(fromDiscard: true)
        game.undoTake()
        #expect(game.discard.map(\.id) == [100])
        #expect(game.players[0].hand.count == 3)
        #expect(game.phase == .draw)
        #expect(game.tookID == nil)
    }

    @Test func usingTakenCardToOpenAllowsDiscard() {
        let game = makeGame(hands: [cards("BH VH 2C 3S")], discard: cards("HH", from: 100))
        game.humanDraw(fromDiscard: true)
        game.select("BH VH HH")
        game.humanMeld()
        #expect(game.staged.count == 1)
        #expect(game.stagedTotal == 30)
        game.humanOpen()
        #expect(game.players[0].opened)
        #expect(game.melds.count == 1)
        game.select("2C")
        game.humanDiscard()
        #expect(!game.warning)
        #expect(game.discard.last?.name == "2♣")
        #expect(game.players[0].hand.map(\.name) == ["3♠"])
        #expect(game.phase == .draw, "met één speler ben je direct weer aan de beurt")
    }

    // MARK: Going down

    @Test func invalidMeldIsRejected() {
        let game = makeGame(hands: [cards("2H 3H 9C")], phase: .play)
        game.select("2H 3H 9C")
        game.humanMeld()
        #expect(game.warning)
        #expect(game.staged.isEmpty)
        #expect(game.players[0].hand.count == 3)
    }

    @Test func openingBelowMinimumIsRejected() {
        let game = makeGame(hands: [cards("2H 3H 4H 9C")], phase: .play)
        game.select("2H 3H 4H")
        game.humanMeld()
        #expect(game.stagedTotal == 9)
        game.humanOpen()
        #expect(!game.players[0].opened)
        #expect(game.warning)
        #expect(game.melds.isEmpty)
    }

    @Test func openingWithSeveralMeldsAddsUp() {
        let game = makeGame(hands: [cards("2H 3H 4H 8S 8D 8C 5C")], phase: .play)
        game.select("2H 3H 4H")
        game.humanMeld()
        game.select("8S 8D 8C")
        game.humanMeld()
        #expect(game.stagedTotal == 33)
        game.humanOpen()
        #expect(game.players[0].opened)
        #expect(game.melds.count == 2)
        #expect(game.staged.isEmpty)
    }

    @Test func higherMinimumIsRespected() {
        let game = makeGame(hands: [cards("BH VH HH 2C")], phase: .play, minOpen: 40)
        game.select("BH VH HH")
        game.humanMeld()
        game.humanOpen()
        #expect(!game.players[0].opened)
    }

    @Test func unstageReturnsCardsToHand() {
        let game = makeGame(hands: [cards("2H 3H 4H 9C")], phase: .play)
        game.select("2H 3H 4H")
        game.humanMeld()
        game.unstage()
        #expect(game.staged.isEmpty)
        #expect(game.players[0].hand.count == 4)
    }

    @Test func discardingPutsStagedCardsBack() {
        let game = makeGame(hands: [cards("2H 3H 4H 9C")], phase: .play)
        game.select("2H 3H 4H")
        game.humanMeld()
        game.select("9C")
        game.humanDiscard()
        #expect(game.staged.isEmpty)
        #expect(game.players[0].hand.count == 3)
    }

    @Test func discardingWithTooFewPointsSaysCardsWentBack() {
        let game = makeGame(hands: [cards("2H 3H 4H 9C 5D"), cards("AS", from: 50)], phase: .play)
        game.select("2H 3H 4H")
        game.humanMeld()
        game.select("9C")
        game.humanDiscard()
        #expect(!game.askOpenFirst)
        #expect(game.current == 1)
        #expect(game.warning)
        #expect(game.message == L.discardedWithoutOpening)
    }

    @Test func discardingWithEnoughPointsAsksFirst() {
        let game = makeGame(hands: [cards("BH VH HH 9C 5D"), cards("AS", from: 50)], phase: .play)
        game.select("BH VH HH")
        game.humanMeld()
        game.select("9C")
        game.humanDiscard()
        #expect(game.askOpenFirst)
        #expect(game.discard.isEmpty)
        #expect(game.staged.count == 1)
        // Going down first: the chosen card stays selected and can simply be discarded afterwards.
        game.humanOpen()
        #expect(game.melds.count == 1)
        game.humanDiscard()
        #expect(game.discard.count == 1)
        #expect(game.current == 1)
        #expect(!game.warning)
    }

    @Test func discardingAnywayPutsStagedCardsBack() {
        let game = makeGame(hands: [cards("BH VH HH 9C 5D"), cards("AS", from: 50)], phase: .play)
        game.select("BH VH HH")
        game.humanMeld()
        game.select("9C")
        game.humanDiscard(withoutOpening: true)
        #expect(!game.askOpenFirst)
        #expect(game.staged.isEmpty)
        #expect(game.players[0].hand.count == 4)
        #expect(game.message == L.discardedWithoutOpening)
    }

    /// The taken discard is staged: the question appears, but without going down you are not allowed to discard.
    @Test func stagedTakenCardStillAsksToOpenFirst() {
        let game = makeGame(hands: [cards("BH VH 9C 5D")], discard: cards("HH", from: 100))
        game.humanDraw(fromDiscard: true)
        game.select("BH VH HH")
        game.humanMeld()
        game.select("9C")
        game.humanDiscard()
        #expect(game.askOpenFirst)
        game.humanDiscard(withoutOpening: true)
        #expect(game.discard.isEmpty)
        #expect(game.staged.count == 1)
    }

    @Test func meldAfterOpeningGoesStraightToTable() {
        let game = makeGame(hands: [cards("2H 3H 4H 9C")], opened: [true], phase: .play)
        game.select("2H 3H 4H")
        game.humanMeld()
        #expect(game.melds.count == 1)
        #expect(game.staged.isEmpty)
    }

    // MARK: Laying off and swapping jokers

    @Test func layOffOnRun() {
        let table = meld("5H 6H 7H", id: 7)
        let game = makeGame(hands: [cards("8H 2C")], melds: [table], opened: [true], phase: .play)
        game.select("8H")
        game.tapMeld(7, slot: nil)
        #expect(game.melds[0].cards.count == 4)
        #expect(game.players[0].hand.map(\.name) == ["2♣"])
    }

    @Test func layOffNeedsOpening() {
        let table = meld("5H 6H 7H", id: 7)
        let game = makeGame(hands: [cards("8H 2C")], melds: [table], phase: .play)
        game.select("8H")
        game.tapMeld(7, slot: nil)
        #expect(game.warning)
        #expect(game.melds[0].cards.count == 3)
    }

    @Test func wrongLayOffIsRejected() {
        let table = meld("5H 6H 7H", id: 7)
        let game = makeGame(hands: [cards("9H 2C")], melds: [table], opened: [true], phase: .play)
        game.select("9H")
        game.tapMeld(7, slot: nil)
        #expect(game.warning)
        #expect(game.players[0].hand.count == 2)
    }

    @Test func swapJokerInRun() throws {
        let table = meld("5H * 7H", id: 3)
        let game = makeGame(hands: [cards("6H 2C")], melds: [table], opened: [true], phase: .play)
        let jokerSlot = try #require(game.melds[0].info.layout.first { $0.card.isJoker })
        game.select("6H")
        game.tapMeld(3, slot: jokerSlot)
        #expect(game.players[0].hand.contains { $0.isJoker })
        #expect(!game.melds[0].cards.contains { $0.isJoker })
        #expect(game.melds[0].info.layout.map(\.rank) == [5, 6, 7])
    }

    @Test func swapJokerInSet() throws {
        let table = meld("9S 9H *", id: 3)
        // The joker represents ♦9, but without the rule "Use joker only for chosen suit" ♣9 is allowed too.
        let game = makeGame(hands: [cards("9C 2C")], melds: [table], opened: [true], phase: .play)
        let jokerSlot = try #require(game.melds[0].info.layout.first { $0.card.isJoker })
        #expect(jokerSlot.suit == .diamonds)
        game.select("9C")
        game.tapMeld(3, slot: jokerSlot)
        #expect(game.players[0].hand.contains { $0.isJoker })
        #expect(game.melds[0].cards.count == 3)
    }

    @Test func wrongCardCannotSwapJoker() throws {
        let table = meld("5H * 7H", id: 3)
        let game = makeGame(hands: [cards("6S 2C")], melds: [table], opened: [true], phase: .play)
        let jokerSlot = try #require(game.melds[0].info.layout.first { $0.card.isJoker })
        game.select("6S")
        game.tapMeld(3, slot: jokerSlot)
        #expect(!game.players[0].hand.contains { $0.isJoker })
        #expect(game.warning)
    }

    // MARK: Going out and points

    @Test func goingOutEndsRoundWithPenalties() throws {
        let table = meld("5H 6H 7H", id: 1)
        let game = makeGame(hands: [cards("8H"), cards("AS *", from: 50)],
                            melds: [table], opened: [true], phase: .play)
        game.select("8H")
        game.tapMeld(1, slot: nil)
        let result = try #require(game.roundResult)
        #expect(result.humanWon)
        #expect(result.rows.map(\.points) == [0, 36])
        #expect(game.players[1].score == 36)
        #expect(game.phase == .roundOver)
        #expect(!result.gameOver)
    }

    @Test func goingOutByDiscarding() throws {
        let game = makeGame(hands: [cards("2C"), cards("HS", from: 50)], opened: [true], phase: .play)
        game.select("2C")
        game.humanDiscard()
        let result = try #require(game.roundResult)
        #expect(result.humanWon)
        #expect(game.players[1].score == 10)
    }

    @Test func singleRoundGameEndsAfterOneRound() throws {
        let game = makeGame(hands: [cards("2C"), cards("HS", from: 50)], opened: [true], phase: .play, endScore: 0)
        game.select("2C")
        game.humanDiscard()
        let result = try #require(game.roundResult)
        #expect(result.gameOver)
        #expect(result.champions == ["Jij"])
    }

    @Test func gameEndsWhenScoreLimitIsReached() throws {
        let game = makeGame(hands: [cards("2C"), cards("HS", from: 50)], opened: [true], phase: .play)
        game.players[1].score = 95
        game.select("2C")
        game.humanDiscard()
        let result = try #require(game.roundResult)
        #expect(result.gameOver)
        #expect(result.champions == ["Jij"])
    }

    // MARK: Sorting

    @Test func sortBySuitThenRank() {
        let game = makeGame(hands: [cards("* 3H AS 2S 9H")])
        game.sortHand(bySuit: true)
        #expect(game.players[0].hand.map(\.name) == ["2♠", "A♠", "3♥", "9♥", "een joker"])
    }

    @Test func sortByRank() {
        let game = makeGame(hands: [cards("* 3H AS 2S 9H")])
        game.sortHand(bySuit: false)
        #expect(game.players[0].hand.map(\.name) == ["2♠", "3♥", "9♥", "A♠", "een joker"])
    }

    // MARK: Names

    @Test func namesFollowLanguage() {
        let game = makeGame(hands: [cards("2C"), cards("3C", from: 50)], melds: [meld("5H 6H 7H", owner: 0)])
        #expect(game.players.map(\.name) == ["Jij", "Anna"])
        #expect(game.melds[0].owner == "Jij")
    }

    // MARK: New game

    @Test func newGameDealsThirteenCards() {
        let game = Game()
        game.newGame(opponents: 3, minOpen: 30, endScore: 100)
        game.aiPauseScale = 0
        #expect(game.players.count == 4)
        #expect(game.players.allSatisfy { $0.hand.count == 13 })
        #expect(game.discard.count == 1)
        #expect(game.stock.count == 108 - 4 * 13 - 1)
        #expect(game.round == 1)
    }
}

/// The game rule "Take joker into hand".
@MainActor
@Suite("Joker op hand")
struct JokerToHandTests {
    private func swappedGame(jokerToHand: Bool) throws -> Game {
        let table = meld("5H * 7H", id: 3)
        let game = makeGame(hands: [cards("6H 2C 9S")], melds: [table], opened: [true], phase: .play)
        game.jokerToHand = jokerToHand
        let jokerSlot = try #require(game.melds[0].info.layout.first { $0.card.isJoker })
        game.select("6H")
        game.tapMeld(3, slot: jokerSlot)
        #expect(game.players[0].hand.contains { $0.isJoker })
        return game
    }

    @Test func ruleOnLetsYouKeepTheJoker() throws {
        let game = try swappedGame(jokerToHand: true)
        #expect(!game.swappedJokerPending)
        game.select("2C")
        game.humanDiscard()
        #expect(game.discard.last?.rank == 2)
        #expect(game.players[0].hand.contains { $0.isJoker })
    }

    @Test func ruleOffBlocksDiscardWhileJokerInHand() throws {
        let game = try swappedGame(jokerToHand: false)
        #expect(game.swappedJokerPending)
        game.select("2C")
        game.humanDiscard()
        #expect(game.warning)
        #expect(game.discard.isEmpty)
        #expect(game.phase == .play)
    }

    @Test func ruleOffJokerBackOnTableThenDiscard() throws {
        let game = try swappedGame(jokerToHand: false)
        // Lay off the joker on the same run (as 8♥).
        let joker = try #require(game.players[0].hand.first { $0.isJoker })
        game.selected = [joker.id]
        game.tapMeld(3, slot: nil)
        // The joker can be 4♥ or 8♥: choose 8♥.
        let choice = try #require(game.jokerChoice)
        let eight = try #require(choice.options.first { $0.jokerMeanings.map(\.rank) == [8] })
        game.resolveJokerChoice(choice, with: eight)
        #expect(!game.swappedJokerPending)
        game.select("2C")
        game.humanDiscard()
        #expect(!game.warning)
        #expect(game.discard.last?.rank == 2)
    }

    @Test func ruleOffUndoSwapRestoresTable() throws {
        let game = try swappedGame(jokerToHand: false)
        game.undoSwaps()
        #expect(!game.swappedJokerPending)
        #expect(!game.players[0].hand.contains { $0.isJoker })
        #expect(game.players[0].hand.contains { $0.rank == 6 && $0.suit == .hearts })
        #expect(game.melds[0].cards.contains { $0.isJoker })
        game.select("2C")
        game.humanDiscard()
        #expect(game.discard.last?.rank == 2)
    }

    @Test func computerPutsSwappedJokerBackWhenRuleOff() async {
        let game = makeGame(
            hands: [cards("2C"), cards("6H 2S 9D BC", from: 50)],
            stock: cards("4S", from: 100),
            discard: cards("3C", from: 110),
            melds: [meld("5H * 7H", id: 1)],
            opened: [false, true]
        )
        game.jokerToHand = false
        game.current = 1
        await game.aiTurn(1)
        #expect(!game.players[1].hand.contains { $0.isJoker }, "de joker ligt weer op tafel")
        #expect(game.melds.contains { $0.cards.contains { $0.isJoker } })
        #expect(!game.discard.contains { $0.isJoker })
    }
}
