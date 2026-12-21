#if DEBUG
import Foundation

/// Een netwerk in het geheugen, voor de tests en de demo-tafel. Berichten wachten tot `deliver()`,
/// zodat ze net als bij een echt netwerk later aankomen dan ze verstuurd zijn.
@MainActor
final class MemoryNetwork {
    struct Sent {
        let from: String
        let to: String
        let data: Data
    }

    fileprivate var players: [String: MemoryTransport] = [:]
    fileprivate var queue: [Sent] = []
    /// Alles wat ooit verstuurd is, zoals het over de lijn ging.
    private(set) var sent: [Sent] = []
    /// Bij de demo: bezorg vanzelf.
    var automatic = false
    private var scheduled = false

    func join(_ id: String, name: String) -> MemoryTransport {
        let transport = MemoryTransport(local: OnlinePeer(id: id, name: name), network: self)
        players[id] = transport
        return transport
    }

    /// Verbindt spelers onderling.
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

    /// Eén speler verliest alle verbindingen.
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

    /// Verstuurt een zelfgemaakt bericht, om een valse speler na te doen.
    func inject(_ data: Data, from: String, to: String) { enqueue(Sent(from: from, to: to, data: data)) }

    /// Bezorgt alle wachtende berichten, ook die daardoor ontstaan. Geeft `true` als er iets bezorgd is.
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
    /// Wie de gastheer terug wil halen.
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
