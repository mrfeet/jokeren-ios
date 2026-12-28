import Foundation
import Observation

/// Where a game is played.
///
/// For now there are only games against the computer, which run entirely on this device. The overview
/// works with `GameSummary` and not directly with `Game`, so that online games can be added
/// later: those get their own kind, and their summary then comes from the server instead of
/// from a `Game` on this device. Every game has its own id, so as many can run at the same
/// time as you like.
enum GameKind: String, Codable {
    /// Against computer players, on this device.
    case computer
    /// With other people, through Game Center. Not stored in `GameStore`.
    case online
}

/// The status of a game in the overview.
enum GameStatus: Equatable {
    /// It is your turn (or you still have to view the result of the round).
    case yourTurn
    /// It is another player's turn.
    case waiting(player: String)
    /// The game is over; `won` if you have the fewest penalty points (possibly together with others).
    case finished(won: Bool)

    var isFinished: Bool {
        if case .finished = self { return true }
        return false
    }
}

/// One row in the overview of games.
struct GameSummary: Identifiable, Equatable {
    struct Score: Equatable, Identifiable {
        let id: Int
        let name: String
        let score: Int
    }

    let id: UUID
    let kind: GameKind
    let status: GameStatus
    /// Names of the opponents.
    let opponents: [String]
    let difficulty: Difficulty?
    let round: Int
    /// Penalty points per player, you first.
    let scores: [Score]
    /// Names of the winner(s) if the game is over.
    let champions: [String]
    let createdAt: Date
    let updatedAt: Date
}

extension Game {
    /// The summary of this game for the overview.
    var summary: GameSummary { summary(.computer) }

    func summary(_ kind: GameKind) -> GameSummary {
        let lowest = players.map(\.score).min() ?? 0
        let champions = finished ? players.filter { $0.score == lowest } : []
        let status: GameStatus
        if finished {
            status = .finished(won: champions.contains { $0.id == 0 })
        } else if phase == .roundOver || current == 0 || players.isEmpty {
            status = .yourTurn
        } else {
            status = .waiting(player: players[current].name)
        }
        return GameSummary(
            id: id, kind: kind, status: status,
            opponents: players.dropFirst().map(\.name),
            difficulty: kind == .computer ? players.dropFirst().first?.difficulty : nil,
            round: round,
            scores: players.map { .init(id: $0.id, name: $0.name, score: $0.score) },
            champions: champions.map(\.name),
            createdAt: createdAt, updatedAt: updatedAt)
    }
}

/// All games on this device: the running and the finished ones.
///
/// Every game is saved as a separate JSON file (`<id>.json`) in the `Games` folder of Application Support,
/// so that games can simply continue after the app has been closed.
@MainActor
@Observable
final class GameStore {
    /// The games against the computer that are or were running on this device, by id.
    private(set) var games: [UUID: Game] = [:]

    /// Folder in which the games are saved; `nil` = save nothing (for tests and previews).
    @ObservationIgnored private let folder: URL?
    /// The computer's thinking pauses, passed on to every game (0 in tests).
    @ObservationIgnored var aiPauseScale: Double = 1
    /// Where the achievements are counted, passed on to every game.
    @ObservationIgnored var achievements: AchievementTracker? {
        didSet { for game in games.values { game.achievements = achievements } }
    }

    init(folder: URL? = GameStore.defaultFolder, aiPauseScale: Double = 1) {
        self.folder = folder
        self.aiPauseScale = aiPauseScale
        load()
    }

    nonisolated static var defaultFolder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Games", isDirectory: true)
    }

    // MARK: Overview

    /// All games, most recently played first.
    var summaries: [GameSummary] {
        games.values.map(\.summary).sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Games still in progress: first the ones where it is your turn.
    var running: [GameSummary] {
        let all = summaries.filter { !$0.status.isFinished }
        return all.filter { $0.status == .yourTurn } + all.filter { $0.status != .yourTurn }
    }

    var finishedGames: [GameSummary] { summaries.filter(\.status.isFinished) }

    func game(_ id: UUID) -> Game? { games[id] }

    // MARK: Starting and deleting games

    /// Starts a new game against the computer. The other games simply continue.
    @discardableResult
    func newComputerGame(_ setup: GameSetup) -> Game {
        let game = Game()
        attach(game)
        game.newGame(opponents: setup.opponents, minOpen: setup.minOpen, endScore: setup.endScore,
                     difficulty: setup.difficulty, jokerToHand: setup.jokerToHand,
                     exactSetSwap: setup.exactSetSwap, freeSingleDiscard: setup.freeSingleDiscard,
                     layOffNextTurn: setup.layOffNextTurn, hints: setup.hints,
                     code: setup.code)
        return game
    }

    func delete(_ id: UUID) {
        games[id]?.stop()
        games[id] = nil
        if let url = file(for: id) { try? FileManager.default.removeItem(at: url) }
    }

    /// Saves all games that can safely be saved at this moment (when the app goes to the background).
    func saveAll() {
        for game in games.values { game.saveIfStable() }
    }

    // MARK: Saving

    private func attach(_ game: Game) {
        game.aiPauseScale = aiPauseScale
        game.achievements = achievements
        game.onSave = { [weak self] game in self?.write(game) }
        games[game.id] = game
    }

    private func file(for id: UUID) -> URL? {
        folder?.appendingPathComponent("\(id.uuidString).json")
    }

    private func write(_ game: Game) {
        guard let url = file(for: game.id), let folder else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(game.snapshot)
            try data.write(to: url, options: .atomic)
        } catch {
            print("Spel \(game.id) bewaren mislukt: \(error)")
        }
    }

    private func load() {
        guard let folder,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return }
        let decoder = JSONDecoder()
        for url in files where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let snapshot = try? decoder.decode(Game.Snapshot.self, from: data) else { continue }
            let game = Game(snapshot: snapshot)
            attach(game)
            game.resume()
        }
    }
}
