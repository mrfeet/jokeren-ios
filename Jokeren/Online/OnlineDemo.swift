#if DEBUG
import Foundation

/// An in-memory demo table, to view the screens without Game Center. Only in Debug builds.
/// Start the app with `-onlineDemo lobby`, `table`, `away`, `computer`, `offline`,
/// `outdated` (this app is too old) or `othersOutdated`.
@MainActor
enum OnlineDemo {
    /// Keeps the simulated other devices alive.
    private static var others: [OnlineTable] = []
    private static var network: MemoryNetwork?

    static func startIfAsked(in session: OnlineSession) -> Bool {
        guard let mode = UserDefaults.standard.string(forKey: "onlineDemo") else { return false }
        let network = MemoryNetwork()
        network.automatic = true
        Self.network = network
        let mine = OnlineTable(transport: network.join("A", name: "Mathieu"))
        others = [("B", "Sanne"), ("C", "Joris")].map { OnlineTable(transport: network.join($0, name: $1)) }
        network.connect(["A", "B", "C"])
        session.show(mine)
        Task {
            try? await Task.sleep(for: .seconds(1))
            if mode == "outdated" || mode == "othersOutdated" {
                for id in mode == "outdated" ? ["B"] : ["B", "C"] {
                    var packet = Wire.Packet(table: nil, epoch: 0, .leave)
                    packet.v += mode == "outdated" ? 1 : -1
                    network.inject(packet.data, from: id, to: "A")
                }
                session.isShowingSetup = true
                return
            }
            if mode == "lobby" {
                session.isShowingSetup = true
                return
            }
            mine.start(GameSetup(difficulty: .normal), bots: 1)
            try? await Task.sleep(for: .seconds(2))
            switch mode {
            case "away": network.isolate("C")
            case "computer": // after 10 s the computer plays for this player
                network.isolate("C")
            case "offline": network.isolate("A")
            default: break
            }
        }
        return true
    }
}
#endif
