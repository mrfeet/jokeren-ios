import Foundation
import Testing
@testable import Jokeren

@MainActor
@Suite("Patstelling: niemand kan nog uitgaan")
struct StuckTests {
    init() { Language.current = .dutch }

    private let fullSets = [meld("5S 5H 5D 5C", id: 1, from: 500), meld("9S 9H 9D 9C", id: 2, from: 510)]

    /// Between two turns: is this a deadlock?
    private func stuck(_ melds: [Meld], hands: [String] = ["2S", "HD"], stock: String = "3C 7D", discard: String = "8H",
                       exactSetSwap: Bool = false) -> Bool {
        let game = makeGame(hands: hands.enumerated().map { cards($1, from: 20 * $0) }, stock: cards(stock, from: 100),
                            discard: cards(discard, from: 200), melds: melds, opened: hands.map { _ in true })
        game.exactSetSwap = exactSetSwap
        return game.isStuck
    }

    // MARK: Detecting

    @Test func fullSetsAreStuckWithTwoToFourPlayers() {
        #expect(stuck(fullSets))
        #expect(stuck(fullSets, hands: ["2S", "HD", "AS"]))
        #expect(stuck(fullSets, hands: ["2S", "HD", "AS", "*"]), "ook een joker past niet bij een volle set")
    }

    /// With two cards you have three in your turn: a new meld would leave nothing to discard.
    @Test func stuckWithTwoCardsButNotWithThree() {
        #expect(stuck(fullSets, hands: ["2S", "HD 3S"]))
        #expect(stuck(fullSets, hands: ["2S 2H", "HD HC"]))
        #expect(!stuck(fullSets, hands: ["2S", "HD 3S 4S"]))
        #expect(!stuck(fullSets, hands: ["2S 2H 2D", "HD"]))
        #expect(!stuck(fullSets + [meld("6S 6H 6D", id: 3)], hands: ["2S 2H", "HD HC"], stock: "6C"))
    }

    @Test func notStuckWhileARunCanGrow() {
        let run = meld("5H 6H 7H", id: 3)
        #expect(!stuck(fullSets + [run], stock: "3C 4H"), "past in de stapel")
        #expect(!stuck(fullSets + [run], discard: "8H 2D"), "past in de aflegstapel")
        #expect(!stuck(fullSets + [run], hands: ["2S", "8H"], discard: "2D"), "past in een hand")
        #expect(stuck(fullSets + [run], stock: "3C 9H", discard: "2D"), "4♥ en 8♥ komen nooit meer")
    }

    @Test func runFromAceToAceCannotGrow() {
        #expect(stuck([meld("AH 2H 3H 4H 5H 6H 7H 8H 9H 10H BH VH HH", id: 3)], stock: "AH *"))
        #expect(!stuck([meld("2H 3H 4H 5H 6H 7H 8H 9H 10H BH VH HH", id: 3)], stock: "AH"))
    }

    @Test func setOfThree() {
        let set = meld("6S 6H 6D", id: 3)
        #expect(!stuck([set], stock: "6C"))
        #expect(stuck([set], stock: "6S 6H"), "de ontbrekende kleur ligt al ergens anders op tafel")
        #expect(!stuck([set], stock: "*"), "alleen een joker past nog")
        #expect(!stuck([set], hands: ["2S", "*"]), "alleen de joker van een ander past nog")
    }

    @Test func jokerOnTheTableCountsOnlyIfItCanBeSwapped() {
        let open = meld("6S 6H 6D", id: 3), withJoker = meld("BS BH BD *", id: 4, from: 520)
        #expect(!stuck([open, withJoker], stock: "BC"), "ruil de joker en leg hem aan bij de zessen")
        #expect(stuck([open, withJoker], stock: "BS"), "de joker komt nooit meer vrij")
        // Set with two jokers: which suit may be swapped in depends on the rule.
        let two = meld("BS BH * *", id: 4, from: 520)
        #expect(!stuck([open, two], stock: "BC"))
        #expect(!stuck([open, two], stock: "BC", exactSetSwap: true))
    }

    // MARK: Outcome

