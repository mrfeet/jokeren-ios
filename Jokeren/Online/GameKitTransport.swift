import Foundation
import GameKit

/// Berichten via een GameKit-match: rechtstreeks tussen de toestellen, zonder eigen server.
@MainActor
final class GameKitTransport: NSObject, OnlineTransport {
    let local: OnlinePeer
    var onEvent: ((TransportEvent) -> Void)?
    private(set) var peers: [OnlinePeer] = []
    private let match: GKMatch
    /// Spelers die ooit in deze match zaten, om ze opnieuw uit te kunnen nodigen.
    private var known: [String: GKPlayer] = [:]
    private var missing: Set<String> = []
    private var bringBackTask: Task<Void, Never>?
    private var closed = false
    /// Dit toestel is gastheer. GameKit vraagt daarnaar op een eigen thread.
    private nonisolated(unsafe) var isHosting = false
    /// GameKit nodigt de ander zelf al uit (alleen bij twee spelers).
    private nonisolated(unsafe) var gameKitInvites = false

    init(match: GKMatch) {
        self.match = match
        let me = GKLocalPlayer.local
        local = OnlinePeer(id: me.gamePlayerID, name: me.alias)
        super.init()
        for player in match.players { add(player) }
        match.delegate = self
    }

    var isComplete: Bool { match.expectedPlayerCount == 0 }

    private func add(_ player: GKPlayer) {
        known[player.gamePlayerID] = player
        guard !peers.contains(where: { $0.id == player.gamePlayerID }) else { return }
        // `displayName` is hoe deze speler op dit toestel heet; `alias` is voor iedereen gelijk.
        peers.append(OnlinePeer(id: player.gamePlayerID, name: player.alias))
    }

    func send(_ data: Data, to playerIDs: [String]) {
        let players = match.players.filter { playerIDs.contains($0.gamePlayerID) }
        guard !closed, !players.isEmpty else { return }
        do {
            try match.send(data, to: players, dataMode: .reliable)
        } catch {
            print("Versturen via Game Center mislukt: \(error.localizedDescription)")
        }
    }

    func close() {
        guard !closed else { return }
        closed = true
        bringBack(nil)
        match.delegate = nil
        match.disconnect()
    }

    // MARK: Spelers terughalen
    //
    // Een match heeft geen functie om zelf weer binnen te komen. Alleen de gastheer kan spelers toevoegen
    // (`addPlayers`), en `shouldReinviteDisconnectedPlayer` werkt alleen bij twee spelers. Daarom:
    //   1. de gastheer stuurt de wegvaller één keer een nieuwe uitnodiging via Game Center;
    //   2. daarna zoekt hij in de spelersgroep van deze tafel. De wegvaller zoekt met "Terug naar tafel" in
    //      dezelfde groep. De kenmerken (`playerAttributes`) zorgen dat alleen een gastheer en een
    //      terugkeerder bij elkaar komen, niet twee terugkeerders.

    /// De spelersgroep van een tafel; die is ook het adres voor "Terug naar tafel".
    var tableGroup = 0

    nonisolated static func group(for table: String) -> Int {
        // FNV-1a: op elk toestel hetzelfde (Hasher is dat niet). Klein en positief gehouden.
        var hash: UInt32 = 2_166_136_261
        for byte in table.utf8 { hash = (hash ^ UInt32(byte)) &* 16_777_619 }
        return Int(hash & 0x3FFF_FFFF) + 1000
    }

    nonisolated static let hostAttributes: UInt32 = 0xFFFF_0000
    nonisolated static let returningAttributes: UInt32 = 0x0000_FFFF

    func bringBack(_ playerIDs: [String]?) {
        isHosting = playerIDs != nil
        let new = Set(playerIDs ?? [])
        if new.isEmpty { gameKitInvites = false }
        guard new != missing else { return }
        missing = new
        if bringBackTask != nil {
            bringBackTask?.cancel()
            bringBackTask = nil
            GKMatchmaker.shared().cancel()
        }
        guard !closed, !missing.isEmpty else { return }
        bringBackTask = Task { [weak self] in await self?.searchForMissing() }
    }

    private func searchForMissing() async {
        // Een korte onderbreking lost zichzelf soms op.
        try? await Task.sleep(for: .seconds(3))
        let recipients = missing.compactMap { known[$0] }
        if !gameKitInvites, !recipients.isEmpty, !Task.isCancelled {
            let request = GKMatchRequest()
            request.minPlayers = 2
            request.maxPlayers = max(2, min(4, recipients.count + 1))
            request.recipients = recipients
            request.inviteMessage = L.comeBackInvite
            await add(request, timeout: 30)
        } else {
            // GameKit nodigt zelf al uit; geef dat eerst de tijd.
            try? await Task.sleep(for: .seconds(20))
        }
        while !Task.isCancelled, !closed, !missing.isEmpty, tableGroup != 0 {
            let request = GKMatchRequest()
            request.minPlayers = 2
            request.maxPlayers = max(2, min(4, missing.count + 1))
            request.playerGroup = tableGroup
            request.playerAttributes = Self.hostAttributes
            await add(request, timeout: 60)
            try? await Task.sleep(for: .seconds(3))
        }
    }

    private func add(_ request: GKMatchRequest, timeout: Double) async {
        let timer = Task {
            try await Task.sleep(for: .seconds(timeout))
            GKMatchmaker.shared().cancel()
        }
        defer { timer.cancel() }
        do {
            try await GKMatchmaker.shared().addPlayers(to: match, matchRequest: request)
        } catch {
            print("Speler terughalen lukte nog niet: \(error.localizedDescription)")
        }
    }
}

extension GameKitTransport: GKMatchDelegate {
    // GameKit belooft niet op welke thread het deze functies aanroept; de volgorde blijft zo behouden.
    private nonisolated func onMain(_ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated(work) }
    }

    nonisolated func match(_ match: GKMatch, didReceive data: Data, fromRemotePlayer player: GKPlayer) {
        onMain { [weak self] in self?.onEvent?(.message(data, from: player.gamePlayerID)) }
    }

    nonisolated func match(_ match: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {
        onMain { [weak self] in
            guard let self, !self.closed else { return }
            switch state {
            case .connected:
                self.add(player)
                self.onEvent?(.connected(OnlinePeer(id: player.gamePlayerID, name: player.alias)))
            case .disconnected:
                self.peers.removeAll { $0.id == player.gamePlayerID }
                self.onEvent?(.disconnected(player.gamePlayerID))
            default:
                break
            }
            if self.isComplete { self.onEvent?(.complete) }
        }
    }

    nonisolated func match(_ match: GKMatch, didFailWithError error: Error?) {
        onMain { [weak self] in self?.onEvent?(.failed(error?.localizedDescription ?? L.noMatch)) }
    }

    /// Alleen bij twee spelers: GameKit stuurt de ander dan zelf een nieuwe uitnodiging.
    nonisolated func match(_ match: GKMatch, shouldReinviteDisconnectedPlayer player: GKPlayer) -> Bool {
        // Alleen de gastheer, anders nodigen beide toestellen elkaar uit.
        gameKitInvites = isHosting
        return isHosting
    }
}
