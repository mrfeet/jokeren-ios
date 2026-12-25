#if DEBUG
import Foundation

/// An in-memory network, for the tests and the demo table. Messages wait until `deliver()`,
/// so that, as on a real network, they arrive later than they were sent.
@MainActor
final class MemoryNetwork {
    struct Sent {
        let from: String
        let to: String
        let data: Data
    }

    fileprivate var players: [String: MemoryTransport] = [:]
    fileprivate var queue: [Sent] = []
    /// Everything that was ever sent, as it went over the wire.
    private(set) var sent: [Sent] = []
    /// For the demo: deliver automatically.
    var automatic = false
    private var scheduled = false

    func join(_ id: String, name: String) -> MemoryTransport {
        let transport = MemoryTransport(local: OnlinePeer(id: id, name: name), network: self)
        players[id] = transport
        return transport
    }

    /// Connects players to each other.
    func connect(_ ids: [String]) {
        for a in ids {
            for b in ids where a < b { link(a, b) }
        }
        for id in ids { players[id]?.complete() }
    }

    func link(_ a: String, _ b: String) {
        guard let first = players[a], let second = players[b], !first.links.contains(b) else { return }
        first.links.insert(b)
        second.links.insert(a)
        first.onEvent?(.connected(second.local))
        second.onEvent?(.connected(first.local))
    }

    func unlink(_ a: String, _ b: String) {
        guard players[a]?.links.remove(b) != nil else { return }
        players[b]?.links.remove(a)
        queue.removeAll { ($0.from == a && $0.to == b) || ($0.from == b && $0.to == a) }
        players[a]?.onEvent?(.disconnected(b))
        players[b]?.onEvent?(.disconnected(a))
    }

    /// One player loses all connections.
    func isolate(_ id: String) {
        for other in (players[id]?.links ?? []).sorted() { unlink(id, other) }
    }

    fileprivate func enqueue(_ message: Sent) {
        guard players[message.from]?.links.contains(message.to) == true else { return }
        sent.append(message)
        queue.append(message)
        guard automatic, !scheduled else { return }
        scheduled = true
        Task { @MainActor in
            self.scheduled = false
            self.deliver()
        }
    }

    /// Sends a handmade message, to imitate a dishonest player.
    func inject(_ data: Data, from: String, to: String) { enqueue(Sent(from: from, to: to, data: data)) }

    /// Delivers all waiting messages, including those that result from them. Returns `true` if anything was delivered.
    @discardableResult
    func deliver() -> Bool {
        var any = false
        while !queue.isEmpty {
            let message = queue.removeFirst()
            any = true
            players[message.to]?.onEvent?(.message(message.data, from: message.from))
        }
        return any
    }

    func name(of id: String) -> String { players[id]?.local.name ?? id }
    fileprivate func peer(_ id: String) -> OnlinePeer { players[id]?.local ?? OnlinePeer(id: id, name: id) }
}

@MainActor
final class MemoryTransport: OnlineTransport {
    let local: OnlinePeer
    private(set) var isComplete = false
    var onEvent: ((TransportEvent) -> Void)?
    fileprivate var links: Set<String> = []
    /// The players the host wants to bring back.
    private(set) var missing: [String] = []
    private let network: MemoryNetwork

    fileprivate init(local: OnlinePeer, network: MemoryNetwork) {
        self.local = local
        self.network = network
    }

    var peers: [OnlinePeer] { links.sorted().map(network.peer) }

    fileprivate func complete() {
        isComplete = true
        onEvent?(.complete)
    }

    func send(_ data: Data, to playerIDs: [String]) {
        for id in playerIDs { network.enqueue(.init(from: local.id, to: id, data: data)) }
    }

    func bringBack(_ playerIDs: [String]?) { missing = playerIDs ?? [] }

    func close() { network.isolate(local.id) }
}
#endif
