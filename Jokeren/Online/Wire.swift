import Foundation

// De berichten van een online spel: JSON met een versienummer. De vorm volgt het server-prototype
// (branch project-thread-online-multiplayer), zodat er later een WebSocket-transport naast GameKit kan.

/// Hoe een plaats aan een online tafel gespeeld wordt.
enum SeatStatus: String, Codable {
    /// Een verbonden speler.
    case human
    /// De verbinding is weg; de wachttijd loopt nog.
    case away
    /// De computer speelt voor de weggevallen speler.
    case computer
    /// Een computertegenstander vanaf het begin.
    case bot
}

enum Wire {
    /// Ophogen als een oudere app de berichten niet meer kan lezen.
    static let version = 2

    struct Options: Codable, Equatable {
        var minOpen: Int
        var endScore: Int
        var jokerToHand: Bool
        var exactSetSwap: Bool
        var freeSingleDiscard: Bool

        init(_ setup: GameSetup) {
            minOpen = setup.minOpen
            endScore = setup.endScore
            jokerToHand = setup.jokerToHand
            exactSetSwap = setup.exactSetSwap
            freeSingleDiscard = setup.freeSingleDiscard
        }

        var setup: GameSetup {
            GameSetup(minOpen: minOpen, endScore: endScore, jokerToHand: jokerToHand, exactSetSwap: exactSetSwap,
                      freeSingleDiscard: freeSingleDiscard)
        }
    }

    struct PlayerView: Codable, Equatable {
        let seat: Int
        /// Kenmerk van de speler bij het transport (Game Center: `gamePlayerID`). Nil bij een computerspeler.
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
        /// De ronde stopte omdat niemand nog kon uitgaan.
        var stuck: Bool?
    }

    enum Stage: String, Codable { case lobby, draw, play, roundOver, gameOver }

    /// Wat één speler ziet: de eigen hand, en van de anderen alleen het aantal kaarten.
    struct State: Codable {
        let you: Int
        let host: Int
        /// De speler die het overneemt als de gastheer wegvalt.
        var reserve: Int?
        let phase: Stage
        /// De gastheer heeft zelf (bijna) geen verbinding: het spel staat stil.
        var paused = false
        let options: Options
        var round = 0
        var current = 0
        let players: [PlayerView]
        var hand: [Card] = []
        var stock = 0
        var discard: [Card] = []
        /// Of er deze ronde al van de stapel is gepakt (voor de regel "Losse aflegkaart vrij pakken").
        var stockDrawn = false
        var melds: [MeldView] = []
        var tookID: Int?
        var newID: Int?
        var swaps: [JokerSwap] = []
        var log: [GameEvent] = []
        var result: Result?
    }

    /// Kennismaking: elk toestel stuurt dit aan elke speler met wie het verbinding krijgt.
    struct Hello: Codable {
        /// Zo ken ik jou; klopt dat niet, dan kunnen we geen gastheer afspreken.
        let you: String
        let name: String
        /// De gastheer volgens mij (nil als er nog geen spel is).
        let host: String?
        /// Stuur ook jouw kennismaking terug.
        let ask: Bool
    }

    enum Body {
        case hello(Hello)
        case state(State)
        case move(GameMove)
        case error(MoveError)
        /// De volledige toestand, alleen van de gastheer naar de reserve.
        case snapshot(HostSnapshot)
        /// De reserve wil gastheer worden, met het termijnnummer van het bericht.
        case claim
        /// Akkoord met die nieuwe gastheer.
        case accept
        /// De speler verlaat de tafel met opzet.
        case leave
    }

    /// Eén bericht. `table` en `epoch` zeggen bij welk spel en bij welke gastheer het hoort.
    struct Packet: Codable {
        var v = Wire.version
        var table: String?
        /// Termijn van de gastheer: 0 = nog geen spel, daarna één hoger bij elke nieuwe gastheer.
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
            case .move(let move): try move.encode(to: encoder) // schrijft zelf het type, bijvoorbeeld "draw"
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
            // Van een andere versie lezen we niets anders dan het nummer.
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
