#if DEBUG
import Foundation

/// Een demo-tafel in het geheugen, om de schermen zonder Game Center te bekijken. Alleen in Debug-builds.
/// Start de app met `-onlineDemo lobby`, `table`, `away`, `computer` of `offline`.
@MainActor
enum OnlineDemo {
    /// Houdt de nagemaakte andere toestellen vast.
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
            if mode == "lobby" {
                session.isShowingSetup = true
                return
            }
            mine.start(GameSetup(difficulty: .normal), bots: 1)
            try? await Task.sleep(for: .seconds(2))
            switch mode {
            case "away": network.isolate("C")
            case "computer": // na 10 s speelt de computer voor deze speler
                network.isolate("C")
            case "offline": network.isolate("A")
            default: break
            }
        }
        return true
    }
}
#endif
