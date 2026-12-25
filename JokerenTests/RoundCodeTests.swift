import Foundation
import Testing
@testable import Jokeren

@MainActor
@Suite("Code van een ronde")
struct RoundCodeTests {
    init() { Language.current = .dutch }

    /// A game against the computer in which no computer turn has been played yet.
    private func newGame(_ code: RoundCode?, opponents: Int = 2) -> Game {
        let game = Game()
        game.aiPauseScale = 0
        game.newGame(opponents: opponents, minOpen: 30, endScore: 100, code: code)
        game.stop()
        return game
    }

    private func sameDeal(_ a: Game, _ b: Game) -> Bool {
        a.players.map(\.hand) == b.players.map(\.hand) && a.stock == b.stock
            && a.discard == b.discard && a.current == b.current
    }

    /// Plays out the current round with only (easy) computer players, which also discard randomly.
    /// Returns `true` if the discard pile was reshuffled along the way.
    private func playRound(_ game: Game) async throws -> Bool {
        var reshuffled = false
        // Look during the round, because the history only keeps 80 lines, and at every step of the computer: this
        // loop does not get a turn between all moves when other tests are running too.
        game.onStep = { [unowned game] in
            reshuffled = reshuffled || game.log.prefix(2).contains(L.reshuffled)
        }
        game.newRound()
        for _ in 0..<2_000_000 where game.roundResult == nil { await Task.yield() }
        game.onStep = nil
        _ = try #require(game.roundResult, "de ronde eindigde niet")
        return reshuffled
    }

    private func computerGame(seed: UInt32) -> Game {
        let game = Game()
        game.aiPauseScale = 0
        game.nextSeed = seed
        game.players = (0..<4).map { Player(id: $0, isHuman: false, difficulty: .easy) }
        // Go down late: a round then lasts long enough to use up the draw pile.
        game.minOpen = 70
        game.started = true
        return game
    }

    // MARK: Writing and reading

    @Test func textRoundTrip() {
        for seed: UInt32 in [0, 1, 31, 32, 123_456_789, 0x3FFF_FFFF] {
            for players in 2...4 {
                for starter in 0..<players {
                    let code = RoundCode(seed: seed, players: players, starter: starter)
                    #expect(RoundCode(code.text) == code)
                }
            }
        }
        #expect(RoundCode(seed: 0, players: 2, starter: 1).text == "000000-2-2")
    }

    @Test(arguments: ["k7f2qx-3-1", " K7F2QX - 3 - 1 ", "K7F2QX31", "k7f 2qx 3 1", "K7F2QX–3–1\n"])
    func readsSloppyInput(text: String) {
        #expect(RoundCode(text)?.text == "K7F2QX-3-1")
    }

    @Test func lookalikesAreRead() {
        #expect(RoundCode("OIL000-2-l")?.text == "011000-2-1")
    }

    @Test(arguments: ["", "   ", "K7F2QX", "K7F2Q-3-1", "K7F2QXX-3-1", "K7F2QU-3-1", "K7F2Q!-3-1",
                      "K7F2QX-1-1", "K7F2QX-5-1", "K7F2QX-3-0", "K7F2QX-3-4", "K7F2QX-3-A", "É7F2QX-3-1"])
    func rejectsInvalidInput(text: String) {
        #expect(RoundCode(text) == nil)
    }

    // MARK: Replaying

    @Test(arguments: 2...4)
    func sameCodeGivesSameDeal(players: Int) {
        for starter in 0..<players {
            let code = RoundCode(seed: 987_654, players: players, starter: starter)
            // The chosen number of opponents (here 1) differs: the code wins.
            let a = newGame(code, opponents: 1), b = newGame(code, opponents: 3)
            #expect(a.players.count == players)
            #expect(a.current == starter)
            #expect(a.roundCode == code)
            #expect(sameDeal(a, b))
        }
    }

    @Test func randomGameCanBeReplayedFromItsCode() throws {
        for opponents in 1...3 {
            let game = newGame(nil, opponents: opponents)
            let text = try #require(game.roundCode?.text)
            #expect(sameDeal(game, newGame(RoundCode(text))))
        }
    }

    @Test func differentCodesGiveDifferentDeals() {
        var hands = Set<[Int]>()
        for seed: UInt32 in 0..<200 {
            hands.insert(newGame(RoundCode(seed: seed, players: 2, starter: 0)).players[0].hand.map(\.id))
        }
        #expect(hands.count == 200)
        #expect(Set((0..<20).compactMap { _ in newGame(nil).roundCode?.seed }).count > 1, "zonder code is het willekeurig")
    }

    /// If this order changes, codes noted earlier will deal different cards.
    @Test func shuffleStaysTheSameBetweenVersions() throws {
        var generator = try #require(RoundCode("K7F2QX-3-1")).cardGenerator
        #expect(makeDeck(using: &generator).prefix(8).map(\.id) == [6, 103, 39, 31, 26, 58, 18, 67])
    }

