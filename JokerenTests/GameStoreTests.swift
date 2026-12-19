import Foundation
import Testing
@testable import Jokeren

@MainActor
@Suite("Overzicht van spellen en bewaren")
struct GameStoreTests {
    init() { Language.current = .dutch }

    private func tempFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("JokerenTests-\(UUID().uuidString)")
    }

    private func jsonFiles(_ folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".json") }
    }

    /// Wacht tot de computer klaar is en jij aan de beurt bent (of de ronde voorbij is).
    private func waitForHuman(_ game: Game) async {
        for _ in 0..<2000 where !game.isStable { await Task.yield() }
    }

    @Test func snapshotRoundTripKeepsTheGame() throws {
        let game = makeGame(
            hands: [cards("2C 5H *"), cards("9S 9H", from: 50)],
            stock: cards("4S 7D", from: 100),
            discard: cards("3C", from: 110),
            melds: [meld("5H * 7H", id: 3)],
            opened: [true, false],
            phase: .play,
            minOpen: 40,
            endScore: 150
        )
        game.round = 2
        game.players[1].score = 17
        game.exactSetSwap = true
        game.jokerToHand = false
        game.log = ["een", "twee"]

        let data = try JSONEncoder().encode(game.snapshot)
        let copy = Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: data))

        #expect(copy.id == game.id)
        #expect(copy.players.map(\.hand) == game.players.map(\.hand))
        #expect(copy.players.map(\.opened) == [true, false])
        #expect(copy.players[1].score == 17)
        #expect(copy.stock == game.stock)
        #expect(copy.discard == game.discard)
        #expect(copy.melds.map(\.id) == [3])
        #expect(copy.melds[0].info.layout == game.melds[0].info.layout, "de joker stelt nog steeds dezelfde kaart voor")
        #expect(copy.phase == .play)
        #expect(copy.round == 2)
        #expect(copy.minOpen == 40)
        #expect(copy.endScore == 150)
        #expect(copy.exactSetSwap)
        #expect(!copy.jokerToHand)
        #expect(copy.log == ["een", "twee"])
    }

    @Test func severalComputerGamesAtOnce() async {
        let store = GameStore(folder: nil, aiPauseScale: 0)
        let first = store.newComputerGame(GameSetup(opponents: 1))
        let second = store.newComputerGame(GameSetup(opponents: 3, difficulty: .hard))
        #expect(first.id != second.id)
        #expect(store.games.count == 2)
        #expect(store.game(first.id)?.players.count == 2)
        #expect(store.game(second.id)?.players.count == 4)
        await waitForHuman(first)
        await waitForHuman(second)
        #expect(store.running.count == 2)
        #expect(store.finishedGames.isEmpty)
        #expect(store.running.allSatisfy { $0.status == .yourTurn || $0.round > 0 })
    }

    @Test func gamesAreSavedAndLoadedAgain() async throws {
        let folder = tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        let store = GameStore(folder: folder, aiPauseScale: 0)
        let a = store.newComputerGame(GameSetup(opponents: 2, minOpen: 40))
        let b = store.newComputerGame(GameSetup(opponents: 1))
        await waitForHuman(a)
        await waitForHuman(b)
        store.saveAll()
        #expect(jsonFiles(folder).count == 2)

        let reloaded = GameStore(folder: folder, aiPauseScale: 0)
        #expect(Set(reloaded.games.keys) == [a.id, b.id])
        let copy = try #require(reloaded.game(a.id))
        #expect(copy.minOpen == 40)
        #expect(copy.players.map(\.hand) == a.players.map(\.hand))
        #expect(copy.current == a.current)
        #expect(copy.round == a.round)
    }

    @Test func computerTurnContinuesAfterLoading() async throws {
        let folder = tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        // Een spel dat bewaard werd aan het begin van een beurt van de computer.
        let game = makeGame(
            hands: [cards("2C 3D"), cards("9S 9H 2D 5C", from: 50)],
            stock: cards("4S 8H 10C", from: 100),
            discard: cards("VD", from: 110)
        )
        game.current = 1
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(game.snapshot)
            .write(to: folder.appendingPathComponent("\(game.id.uuidString).json"))

        let store = GameStore(folder: folder, aiPauseScale: 0)
        let loaded = try #require(store.game(game.id))
        await waitForHuman(loaded)
        #expect(loaded.current == 0, "na het laden speelt de computer zijn beurt af")
        #expect(loaded.players[1].hand.count == 4, "één kaart gepakt en één afgelegd")
        #expect(store.running.first?.status == .yourTurn)
    }

    @Test func finishedGameIsMarkedAndListedSeparately() async {
        let store = GameStore(folder: nil, aiPauseScale: 0)
        let game = store.newComputerGame(GameSetup(opponents: 1, endScore: 0))
        await waitForHuman(game)
        // Jij gaat uit met je laatste kaart: met "1 ronde" is het spel dan voorbij.
        game.players[0].hand = cards("5H")
        game.current = 0
        game.phase = .play
        game.select("5H")
        game.humanDiscard()
        #expect(game.finished)
        #expect(game.roundResult?.gameOver == true)
        #expect(store.running.isEmpty)
        #expect(store.finishedGames.map(\.id) == [game.id])
        #expect(store.finishedGames.first?.status == .finished(won: true))
        #expect(store.finishedGames.first?.champions == ["Jij"])
    }

    @Test func statusShowsWhoseTurnItIs() {
        let game = makeGame(hands: [cards("2C"), cards("3C", from: 50)])
        #expect(game.summary.status == .yourTurn)
        game.current = 1
        #expect(game.summary.status == .waiting(player: "Anna"))
        #expect(game.summary.opponents == ["Anna"])
    }

    @Test func deleteRemovesGameAndFile() async {
        let folder = tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = GameStore(folder: folder, aiPauseScale: 0)
        let game = store.newComputerGame(GameSetup(opponents: 1))
        await waitForHuman(game)
        #expect(jsonFiles(folder).count == 1)
        store.delete(game.id)
        #expect(store.games.isEmpty)
        #expect(jsonFiles(folder).isEmpty)
    }

    @Test func againstNamesTheOpponents() {
        let nl = Strings(language: .dutch)
        let en = Strings(language: .english)
        #expect(nl.against(["Anna"]) == "Tegen Anna")
        #expect(nl.against(["Anna", "Bram", "Cor"]) == "Tegen Anna, Bram en Cor")
        #expect(en.against(["Anna", "Bram"]) == "Against Anna and Bram")
    }
}