    @Test func humanDiscardEndsTheRound() throws {
        let game = makeGame(hands: [cards("HS 2C"), cards("AS", from: 50), cards("*", from: 60)], stock: cards("3C", from: 100),
                            melds: fullSets, opened: [true, true, true], phase: .play)
        game.players[1].score = 5
        game.select("2C")
        game.humanDiscard()
        let result = try #require(game.roundResult)
        #expect(result.stuck == true && result.winner == nil && result.winnerName == nil && !result.humanWon)
        #expect(result.rows.map(\.points) == [10, 11, 25])
        #expect(result.rows.map(\.total) == [10, 16, 25])
        #expect(game.phase == .roundOver && !game.finished)
        #expect(game.log.first == "Niemand kan nog uitgaan.")
        game.newRound()
        game.stop()
        #expect(game.round == 1 && game.roundResult == nil && game.players[0].hand.count == 13)
    }

    @Test func computerTurnEndsTheRoundAndTheGame() async throws {
        let game = makeGame(hands: [cards("2C"), cards("HS", from: 50)], stock: cards("3C 3D", from: 100),
                            melds: fullSets, opened: [true, true], endScore: 0)
        game.current = 1
        await game.aiTurn(1)
        let result = try #require(game.roundResult)
        #expect(result.stuck == true && result.gameOver && game.finished)
        // The computer would rather not keep the 3 it just drew: it discards the expensive king.
        #expect(result.rows.map(\.points) == [2, 3])
        #expect(result.champions == ["Jij"])
    }

    @Test func roundGoesOnWhenSomethingStillFits() {
        let game = makeGame(hands: [cards("HS 2C"), cards("AS", from: 50)], stock: cards("3C 6C", from: 100),
                            melds: [meld("6S 6H 6D", id: 1)], opened: [true, true], phase: .play)
        game.select("2C")
        game.humanDiscard()
        game.stop()
        #expect(game.roundResult == nil && game.current == 1 && game.phase == .draw)
    }

    /// If only a joker still fits, the computer must not hold on to it forever.
    @Test func computerLaysItsJokerToGoOut() async throws {
        let game = makeGame(hands: [cards("2C"), cards("*", from: 50)], stock: cards("3C 3D", from: 100),
                            melds: [meld("6S 6H 6D", id: 1)], opened: [true, true])
        game.current = 1
        await game.aiTurn(1)
        let result = try #require(game.roundResult)
        #expect(result.winner == 1 && result.stuck == nil)
    }

    @Test func outOfCardsKeepsItsOwnMessage() throws {
        let game = makeGame(hands: [cards("2C"), cards("AS", from: 50)])
        game.humanDraw(fromDiscard: false)
        #expect(try #require(game.roundResult).stuck == nil)
        #expect(game.log.first == "De kaarten zijn op.")
    }

    // MARK: Loading

    @Test(arguments: [0, 1])
    func savedGameThatIsAlreadyStuckEndsAfterLoading(current: Int) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let game = makeGame(hands: [cards("2C"), cards("HS", from: 50)], stock: cards("3C 3D", from: 100),
                            discard: cards("4C", from: 110), melds: fullSets, opened: [true, true])
        game.current = current
        try JSONEncoder().encode(game.snapshot).write(to: folder.appendingPathComponent("\(game.id.uuidString).json"))

        let loaded = try #require(GameStore(folder: folder, aiPauseScale: 0).game(game.id))
        #expect(loaded.roundResult?.stuck == true)
        #expect(loaded.players.map(\.score) == [2, 10])
        // The result was saved: loading again does not count the points twice.
        let again = try #require(GameStore(folder: folder, aiPauseScale: 0).game(game.id))
        #expect(again.roundResult?.stuck == true)
        #expect(again.players.map(\.score) == [2, 10])
    }

    @Test func resultFromOlderVersionStillLoads() throws {
        let game = makeGame(hands: [cards("2C"), cards("AS", from: 50)])
        game.humanDraw(fromDiscard: false)
        let data = try JSONEncoder().encode(game.snapshot)
        // Without a deadlock the new field is absent, exactly as an older version wrote it.
        #expect(!String(decoding: data, as: UTF8.self).contains("stuck"))
        let copy = Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: data))
        #expect(copy.roundResult != nil && copy.roundResult?.stuck == nil)
    }

    @Test func textsInBothLanguages() {
        #expect(Strings(language: .dutch).stuck == "Niemand kan nog uitgaan.")
        #expect(Strings(language: .english).stuck == "No one can go out anymore.")
        #expect(Strings(language: .dutch).rules(minOpen: 30).last?.text.contains("stopt de ronde zonder winnaar") == true)
        #expect(Strings(language: .english).rules(minOpen: 30).last?.text.contains("ends without a winner") == true)
    }
}
