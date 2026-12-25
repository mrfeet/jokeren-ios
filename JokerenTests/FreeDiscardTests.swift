import Foundation
import Testing
@testable import Jokeren

@MainActor
@Suite("Losse aflegkaart vrij pakken")
struct FreeDiscardTests {
    init() { Language.current = .dutch }

    private func game(_ hands: [[Card]], discard: String, on: Bool = true, opened: [Bool] = []) -> Game {
        let game = makeGame(hands: hands, stock: cards("4S 8C BS 6D", from: 100), discard: cards(discard, from: 110), opened: opened)
        game.freeSingleDiscard = on
        return game
    }

    @Test func singleDiscardMayBeKeptAndNextPlayerGetsTheSameChance() throws {
        let game = game([cards("5H 6H 2C"), cards("9S 3D", from: 50)], discard: "HD")
        game.players[1].isHuman = true
        game.humanDraw(fromDiscard: true)
        #expect(!game.tookCardPending)
        #expect(game.canPutDiscardBack)
        game.select("2C")
        game.humanDiscard()
        #expect(game.me.hand.map(\.id).contains(110), "de kaart blijft op hand")
        #expect(game.current == 1)
        #expect(game.discard.count == 1)
        // The next player may do the same.
        try game.perform(.draw(fromDiscard: true), by: 1)
        try game.perform(.discard(50), by: 1)
        #expect(game.current == 0)
        #expect(game.discardIsFree)
    }

    @Test func drawingFromTheStockEndsItForEveryone() throws {
        let game = game([cards("5H 6H 2C"), cards("9S 3D", from: 50)], discard: "HD")
        game.players[1].isHuman = true
        game.humanDraw(fromDiscard: false)
        game.select("2C")
        game.humanDiscard()
        try game.perform(.draw(fromDiscard: true), by: 1)
        #expect(throws: MoveError.mustUseTakenCard) { try game.perform(.discard(50), by: 1) }
        // Also when there is one card again later.
        try game.perform(.undoTake, by: 1)
        game.discard = [game.discard.last!]
        try game.perform(.draw(fromDiscard: true), by: 1)
        #expect(throws: MoveError.mustUseTakenCard) { try game.perform(.discard(50), by: 1) }
    }

    @Test func ruleOffKeepsTheOldBehaviour() {
        let game = game([cards("5H 6H 2C")], discard: "HD", on: false)
        game.humanDraw(fromDiscard: true)
        #expect(game.tookCardPending)
        game.select("2C")
        game.humanDiscard()
        #expect(game.discard.isEmpty)
    }

    @Test func takenCardCannotBeDiscardedButCanBePutBack() {
        let game = game([cards("5H 6H 2C")], discard: "HD")
        game.humanDraw(fromDiscard: true)
        game.select("HD")
        game.humanDiscard()
        #expect(game.phase == .play)
        #expect(game.message == L.mustDiscardOther)
        game.undoTake()
        #expect(game.phase == .draw)
        #expect(game.discard.map(\.id) == [110])
        #expect(game.discardIsFree)
    }

    @Test func takenCardMayGoIfItIsTheLastOne() {
        let game = game([cards("5H 6H 7H")], discard: "HD", opened: [true])
        game.humanDraw(fromDiscard: true)
        game.select("5H 6H 7H")
        game.humanMeld()
        game.select("HD")
        game.humanDiscard()
        #expect(game.roundResult?.humanWon == true)
    }

    @Test func newRoundStartsAgain() {
        let game = Game()
        game.aiPauseScale = 0
        game.newGame(opponents: 1, minOpen: 30, endScore: 0, freeSingleDiscard: true, humans: [0, 1])
        #expect(game.discardIsFree)
        game.stockDrawn = true
        game.refreshMessage()
        #expect(game.message != L.drawFreeDiscard)
        game.newRound()
        #expect(game.discardIsFree)
        game.current = 0
        game.refreshMessage()
        #expect(game.message == L.drawFreeDiscard)
    }

    @Test func survivesSavingAndOldSavesHaveTheRuleOff() throws {
        let game = game([cards("5H 6H 2C")], discard: "HD")
        game.stockDrawn = true
        let data = try JSONEncoder().encode(game.snapshot)
        let copy = Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: data))
        #expect(copy.freeSingleDiscard && copy.stockDrawn)

        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["freeSingleDiscard"] = nil
        json["stockDrawn"] = nil
        let old = Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: JSONSerialization.data(withJSONObject: json)))
        #expect(!old.freeSingleDiscard && !old.stockDrawn)
    }

    @Test func rulesScreenAndRuleSetsKnowTheRule() throws {
        let defaults = try #require(UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)"))
        #expect(!GameSetup.load(defaults).freeSingleDiscard, "standaard uit")
        defaults.set(true, forKey: OptionKey.freeSingleDiscard)
        let set = SavedRuleSet(name: "Thuis", defaults: defaults)
        #expect(set.freeSingleDiscard)
        #expect(SavedRuleSet.decodeList(SavedRuleSet.encodeList([set])) == [set])
        #expect(!set.sameRules(as: SavedRuleSet(name: "Thuis")))
        SavedRuleSet(name: "Standaard").apply(to: defaults)
        #expect(!GameSetup.load(defaults).freeSingleDiscard)
        #expect(Wire.Options(set.setup).setup.freeSingleDiscard)
    }

    @Test func computerKeepsAUsefulSingleDiscard() async {
        // Not gone down yet and too few points: without the rule the computer would draw from the draw pile.
        for (card, on) in [("4H", true), ("*", true), ("4H", false)] {
            let game = game([cards("2C"), cards("2H 3H 9S HD", from: 50)], discard: card, on: on)
            game.current = 1
            await game.aiTurn(1)
            #expect(game.players[1].hand.contains { $0.id == 110 } == on)
            #expect(game.stockDrawn == !on)
            #expect(!game.players[1].opened)
            #expect(game.current == 0)
        }
    }

    @Test func computerDrawsFromTheStockIfTheCardIsNoUse() async {
        let game = game([cards("2C"), cards("2H 3H 9S HD", from: 50)], discard: "6C")
        game.current = 1
        await game.aiTurn(1)
        #expect(game.stockDrawn)
        #expect(!game.discardIsFree)
    }

    /// Computer players must not pass the single card to each other endlessly.
    @Test func computerGamesStillEnd() async {
        for seed in 0..<100 {
            let game = Game()
            game.aiPauseScale = 0
            game.nextSeed = UInt32(5000 + seed)
            game.freeSingleDiscard = true
            game.players = (0..<4).map { Player(id: $0, isHuman: false, difficulty: $0 < 2 ? .normal : .hard) }
            game.endScore = 0
            game.started = true
            game.newRound()
            var steps = 0
            while !game.stockDrawn && game.roundResult == nil && steps < 20_000 {
                await Task.yield()
                steps += 1
            }
            #expect(game.stockDrawn || game.roundResult != nil, "ronde \(seed) blijft hangen op de losse kaart")
            #expect(Set(game.allCards.map(\.id)).count == 108)
            game.stop()
        }
    }
}
