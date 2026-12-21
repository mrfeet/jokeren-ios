import Foundation

/// Een speler zoals het transport hem kent.
struct OnlinePeer: Equatable, Identifiable {
    /// Vast kenmerk (Game Center: `gamePlayerID`), op elk toestel hetzelfde.
    let id: String
    let name: String
}

/// Verstuurt berichten naar de andere spelers en houdt bij wie er verbonden is.
/// GameKit is één uitvoering; de tests gebruiken er een in het geheugen, en later kan er een WebSocket bij.
@MainActor
protocol OnlineTransport: AnyObject {
    var local: OnlinePeer { get }
    /// De spelers met wie dit toestel nu verbonden is.
    var peers: [OnlinePeer] { get }
    /// Iedereen die verwacht werd, is er.
    var isComplete: Bool { get }
    var onEvent: ((TransportEvent) -> Void)? { get set }

    func send(_ data: Data, to playerIDs: [String])
    /// De gastheer mist deze spelers: probeer ze terug te halen. Leeg = niemand mist; nil = geen gastheer (meer).
    func bringBack(_ playerIDs: [String]?)
    func close()
}

enum TransportEvent {
    case connected(OnlinePeer)
    case disconnected(String)
    /// Een bericht. De afzender komt van het transport, nooit uit het bericht zelf.
    case message(Data, from: String)
    /// Er wordt op niemand meer gewacht.
    case complete
    case failed(String)
}

/// Klok voor wachttijden, zodat tests de tijd kunnen sturen.
@MainActor
protocol OnlineClock: AnyObject {
    /// Voert `action` na `seconds` uit. Roep het resultaat aan om dat af te zeggen.
    func after(_ seconds: Double, _ action: @escaping @MainActor () -> Void) -> () -> Void
}

@MainActor
final class RealClock: OnlineClock {
    func after(_ seconds: Double, _ action: @escaping @MainActor () -> Void) -> () -> Void {
        let task = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { action() }
        }
        return { task.cancel() }
    }
}

/// Wachttijden van een online spel, in seconden.
enum OnlineTiming {
    /// Zo lang heeft een weggevallen speler voordat de computer het overneemt.
    static let grace = 10.0
    /// Zo lang wacht de reserve voordat hij de gastheer vervangt.
    static let hostGrace = 5.0
    /// Zo vaak herhalen we een kennismaking of overname waarop nog geen antwoord kwam.
    static let retry = 2.0
}
