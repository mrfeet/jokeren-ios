import Foundation
import Observation

/// Waar een spel gespeeld wordt.
///
/// Nu zijn er alleen spellen tegen de computer, die helemaal op dit toestel lopen. Het overzicht
/// werkt met `GameSummary` en niet direct met `Game`, zodat er later online spellen bij kunnen
/// komen: die krijgen een eigen soort, en hun samenvatting komt dan van de server in plaats van
/// uit een `Game` op dit toestel. Elk spel heeft een eigen id, dus er kunnen er zoveel tegelijk
/// lopen als je wilt.
enum GameKind: String, Codable {
    /// Tegen computerspelers, op dit toestel.
    case computer
    /// Met andere mensen, via Game Center. Staat niet in `GameStore`.
    case online
}

/// Hoe een spel er in het overzicht bij staat.
enum GameStatus: Equatable {
    /// Jij bent aan de beurt (of moet de uitslag van de ronde nog bekijken).
    case yourTurn
    /// Een andere speler is aan de beurt.
    case waiting(player: String)
    /// Het spel is uit; `won` als jij (eventueel samen met anderen) de minste strafpunten hebt.
    case finished(won: Bool)

    var isFinished: Bool {
        if case .finished = self { return true }
        return false
    }
}

/// Eén regel in het overzicht van spellen.
struct GameSummary: Identifiable, Equatable {
    struct Score: Equatable, Identifiable {
        let id: Int
        let name: String
        let score: Int
    }

    let id: UUID
    let kind: GameKind
    let status: GameStatus
    /// Namen van de tegenstanders.
    let opponents: [String]
    let difficulty: Difficulty?
    let round: Int
    /// Strafpunten per speler, jij eerst.
    let scores: [Score]
    /// Namen van de winnaar(s) als het spel uit is.
    let champions: [String]
    let createdAt: Date
    let updatedAt: Date
}

extension Game {
    /// De samenvatting van dit spel voor het overzicht.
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

/// Alle spellen op dit toestel: de lopende en de afgelopen.
///
/// Elk spel wordt als los JSON-bestand bewaard (`<id>.json`) in de map `Games` van Application Support,
/// zodat spellen na het afsluiten van de app gewoon verder kunnen.
@MainActor
@Observable
final class GameStore {
    /// De spellen tegen de computer die op dit toestel lopen of liepen, op id.
    private(set) var games: [UUID: Game] = [:]

    /// Map waarin de spellen bewaard worden; `nil` = niets bewaren (voor tests en previews).
    @ObservationIgnored private let folder: URL?
    /// Denkpauzes van de computer, doorgegeven aan elk spel (0 in tests).
    @ObservationIgnored var aiPauseScale: Double = 1

    init(folder: URL? = GameStore.defaultFolder, aiPauseScale: Double = 1) {
        self.folder = folder
        self.aiPauseScale = aiPauseScale
        load()
    }

    nonisolated static var defaultFolder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Games", isDirectory: true)
    }

    // MARK: Overzicht

    /// Alle spellen, het laatst gespeelde eerst.
    var summaries: [GameSummary] {
        games.values.map(\.summary).sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Spellen die nog bezig zijn: eerst die waarin jij aan de beurt bent.
    var running: [GameSummary] {
        let all = summaries.filter { !$0.status.isFinished }
        return all.filter { $0.status == .yourTurn } + all.filter { $0.status != .yourTurn }
    }

    var finishedGames: [GameSummary] { summaries.filter(\.status.isFinished) }

    func game(_ id: UUID) -> Game? { games[id] }

    // MARK: Spellen beginnen en verwijderen

    /// Begint een nieuw spel tegen de computer. De andere spellen lopen gewoon door.
    @discardableResult
    func newComputerGame(_ setup: GameSetup) -> Game {
        let game = Game()
        attach(game)
        game.newGame(opponents: setup.opponents, minOpen: setup.minOpen, endScore: setup.endScore,
                     difficulty: setup.difficulty, jokerToHand: setup.jokerToHand,
                     exactSetSwap: setup.exactSetSwap, freeSingleDiscard: setup.freeSingleDiscard,
                     code: setup.code)
        return game
    }

    func delete(_ id: UUID) {
        games[id]?.stop()
        games[id] = nil
        if let url = file(for: id) { try? FileManager.default.removeItem(at: url) }
    }

    /// Bewaart alle spellen die op dit moment veilig te bewaren zijn (als de app naar de achtergrond gaat).
    func saveAll() {
        for game in games.values { game.saveIfStable() }
    }

    // MARK: Bewaren

    private func attach(_ game: Game) {
        game.aiPauseScale = aiPauseScale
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
