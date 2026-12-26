import Foundation
import GameKit
import Observation

/// A table you can still return to, even after the app has been closed. Your seat belongs to your
/// Game Center player; only the identifier of the table has to be saved.
struct SavedTable: Codable, Equatable {
    var table: String
    var date = Date()

    static let key = "onlineTable"

    static func load(_ defaults: UserDefaults = .standard) -> SavedTable? {
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode(SavedTable.self, from: data),
              saved.date > Date().addingTimeInterval(-6 * 3600) else { return nil }
        return saved
    }

    func save(_ defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    static func clear(_ defaults: UserDefaults = .standard) { defaults.removeObject(forKey: key) }
}

/// Online play in this app: Game Center and the table you are sitting at (at most one at a time).
/// Online games are separate from `GameStore` and are not saved as computer games.
@MainActor
@Observable
final class OnlineSession {
    let gameCenter: GameCenter
    @ObservationIgnored private let achievements: AchievementTracker?
    private(set) var table: OnlineTable?
    private(set) var saved = SavedTable.load()
    /// The Play online screen is open.
    var isShowingSetup = false

    init(achievements: AchievementTracker? = nil) {
        self.achievements = achievements
        gameCenter = GameCenter(achievements: achievements)
        gameCenter.onMatch = { [weak self] in self?.found($0, $1) }
        gameCenter.onInvite = { [weak self] in self?.isShowingSetup = true }
    }

    private func found(_ match: GKMatch, _ origin: GameCenter.Origin) {
        let transport = GameKitTransport(match: match)
        if case .matchmaker = origin { GKMatchmaker.shared().finishMatchmaking(for: match) }
        if let table, !table.isOver, returns(to: table, origin) {
            use(transport, for: table)
            table.reattach(transport)
            return
        }
        table?.leave()
        var rejoining = false
        if case .rejoin = origin { rejoining = true }
        let new = OnlineTable(transport: transport, rejoining: rejoining)
        new.game.achievements = achievements
        show(new)
        use(transport, for: new)
    }

    /// Does this connection belong to the table that is still open, or is it a new game?
    private func returns(to table: OnlineTable, _ origin: GameCenter.Origin) -> Bool {
        guard table.epoch > 0, table.status == .offline || table.status == .hostLost else { return false }
        switch origin {
        case .matchmaker: return false
        case .rejoin: return true
        case .invite(let sender): return table.state?.players.contains { $0.id == sender } ?? false
        }
    }

    private func use(_ transport: GameKitTransport, for table: OnlineTable) {
        if let id = table.table { transport.tableGroup = GameKitTransport.group(for: id) }
        table.onPlaying = { [weak self, weak transport] id in
            transport?.tableGroup = GameKitTransport.group(for: id)
            let saved = SavedTable(table: id)
            saved.save()
            self?.saved = saved
        }
    }

    func show(_ table: OnlineTable) { self.table = table }

    /// "Back to the table": with the table that is still open, or with the saved one after a restart.
    func rejoin() {
        guard let id = table?.table ?? saved?.table else { return }
        gameCenter.rejoin(table: id)
    }

    func leave() {
        gameCenter.cancelSearch()
        table?.leave()
        table = nil
        SavedTable.clear()
        saved = nil
    }
}
