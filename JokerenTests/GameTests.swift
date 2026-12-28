import Foundation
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
        let game = makeGame(hands: [cards("8H 2C"), cards("AS *", from: 50)],
                            melds: [table], opened: [true], phase: .play)
        game.select("8H")
        game.tapMeld(1, slot: nil)
        #expect(game.roundResult == nil)
        game.select("2C")
        game.humanDiscard()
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

    @Test func lastCardCannotBeLaidOff() {
        let game = makeGame(hands: [cards("8H 9H"), cards("HS", from: 50)], melds: [meld("5H 6H 7H", id: 1)],
                            opened: [true], phase: .play)
        // Not both at once, and not the last one after the other.
        game.select("8H 9H")
        #expect(!game.selectionFits(game.melds[0]))
        game.tapMeld(1, slot: nil)
        #expect(game.warning && game.message == L.mustKeepCard)
        #expect(game.players[0].hand.count == 2 && game.melds[0].cards.count == 3)
        game.select("8H")
        game.tapMeld(1, slot: nil)
        game.select("9H")
        #expect(!game.lightsUp(game.melds[0]))
        game.tapMeld(1, slot: nil)
        #expect(game.message == L.mustKeepCard)
        #expect(game.roundResult == nil && game.players[0].hand.count == 1)
        game.humanDiscard()
        #expect(game.roundResult?.humanWon == true)
    }

    /// A joker that fits in two places: the refusal comes before the question which card it is.
    @Test func lastJokerIsRefusedWithoutAQuestion() {
        let game = makeGame(hands: [cards("*"), cards("HS", from: 50)], melds: [meld("5H 6H 7H", id: 1)],
                            opened: [true], phase: .play)
        game.select("*")
        game.tapMeld(1, slot: nil)
        #expect(game.jokerChoice == nil && game.message == L.mustKeepCard)
        game.humanDiscard()
        #expect(game.roundResult?.humanWon == true)
    }

    @Test func wholeHandCannotBeAMeld() {
        let game = makeGame(hands: [cards("2H 3H 4H 5H"), cards("HS", from: 50)], opened: [true], phase: .play)
        game.select("2H 3H 4H 5H")
        game.humanMeld()
        #expect(game.message == L.mustKeepCard && game.melds.isEmpty)
        game.select("2H 3H 4H")
        game.humanMeld()
        game.select("5H")
        game.humanDiscard()
        #expect(game.roundResult?.humanWon == true)
    }

    @Test func goingDownKeepsACard() {
        let game = makeGame(hands: [cards("2H 3H 4H BS BH BD"), cards("HS", from: 50)], phase: .play)
        game.select("2H 3H 4H")
        game.humanMeld()
        game.select("BS BH BD")
        game.humanMeld()
        #expect(game.message == L.mustKeepCard)
        #expect(game.staged.count == 1 && game.players[0].hand.count == 3)
        // The host refuses it as well.
        game.unstage()
        let plans = ["2H 3H 4H", "BS BH BD"].map { names in
            game.select(names)
            return MeldPlan(game.selectedCards, as: game.selectionInfo!)
        }
        #expect(throws: MoveError.mustKeepCard) { try game.perform(.open(plans), by: 0) }
        #expect(!game.players[0].opened && game.players[0].hand.count == 6)
    }

    /// The taken discard has to be used, so it cannot be the card you keep to discard.
    @Test func takenDiscardCannotBeTheLastCard() {
        let game = makeGame(hands: [cards("8H"), cards("HS", from: 50)], discard: cards("4H", from: 100),
                            melds: [meld("5H 6H 7H", id: 1)], opened: [true])
        game.humanDraw(fromDiscard: true)
        game.select("8H")
        game.tapMeld(1, slot: nil)
        #expect(game.message == L.mustUseTakenCard && game.players[0].hand.count == 2)
        game.select("4H")
        game.tapMeld(1, slot: nil)
        game.select("8H")
        game.humanDiscard()
        #expect(game.roundResult?.humanWon == true)
    }

    /// Without "Take joker into hand": the swapped joker cannot be laid as the last card, but you are not stuck.
    @Test func swappedJokerAsLastCardCanGoBack() throws {
        let game = makeGame(hands: [cards("6H 2C"), cards("HS", from: 50)],
                            melds: [meld("5H * 7H", id: 1), meld("2S 2H 2D", id: 2, from: 510)], opened: [true], phase: .play)
        game.jokerToHand = false
        let slot = try #require(game.melds[0].info.layout.first { $0.card.isJoker })
        game.select("6H")
        game.tapMeld(1, slot: slot)
        game.select("2C")
        game.tapMeld(2, slot: nil)
        #expect(game.turnHint == TurnHint(button: .undoSwap))
        game.select("*")
        game.tapMeld(1, slot: nil)
        #expect(game.message == L.mustKeepCard)
        game.undoSwaps()
        game.select("6H")
        game.humanDiscard()
        #expect(game.roundResult?.humanWon == true)
    }

    // MARK: Nobody wins before everyone has had a turn

    @Test func firstTurnsAreCounted() {
        let game = Game()
        game.newGame(opponents: 3, minOpen: 30, endScore: 100, humans: [0, 1, 2, 3])
        var seen: [Int] = []
        for _ in 0..<5 {
            seen.append(game.firstTurnsToCome)
            try? game.perform(.draw(fromDiscard: false), by: game.current)
            try? game.perform(.discard(game.players[game.current].hand[0].id), by: game.current)
        }
        #expect(seen == [3, 2, 1, 0, 0], "de laatste speler mag in zijn eerste beurt al winnen")
        game.newRound()
        #expect(game.firstTurnsToCome == 3)
    }

    @Test func cannotWinBeforeEveryoneHadATurn() {
        let game = makeGame(hands: [cards("BH VH HH 2C 2D"), cards("HS 9D 4S", from: 50)], phase: .play)
        game.firstTurnsToCome = 1
        game.melds = [meld("2H 3H 4H", id: 1)]
        game.select("BH VH HH")
        game.humanMeld()
        game.humanOpen()
        #expect(game.players[0].opened && game.players[0].hand.count == 2)
        #expect(game.turnHint == TurnHint(button: .discard))
        game.select("2C")
        game.humanDiscard()
        #expect(game.roundResult == nil && game.players[0].hand.count == 1 && game.firstTurnsToCome == 0)
    }

    @Test func layingLeavesTwoCardsUntilEveryoneHadATurn() {
        let game = makeGame(hands: [cards("8H 2C 9H"), cards("HS", from: 50)], melds: [meld("5H 6H 7H", id: 1)],
                            opened: [true], phase: .play)
        game.firstTurnsToCome = 1
        game.select("8H")
        game.tapMeld(1, slot: nil)
        game.select("9H")
        #expect(!game.selectionFits(game.melds[0]))
        game.tapMeld(1, slot: nil)
        #expect(game.warning && game.message == L.waitForFirstTurns && game.players[0].hand.count == 2)
        // The same table once everyone has had a turn.
        game.firstTurnsToCome = 0
        game.tapMeld(1, slot: nil)
        game.select("2C")
        game.humanDiscard()
        #expect(game.roundResult?.humanWon == true)
    }

    @Test func goingDownWithAlmostEverythingHasToWait() {
        let game = makeGame(hands: [cards("BH VH HH 2C"), cards("HS", from: 50)], phase: .play)
        game.firstTurnsToCome = 1
        game.select("BH VH HH")
        game.humanMeld()
        #expect(game.staged.isEmpty && game.message == L.waitForFirstTurns)
    }

    @Test func firstTurnsAreSavedWithTheGame() throws {
        let game = makeGame(hands: [cards("8H 2C"), cards("HS", from: 50)])
        game.firstTurnsToCome = 1
        let data = try JSONEncoder().encode(game.snapshot)
        #expect(Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: data)).firstTurnsToCome == 1)
        // A game from an older version does not know it, and is not held up.
        var old = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["firstTurnsToCome"] = nil
        let oldData = try JSONSerialization.data(withJSONObject: old)
        #expect(Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: oldData)).firstTurnsToCome == 0)
    }

    @Test func rulesSayHowYouWinARound() {
        func scoring(_ language: Language) -> String? {
            Strings(language: language).rules(minOpen: 30).first { $0.topic == .scoring }?.text
        }
        #expect(scoring(.dutch)?.contains("pas als iedereen in die ronde een keer aan de beurt is geweest") == true)
        #expect(scoring(.english)?.contains("once everyone has had a turn in that round") == true)
        #expect(scoring(.dutch)?.contains("laatste kaart op de aflegstapel") == true)
        #expect(scoring(.english)?.contains("last card on the discard pile") == true)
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

    /// Like a drawn card, the joker is not selected, so your next tap does not put it back on the table.
    @Test(arguments: [true, false]) func swappedJokerIsNotSelected(jokerToHand: Bool) throws {
        let game = try swappedGame(jokerToHand: jokerToHand)
        #expect(game.selected.isEmpty)
        game.tapMeld(3, slot: nil)
        #expect(game.jokerChoice == nil)
        #expect(game.melds[0].cards.count == 3)
        #expect(game.players[0].hand.contains { $0.isJoker })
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
