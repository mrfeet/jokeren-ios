import Foundation

// The messages of an online game: JSON with a version number. The shape follows the server prototype
// (branch project-thread-online-multiplayer), so that a WebSocket transport can be added next to GameKit later.

/// How a seat at an online table is played.
enum SeatStatus: String, Codable {
    /// A connected player.
    case human
    /// The connection is gone; the waiting time is still running.
    case away
    /// The computer plays for the dropped player.
    case computer
    /// A computer opponent from the start.
    case bot
}

enum Wire {
    /// Increase this when an older app can no longer read the messages.
    static let version = 4
    /// How many events of the history the host sends along.
    static let historyLength = 60

    struct Options: Codable, Equatable {
        var minOpen: Int
        var endScore: Int
        var jokerToHand: Bool
        var exactSetSwap: Bool
        var freeSingleDiscard: Bool
        var layOffNextTurn: Bool
        var hints: Bool

        init(_ setup: GameSetup) {
            minOpen = setup.minOpen
            endScore = setup.endScore
            jokerToHand = setup.jokerToHand
            exactSetSwap = setup.exactSetSwap
            freeSingleDiscard = setup.freeSingleDiscard
            layOffNextTurn = setup.layOffNextTurn
            hints = setup.hints
        }

        // A host with an older version of the app does not send `hints`; its games behave as with hints on.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            minOpen = try c.decode(Int.self, forKey: .minOpen)
            endScore = try c.decode(Int.self, forKey: .endScore)
            jokerToHand = try c.decode(Bool.self, forKey: .jokerToHand)
            exactSetSwap = try c.decode(Bool.self, forKey: .exactSetSwap)
            freeSingleDiscard = try c.decode(Bool.self, forKey: .freeSingleDiscard)
            layOffNextTurn = try c.decode(Bool.self, forKey: .layOffNextTurn)
            hints = try c.decodeIfPresent(Bool.self, forKey: .hints) ?? true
        }

        var setup: GameSetup {
            GameSetup(minOpen: minOpen, endScore: endScore, jokerToHand: jokerToHand, exactSetSwap: exactSetSwap,
                      freeSingleDiscard: freeSingleDiscard, layOffNextTurn: layOffNextTurn, hints: hints)
        }
    }

    struct PlayerView: Codable, Equatable {
        let seat: Int
        /// Identifier of the player in the transport (Game Center: `gamePlayerID`). Nil for a computer player.
        let id: String?
        let name: String
        let status: SeatStatus
        let cards: Int
        let opened: Bool
        let score: Int
        let ready: Bool
    }

    struct MeldView: Codable {
        let id: Int
        let owner: Int
        let type: MeldType
        let value: Int
        let layout: [Slot]
    }

    struct Result: Codable {
        struct Row: Codable {
            let p: Int
            let points: Int
            let total: Int
        }
        let round: Int
        let winner: Int?
        let rows: [Row]
        let gameOver: Bool
        let champions: [Int]
        /// The round stopped because nobody could go out any more.
        var stuck: Bool?
    }

    enum Stage: String, Codable { case lobby, draw, play, roundOver, gameOver }

    /// What one player sees: their own hand, and only the number of cards of the others.
    struct State: Codable {
        let you: Int
        let host: Int
        /// The player who takes over if the host drops out.
        var reserve: Int?
        let phase: Stage
        /// The host itself has (almost) no connection: the game stands still.
        var paused = false
        let options: Options
        var round = 0
        var current = 0
        let players: [PlayerView]
        var hand: [Card] = []
        var stock = 0
        var discard: [Card] = []
        /// Whether anyone has drawn from the draw pile this round (for the rule "Take single discard freely").
        var stockDrawn = false
        /// How many players still get their first turn this round; until then nobody may win it.
        var firstTurnsToCome = 0
        /// The current player went down in this turn (for the rule "Add cards from next turn").
        var openedThisTurn = false
        var melds: [MeldView] = []
        var tookID: Int?
        var newID: Int?
        var swaps: [JokerSwap] = []
        var log: [GameEvent] = []
        var result: Result?
    }

    /// Hello: every device sends this to every player it gets connected to.
    struct Hello: Codable {
        /// This is how I know you; if that is wrong, we cannot agree on a host.
        let you: String
        let name: String
        /// The host according to me (nil if there is no game yet).
        let host: String?
        /// Send your hello back as well.
        let ask: Bool
    }

    enum Body {
        case hello(Hello)
        case state(State)
        case move(GameMove)
        case error(MoveError)
        /// The complete state, only from the host to the reserve.
        case snapshot(HostSnapshot)
        /// The reserve wants to become the host, with the epoch number of the message.
        case claim
        /// Agreement with that new host.
        case accept
        /// The player leaves the table on purpose.
        case leave
    }

    /// One message. `table` and `epoch` say which game and which host it belongs to.
    struct Packet: Codable {
        var v = Wire.version
        var table: String?
        /// Epoch of the host: 0 = no game yet, then one higher for every new host.
        var epoch: Int
        var body: Body

        private enum Key: String, CodingKey { case v, table, epoch, type, code }

        init(table: String?, epoch: Int, _ body: Body) {
            self.table = table
            self.epoch = epoch
            self.body = body
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Key.self)
            try c.encode(v, forKey: .v)
            try c.encodeIfPresent(table, forKey: .table)
            try c.encode(epoch, forKey: .epoch)
            switch body {
            case .hello(let hello): try c.encode("hello", forKey: .type); try hello.encode(to: encoder)
            case .state(let state): try c.encode("state", forKey: .type); try state.encode(to: encoder)
            case .move(let move): try move.encode(to: encoder) // writes the type itself, for example "draw"
            case .error(let error): try c.encode("error", forKey: .type); try c.encode(error.rawValue, forKey: .code)
            case .snapshot(let snapshot): try c.encode("snapshot", forKey: .type); try snapshot.encode(to: encoder)
            case .claim: try c.encode("claim", forKey: .type)
            case .accept: try c.encode("accept", forKey: .type)
            case .leave: try c.encode("leave", forKey: .type)
            }
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            v = try c.decode(Int.self, forKey: .v)
            // From a different version we read nothing but the number.
            guard v == Wire.version else {
                epoch = 0
                body = .error(.version)
                return
            }
            table = try c.decodeIfPresent(String.self, forKey: .table)
            epoch = try c.decode(Int.self, forKey: .epoch)
            switch try c.decode(String.self, forKey: .type) {
            case "hello": body = .hello(try Hello(from: decoder))
            case "state": body = .state(try State(from: decoder))
            case "error":
                body = .error(MoveError(rawValue: try c.decode(String.self, forKey: .code)) ?? .notYourTurn)
            case "snapshot": body = .snapshot(try HostSnapshot(from: decoder))
            case "claim": body = .claim
            case "accept": body = .accept
            case "leave": body = .leave
            default: body = .move(try GameMove(from: decoder))
            }
        }

        var data: Data {
            do { return try JSONEncoder().encode(self) } catch {
                assertionFailure("Bericht niet te coderen: \(error)")
                return Data()
            }
        }
    }
}
