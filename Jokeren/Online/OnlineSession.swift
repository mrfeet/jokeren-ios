import Foundation
import GameKit
import Observation

/// Een tafel waar je nog naar terug kunt, ook nadat de app is afgesloten. Je plaats hoort bij je
/// Game Center-speler; alleen het kenmerk van de tafel hoeft bewaard te worden.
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

/// Online spelen in deze app: Game Center en de tafel waar je aan zit (hooguit één tegelijk).
/// Online spellen staan los van `GameStore` en worden niet als computerspel bewaard.
@MainActor
@Observable
final class OnlineSession {
    let gameCenter = GameCenter()
    private(set) var table: OnlineTable?
    private(set) var saved = SavedTable.load()
    /// Het scherm Online spelen is open.
    var isShowingSetup = false

    init() {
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
        show(new)
        use(transport, for: new)
    }

    /// Hoort deze verbinding bij de tafel die nog open staat, of is het een nieuw spel?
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

    /// "Terug naar tafel": met de tafel die nog open staat, of met de bewaarde na een herstart.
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
