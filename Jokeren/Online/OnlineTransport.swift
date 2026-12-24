import Foundation

/// A player as the transport knows them.
struct OnlinePeer: Equatable, Identifiable {
    /// Fixed identifier (Game Center: `gamePlayerID`), the same on every device.
    let id: String
    let name: String
}

/// Sends messages to the other players and keeps track of who is connected.
/// GameKit is one implementation; the tests use an in-memory one, and a WebSocket can be added later.
@MainActor
protocol OnlineTransport: AnyObject {
    var local: OnlinePeer { get }
    /// The players this device is currently connected to.
    var peers: [OnlinePeer] { get }
    /// Everyone who was expected is present.
    var isComplete: Bool { get }
    var onEvent: ((TransportEvent) -> Void)? { get set }

    func send(_ data: Data, to playerIDs: [String])
    /// The host is missing these players: try to bring them back. Empty = nobody is missing; nil = not the host (any more).
    func bringBack(_ playerIDs: [String]?)
    func close()
}

enum TransportEvent {
    case connected(OnlinePeer)
    case disconnected(String)
    /// A message. The sender comes from the transport, never from the message itself.
    case message(Data, from: String)
    /// Nobody is being waited for any more.
    case complete
    case failed(String)
}

/// Clock for waiting times, so that tests can control time.
@MainActor
protocol OnlineClock: AnyObject {
    /// Runs `action` after `seconds`. Call the result to cancel it.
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

/// Waiting times of an online game, in seconds.
enum OnlineTiming {
    /// How long a dropped player has before the computer takes over.
    static let grace = 10.0
    /// How long the reserve waits before it replaces the host.
    static let hostGrace = 5.0
    /// How often we repeat a hello or takeover that has not been answered yet.
    static let retry = 2.0
}
