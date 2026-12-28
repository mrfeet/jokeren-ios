import AVFoundation
import Testing
@testable import Jokeren

/// The game option "Hints": what wiggles when you do nothing, and the option itself.
@MainActor
@Suite(.serialized)
struct HintTests {
    private let table = [meld("5H 6H 7H", id: 1, from: 500), meld("9S 9H 9D", id: 2, from: 510)]

    private func ids(_ game: Game, _ names: String) -> Set<Int> {
        game.select(names)
        defer { game.selected = [] }
        return game.selected
    }

    private func playing(_ hand: String, opened: Bool = true, melds: [Meld]? = nil) -> Game {
        makeGame(hands: [cards(hand), cards("2S", from: 90)], discard: cards("4D", from: 300),
                 melds: melds ?? table, opened: [opened, true], phase: .play)
    }

    @Test func pilesWhenYouHaveToDraw() {
        let game = makeGame(hands: [cards("8H"), []], discard: cards("4D", from: 300))
        #expect(game.turnHint == TurnHint(piles: true))
        game.current = 1
        #expect(game.turnHint == nil)
    }

    /// The sound is in the app, lasts at least as long as the wiggle, and is over before the next one.
    @Test func soundFitsTheWiggle() throws {
        let sound = try AVAudioPlayer(contentsOf: #require(HintSound.url))
        #expect(sound.duration >= Wiggle.duration)
        #expect(Duration.seconds(sound.duration) < TurnHint.interval)
    }

    @Test func nothingWithoutHints() {
        let game = playing("8H 2C")
        game.hints = false
        #expect(game.turnHint == nil)
        game.phase = .draw
        #expect(game.turnHint == nil)
    }

    @Test func layingOffShowsTheCardAndItsMeld() {
        let game = playing("HS 8H 2C")
        #expect(game.turnHint == TurnHint(cards: ids(game, "8H"), melds: [1]))
        game.select("8H")
        #expect(game.turnHint == TurnHint(cards: game.selected, melds: [1]))
    }

    @Test func aMeldInYourHandComesFirst() {
        let game = playing("8H 2C 3C 4C HS")
        #expect(game.turnHint == TurnHint(cards: ids(game, "2C 3C 4C")))
        game.select("2C 3C 4C")
        #expect(game.turnHint == TurnHint(button: .layMeld))
    }

    @Test func swappingAJokerOnlyIfYouMayKeepIt() {
        let game = playing("9C HS", melds: [meld("9S 9H 9D *", id: 3)])
        #expect(game.turnHint == TurnHint(cards: ids(game, "9C"), melds: [3]))
        game.jokerToHand = false
        #expect(game.turnHint == TurnHint(button: .discard))
    }

    @Test func aJokerIsKeptUntilYouCanGoOut() {
        #expect(playing("* HS 2C 4D").turnHint == TurnHint(button: .discard))
        // With three cards left a new meld is no longer possible: one has to be left to discard.
        for hand in ["* HS 2C", "* HS"] {
            let last = playing(hand)
            #expect(last.turnHint?.cards == ids(last, "*"))
            #expect(last.turnHint?.melds == [1, 2])
        }
    }

    @Test func theLastCardIsDiscarded() {
        let game = playing("8H")
        #expect(game.turnHint == TurnHint(button: .discard))
        game.select("8H")
        #expect(game.turnHint == TurnHint(button: .discard))
        #expect(!game.lightsUp(game.melds[0]))
    }

    @Test func aMeldNeverTakesTheWholeHand() {
        let run = playing("2C 3C 4C 5C")
        #expect(run.turnHint == TurnHint(cards: ids(run, "3C 4C 5C")))
        run.select("2C 3C 4C 5C")
        #expect(run.turnHint?.button == nil)
        #expect(playing("2C 3C 4C").turnHint == TurnHint(button: .discard))
        // The same for going down.
        let down = playing("BS BH BD 2C 3C 4C", opened: false)
        #expect(down.turnHint == TurnHint(cards: ids(down, "BS BH BD")))
    }

    @Test func goingDown() {
        let enough = playing("HS HD HC 2C 8H", opened: false)
        #expect(enough.turnHint == TurnHint(cards: ids(enough, "HS HD HC")))
        enough.select("HS HD HC")
        enough.humanMeld()
        #expect(enough.turnHint == TurnHint(button: .goDown))
        // Too few points: laying off is not allowed yet either.
        #expect(playing("2C 3C 4C 8H", opened: false).turnHint == TurnHint(button: .discard))
    }

    @Test func theTakenDiscardHasToBeUsed() {
        let game = playing("8H 2C 3S HD")
        game.tookID = ids(game, "HD").first
        #expect(game.turnHint == TurnHint(button: .putDiscardBack))
        game.tookID = ids(game, "8H").first
        #expect(game.turnHint == TurnHint(cards: ids(game, "8H"), melds: [1]))
        // Before going down there are too few points.
        game.players[0].opened = false
        #expect(game.turnHint == TurnHint(button: .putDiscardBack))
    }

    @Test func aSwappedJokerHasToGoBack() {
        let game = playing("3C HS 7D", melds: [meld("2C * 4C", id: 3)])
        game.jokerToHand = false
        game.select("3C")
        let slot = game.melds[0].info.layout.first { $0.card.isJoker }
        game.tapMeld(3, slot: slot)
        game.selected = []
        #expect(game.turnHint == TurnHint(cards: ids(game, "*"), melds: [3]))
    }

    @Test func everythingLightsUpWithoutHints() {
        let game = playing("8H HS", melds: table + [meld("2C * 4C", id: 3, from: 520)])
        game.hints = false
        func lit() -> [Int] { game.melds.filter(game.lightsUp).map(\.id) }
        #expect(lit().isEmpty)
        game.select("HS")
        #expect(lit() == [1, 2, 3])
        #expect(game.melds.map { game.litJokers(in: $0).count } == [0, 0, 1])
        game.select("8H HS")
        #expect(lit() == [1, 2, 3])
        #expect(game.melds.allSatisfy { game.litJokers(in: $0).isEmpty })
        game.hints = true
        game.select("8H")
        #expect(lit() == [1])
    }

    @Test func theOptionIsKeptEverywhere() throws {
        let defaults = try #require(UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)"))
        #expect(GameSetup.load(defaults).hints, "standaard aan")
        SavedRuleSet(name: "Zonder", hints: false).apply(to: defaults)
        let setup = GameSetup.load(defaults)
        #expect(!setup.hints)
        #expect(!SavedRuleSet(name: "A", defaults: defaults).setup.hints)
        #expect(!SavedRuleSet(name: "A").sameRules(as: SavedRuleSet(name: "A", hints: false)))
        #expect(Strings(language: .dutch).optionsSummary(setup).hasSuffix("zonder hints"))

        // Online, also from a host with an older version.
        let options = try JSONEncoder().encode(Wire.Options(setup))
        #expect(try !JSONDecoder().decode(Wire.Options.self, from: options).setup.hints)
        var json = try #require(JSONSerialization.jsonObject(with: options) as? [String: Any])
        json["hints"] = nil
        #expect(try JSONDecoder().decode(Wire.Options.self, from: JSONSerialization.data(withJSONObject: json)).hints)

        // Saved games, also from an older version.
        let game = playing("8H 2C")
        game.hints = false
        let saved = try JSONEncoder().encode(game.snapshot)
        #expect(Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: saved)).hints == false)
        var old = try #require(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        old["hints"] = nil
        let data = try JSONSerialization.data(withJSONObject: old)
        #expect(Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: data)).hints)
    }
}
