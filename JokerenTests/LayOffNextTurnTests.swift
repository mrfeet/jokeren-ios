import Foundation
import Testing
@testable import Jokeren

/// The rule `layOffNextTurn`: in the turn in which you go down, you do not lay off on melds of
/// others and do not swap their jokers.
@MainActor
@Suite("Aanleggen na het uitkomen", .serialized)
struct LayOffNextTurnTests {
    init() { Language.current = .dutch }

    /// You (HS HH HD = 30 points) can go down; Anna's run takes the 8♥ and has a joker for the 6♥.
    private func game(_ hand: String = "HS HH HD 8H 6H HC 2C 3S", on: Bool = true) -> Game {
        let game = makeGame(hands: [cards(hand), cards("2S 4D 9C", from: 50)], stock: cards("4S 8C BS 6D", from: 100),
                            discard: cards("3D", from: 110), melds: [meld("5H * 7H", id: 1)], opened: [false, true], phase: .play)
        game.players[1].isHuman = true
        game.layOffNextTurn = on
        return game
    }

    private func goDown(_ game: Game) {
        game.select("HS HH HD")
        game.humanMeld()
        game.humanOpen()
        #expect(game.me.opened && game.openedThisTurn)
    }

    private func own(_ game: Game) -> Meld { game.melds.first { $0.ownerID == 0 }! }

    @Test func notOnAnotherMeldInTheSameTurnButFromTheNext() throws {
        let game = game()
        goDown(game)
        #expect(game.message == L.openedMessage(layOffNextTurn: true) && !game.warning)
        game.select("8H")
        #expect(!game.selectionFits(game.melds[0]))
        game.tapMeld(1, slot: nil)
        #expect(game.message == L.waitToLayOff && game.warning)
        #expect(game.melds[0].cards.count == 3 && game.me.hand.contains { $0.suit == .hearts && $0.rank == 8 })

        game.select("2C")
        game.humanDiscard()
        #expect(game.current == 1 && !game.openedThisTurn)
        // Anna went down in an earlier turn: she may lay off on your meld.
        try game.perform(.draw(fromDiscard: false), by: 1)
        #expect(game.mayChange(1, own(game)))
        try game.perform(.discard(50), by: 1)

        game.humanDraw(fromDiscard: false)
        game.select("8H")
        #expect(game.selectionFits(game.melds[0]))
        game.tapMeld(1, slot: nil)
        #expect(game.melds[0].cards.count == 4)
    }

    @Test func yourOwnMeldIsAllowed() {
        let game = game()
        goDown(game)
        game.select("HC")
        #expect(game.selectionFits(own(game)))
        game.tapMeld(own(game).id, slot: nil)
        #expect(own(game).cards.count == 4)
    }