    @Test func wholeGameIncludingReshufflesIsRepeatable() async throws {
        let a = computerGame(seed: 4242), b = computerGame(seed: 4242)
        var reshuffled = false
        for _ in 0..<5 {
            let first = try await playRound(a), second = try await playRound(b)
            #expect(first == second)
            #expect(a.log == b.log)
            #expect(sameDeal(a, b))
            #expect(a.roundCode == b.roundCode)
            reshuffled = reshuffled || first
        }
        #expect(reshuffled, "de aflegstapel moet in deze test minstens één keer geschud zijn")
    }

    @Test func laterRoundCanBeReplayedAsNewGame() throws {
        let game = newGame(nil, opponents: 3)
        let first = try #require(game.roundCode)
        game.newRound()
        game.newRound()
        game.stop()
        let third = try #require(game.roundCode)
        #expect(game.round == 3)
        #expect(third.seed != first.seed)
        let replay = newGame(RoundCode(third.text))
        #expect(replay.round == 1)
        #expect(sameDeal(game, replay))
    }

    @Test func computerChoicesDoNotShiftTheCards() throws {
        let code = try #require(RoundCode("K7F2QX-3-1"))
        var cards = code.cardGenerator, computer = code.computerGenerator
        #expect(cards != computer)
        #expect(cards.next() != computer.next())
    }

    // MARK: Saving

    @Test func savedGameKeepsCodeAndReshufflesTheSame() throws {
        let game = newGame(RoundCode("ZZZZZZ-2-1"))
        let data = try JSONEncoder().encode(game.snapshot)
        let copy = Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: data))
        #expect(copy.roundCode == game.roundCode)
        for g in [game, copy] {
            g.discard += g.stock
            g.stock = []
            g.humanDraw(fromDiscard: false)
        }
        #expect(copy.stock == game.stock)
        for g in [game, copy] {
            g.newRound()
            g.stop()
        }
        #expect(copy.roundCode == game.roundCode)
        #expect(sameDeal(game, copy))
    }

    /// The history shows the code of every round, also after saving and loading.
    @Test func everyPlayedRoundKeepsItsCode() throws {
        let game = newGame(RoundCode("K7F2QX-3-1"))
        var codes = [try #require(game.roundCode)]
        for _ in 0..<2 {
            game.newRound()
            game.stop()
            codes.append(try #require(game.roundCode))
        }
        #expect(game.roundCodes == codes)
        #expect(game.codesByRound.map(\.round) == [3, 2, 1])
        #expect(game.codesByRound.last?.code.text == "K7F2QX-3-1")
        let data = try JSONEncoder().encode(game.snapshot)
        let copy = Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: data))
        #expect(copy.roundCodes == codes)
        game.newGame(opponents: 2, minOpen: 30, endScore: 100)
        game.stop()
        #expect(game.roundCodes == [game.roundCode], "een nieuw spel begint met een lege lijst")
    }

    /// Saved in round 2 by a version that only kept the current code: the numbers must still be right.
    @Test func gameWithOnlyTheCurrentCodeNumbersItsRounds() throws {
        let game = newGame(nil)
        game.newRound()
        game.stop()
        var old = game.snapshot
        old.roundCodes = nil
        let copy = Game(snapshot: old)
        #expect(copy.codesByRound.map(\.round) == [2])
        copy.newRound()
        copy.stop()
        #expect(copy.codesByRound.map(\.round) == [3, 2])
    }

    @Test func gameFromOlderVersionStillLoads() throws {
        let game = newGame(nil)
        let data = try JSONEncoder().encode(game.snapshot)
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        for key in ["roundCode", "roundCodes", "cardRng", "computerRng"] {
            #expect(json.removeValue(forKey: key) != nil)
        }
        let old = try JSONDecoder().decode(Game.Snapshot.self, from: JSONSerialization.data(withJSONObject: json))
        let copy = Game(snapshot: old)
        #expect(copy.roundCode == nil)
        #expect(copy.players.map(\.hand) == game.players.map(\.hand))
        copy.newRound()
        copy.stop()
        #expect(copy.roundCode != nil, "vanaf de volgende ronde is er wel een code")
    }

    @Test func storePassesTheCode() throws {
        let store = GameStore(folder: nil, aiPauseScale: 0)
        let code = try #require(RoundCode("K7F2QX-4-1"))
        let game = store.newComputerGame(GameSetup(opponents: 1, code: code))
        #expect(game.roundCode == code)
        #expect(game.players.count == 4)
    }

    @Test func textsInBothLanguages() {
        let nl = Strings(language: .dutch), en = Strings(language: .english)
        #expect(nl.codeValid(players: 3, starter: 0).hasPrefix("3 spelers, jij begint."))
        #expect(nl.codeValid(players: 3, starter: 1).hasPrefix("3 spelers, Anna begint."))
        #expect(en.codeValid(players: 2, starter: 0).hasPrefix("2 players, you go first."))
        #expect(en.codeValid(players: 2, starter: 1).hasPrefix("2 players, Anna goes first."))
        #expect(nl.codeInvalid != en.codeInvalid)
    }
}
