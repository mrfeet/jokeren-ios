import Foundation
import GameKit

/// Messages through a GameKit match: directly between the devices, without a server of our own.
@MainActor
final class GameKitTransport: NSObject, OnlineTransport {
    let local: OnlinePeer
    var onEvent: ((TransportEvent) -> Void)?
    private(set) var peers: [OnlinePeer] = []
    private let match: GKMatch
    /// Players who were ever in this match, so that they can be invited again.
    private var known: [String: GKPlayer] = [:]
    private var missing: Set<String> = []
    private var bringBackTask: Task<Void, Never>?
    private var closed = false
    /// This device is the host. GameKit asks about that on its own thread.
    private nonisolated(unsafe) var isHosting = false
    /// GameKit already invites the other player by itself (only with two players).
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
        // `displayName` is what this player is called on this device; `alias` is the same for everyone.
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

    // MARK: Bringing players back
    //
    // A match has no function to get back in by yourself. Only the host can add players
    // (`addPlayers`), and `shouldReinviteDisconnectedPlayer` only works with two players. Therefore:
    //   1. the host sends the dropped player a new invitation through Game Center, once;
    //   2. after that it searches in the player group of this table. The dropped player searches in the same
    //      group with "Back to the table". The attributes (`playerAttributes`) make sure that only a host and a
    //      returning player are matched, not two returning players.

    /// The player group of a table; it is also the address for "Back to the table".
    var tableGroup = 0

    nonisolated static func group(for table: String) -> Int {
        // FNV-1a: the same on every device (Hasher is not). Kept small and positive.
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
        // A short interruption sometimes resolves itself.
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
            // GameKit already sends an invitation itself; give that some time first.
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
    // GameKit does not promise which thread it calls these functions on; this way the order is preserved.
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

    /// Only with two players: GameKit then sends the other player a new invitation by itself.
    nonisolated func match(_ match: GKMatch, shouldReinviteDisconnectedPlayer player: GKPlayer) -> Bool {
        // Only the host, otherwise both devices invite each other.
        gameKitInvites = isHosting
        return isHosting
    }
}