    @Test(arguments: [true, false]) func jokerOfAnotherPlayer(on: Bool) throws {
        let game = game(on: on)
        goDown(game)
        let slot = try #require(game.melds[0].info.layout.first { $0.card.isJoker })
        game.select("6H")
        #expect(game.swappableJokers(in: game.melds[0]).isEmpty == on)
        let six = try #require(game.selectedCards.first)
        if on {
            #expect(throws: MoveError.waitToSwap) {
                try game.perform(.swap(meld: 1, joker: slot.card.id, card: six.id), by: 0)
            }
        }
        game.tapMeld(1, slot: slot)
        #expect(game.me.hand.contains { $0.isJoker } == !on)
        #expect((game.message == L.waitToSwap) == on)
        guard on else { return }
        // From your next turn it is allowed.
        game.select("2C")
        game.humanDiscard()
        try game.perform(.draw(fromDiscard: false), by: 1)
        try game.perform(.discard(50), by: 1)
        game.humanDraw(fromDiscard: false)
        game.select("6H")
        game.tapMeld(1, slot: slot)
        #expect(game.me.hand.contains { $0.isJoker })
    }

    @Test func yourOwnJokerMayBeSwapped() throws {
        let game = game("10H * VH HD 8S BH 2C 3S")
        game.select("10H * VH")
        game.humanMeld()
        game.humanOpen()
        #expect(game.me.opened)
        game.select("BH")
        game.tapMeld(own(game).id, slot: try #require(own(game).info.layout.first { $0.card.isJoker }))
        #expect(game.me.hand.contains { $0.isJoker })
    }

    @Test(arguments: [Difficulty.normal, .hard]) func theComputerLeavesJokersOfOthers(level: Difficulty) async {
        for on in [true, false] {
            let game = makeGame(hands: [cards("2C 3S 4D"), cards("HS HH HD 6H 2S 4C 9D", from: 50)],
                                stock: cards("6D BS 6C 9S", from: 100), discard: cards("3D", from: 110),
                                melds: [meld("5H * 7H", id: 1, owner: 0)], opened: [true, false])
            game.players[1].difficulty = level
            game.layOffNextTurn = on
            game.current = 1
            await game.aiTurn(1)
            #expect(game.players[1].opened)
            #expect(game.melds[0].cards.contains { $0.isJoker } == on)
        }
    }

    @Test func withoutTheRuleYouLayOffRightAway() {
        let game = game(on: false)
        goDown(game)
        #expect(game.message == L.openedMessage(layOffNextTurn: false))
        game.select("8H")
        game.tapMeld(1, slot: nil)
        #expect(game.melds[0].cards.count == 4)
    }

    /// The host of an online game checks the move itself.
    @Test func theMoveItselfIsRefused() throws {
        let game = game()
        goDown(game)
        game.select("8H")
        let info = try #require(analyzeAll(game.melds[0].cards + game.selectedCards).first)
        let move = GameMove.layOff(meld: 1, MeldPlan(game.selectedCards, as: info))
        #expect(throws: MoveError.waitToLayOff) { try game.perform(move, by: 0) }
    }

    /// Putting the taken discard back and drawing again is still the same turn.
    @Test func aTakenDiscardCanGoBackAfterGoingDown() {
        let game = game("HS HH HD 6H HC 2C 3S")
        game.phase = .draw
        game.discard = cards("8H", from: 110)
        game.humanDraw(fromDiscard: true)
        // Laying off is no use for the taken card, so going down is no way to use it.
        #expect(game.turnHint == TurnHint(button: .putDiscardBack))
        goDown(game)
        #expect(game.turnHint == TurnHint(button: .putDiscardBack))
        game.undoTake()
        game.humanDraw(fromDiscard: true)
        game.select("8H")
        game.tapMeld(1, slot: nil)
        #expect(game.message == L.waitToLayOff)
    }

    @Test func hintsFollowTheRule() {
        for on in [true, false] {
            let game = game("HS HH HD 8H 2C", on: on)
            goDown(game)
            #expect(game.turnHint == (on ? TurnHint(button: .discard) : TurnHint(cards: [3], melds: [1])))
        }
    }

    @Test func hintsForAJokerFollowTheRule() {
        for on in [true, false] {
            let game = game("HS HH HD 6H 2C", on: on)
            goDown(game)
            #expect(game.turnHint == (on ? TurnHint(button: .discard) : TurnHint(cards: [3], melds: [1])))
        }
    }

    @Test(arguments: Difficulty.allCases) func theComputerFollowsTheRule(level: Difficulty) async {
        for on in [true, false] {
            let game = makeGame(hands: [cards("2C 3S 4D"), cards("HS HH HD 8H 2S 4C", from: 50)],
                                stock: cards("6D BS 6C 9S", from: 100), discard: cards("3D", from: 110),
                                melds: [meld("5H 6H 7H", id: 1, owner: 0)], opened: [true, false])
            game.players[1].difficulty = level
            game.layOffNextTurn = on
            game.current = 1
            await game.aiTurn(1)
            #expect(game.players[1].opened)
            #expect(game.melds[0].cards.count == (on ? 3 : 4))
            #expect(!game.openedThisTurn)
            guard on, game.players[1].hand.contains(where: { $0.id == 53 }) else { continue }
            game.current = 1
            game.phase = .draw
            await game.aiTurn(1)
            #expect(game.melds[0].cards.count == 4, "een beurt later wel")
        }
    }

    /// In whole rounds between computer players: after going down only lines about own melds until the discard.
    @Test func wholeRoundsFollowTheRule() async {
        var wentDown = 0
        for seed in 0..<20 {
            let game = Game()
            game.aiPauseScale = 0
            game.nextSeed = UInt32(7000 + seed)
            game.players = (0..<4).map { Player(id: $0, isHuman: false, difficulty: $0 < 2 ? .normal : .hard) }
            game.endScore = 0
            game.started = true
            // What was on the table of others when the current player went down.
            var others: [Int: [Int]]?
            game.onStep = {
                guard game.openedThisTurn else { others = nil; return }
                let now = Dictionary(uniqueKeysWithValues: game.melds.filter { $0.ownerID != game.current }.map { ($0.id, $0.cards.map(\.id)) })
                if others == nil { wentDown += 1 }
                #expect(others == nil || others == now)
                others = now
            }
            game.newRound()
            var steps = 0
            while game.roundResult == nil && steps < 200_000 { await Task.yield(); steps += 1 }
            #expect(game.roundResult != nil)
            #expect(Set(game.allCards.map(\.id)).count == 108)
            game.stop()
        }
        #expect(wentDown > 0)
    }

    @Test func isOnByDefaultAndKeptInRuleSets() throws {
        let defaults = try #require(UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)"))
        #expect(GameSetup.load(defaults).layOffNextTurn && Game().layOffNextTurn)
        defaults.set(false, forKey: OptionKey.layOffNextTurn)
        let set = SavedRuleSet(name: "Thuis", defaults: defaults)
        #expect(!set.layOffNextTurn && !set.sameRules(as: SavedRuleSet(name: "Thuis")))
        #expect(SavedRuleSet.decodeList(SavedRuleSet.encodeList([set])) == [set])
        #expect(L.optionsSummary(set.setup).hasSuffix("direct aanleggen en ruilen"))
        #expect(!Wire.Options(set.setup).setup.layOffNextTurn)
        SavedRuleSet(name: "Standaard").apply(to: defaults)
        #expect(GameSetup.load(defaults).layOffNextTurn)
        // A set from an older version gets the default.
        #expect(SavedRuleSet.decodeList(Data(#"[{"name":"Oud"}]"#.utf8)).first?.layOffNextTurn == true)
    }

    @Test func survivesSavingAndOldGamesKeepTheirRules() throws {
        let game = game()
        goDown(game)
        let data = try JSONEncoder().encode(game.snapshot)
        let copy = Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: data))
        #expect(copy.layOffNextTurn && copy.openedThisTurn)

        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["layOffNextTurn"] = nil
        json["openedThisTurn"] = nil
        let old = Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: JSONSerialization.data(withJSONObject: json)))
        #expect(!old.layOffNextTurn)
    }

    @Test func theRulesTextFollowsTheRule() {
        for (language, text) in [(Language.dutch, "hun jokers nog niet ruilen"), (.english, "or swap their jokers yet")] {
            func adding(_ on: Bool) -> String {
                Strings(language: language).rules(minOpen: 30, layOffNextTurn: on).first { $0.topic == .adding }!.text
            }
            #expect(adding(true).contains(text) && !adding(false).contains(text))
        }
    }
}
