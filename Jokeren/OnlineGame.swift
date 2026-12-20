import Foundation
import Observation

/// Hoe een plaats aan een online tafel gespeeld wordt (zelfde waarden als de server).
enum OnlineSeatStatus: String, Codable {
    /// Een verbonden speler.
    case human
    /// De verbinding is weg; de wachttijd loopt nog.
    case away
    /// De computer speelt voor de weggevallen speler.
    case computer
    /// Een computertegenstander vanaf het begin.
    case bot
}

/// De berichten van de server, zoals in server/src/room.ts (`StateView`).
enum Wire {
    struct WireCard: Codable {
        let id: Int
        let suit: Int?
        let rank: Int

        var card: Card { Card(id: id, suit: suit.flatMap(Suit.init(rawValue:)), rank: rank) }
        init(_ c: Card) { id = c.id; suit = c.suit?.rawValue; rank = c.rank }
    }

    struct Options: Codable {
        let minOpen: Int
        let endScore: Int
        let jokerToHand: Bool
        let exactSetSwap: Bool
    }

    struct PlayerView: Codable {
        let seat: Int
        let name: String
        let status: OnlineSeatStatus
        let cards: Int
        let opened: Bool
        let score: Int
        let ready: Bool
    }

    struct SlotView: Codable {
        let card: WireCard
        let rank: Int
        let suit: Int
    }

    struct MeldView: Codable {
        let id: Int
        let owner: Int
        let type: String
        let value: Int
        let layout: [SlotView]
    }

    struct Swap: Codable {
        let meldID: Int
        let jokerID: Int
        let cardID: Int
    }

    /// Een regel in het verloop; welke velden er zijn, hangt af van `t`.
    struct LogEntry: Codable {
        let t: String
        let p: Int?
        let round: Int?
        let card: WireCard?
        let cards: [WireCard]?
        let type: String?
        let value: Int?
        let count: Int?
        let total: Int?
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
    }

    struct State: Codable {
        let code: String
        let you: Int
        let host: Int
        let phase: String
        let options: Options
        let round: Int
        let current: Int
        let players: [PlayerView]
        let hand: [WireCard]
        let stock: Int
        let discard: [WireCard]
        let melds: [MeldView]
        let tookID: Int?
        let newID: Int?
        let swaps: [Swap]
        let log: [LogEntry]
        let result: Result?
    }

    /// Alleen het type, om te zien welk bericht het is.
    struct Envelope: Codable {
        let type: String
        let code: String?
        let seat: Int?
        let token: String?
    }
}

/// Een plaats aan tafel om later terug te komen, ook na het afsluiten van de app.
struct SavedOnlineSeat: Codable, Equatable {
    var server: String
    var code: String
    var token: String
    var name: String

    static let key = "onlineSeat"

    static func load(_ defaults: UserDefaults = .standard) -> SavedOnlineSeat? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(SavedOnlineSeat.self, from: $0) }
    }

    func save(_ defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    static func clear(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}

/// Een online spel: praat via een WebSocket met de server en zet wat die stuurt in een gewone `Game`,
/// zodat de bestaande speltafel (ContentView) het kan tonen. Jouw zetten gaan via `GameRemote` naar de server.
/// Jij bent in `game` altijd speler 0; de anderen volgen in de volgorde van de tafel.
@MainActor
@Observable
final class OnlineGame: GameRemote {
    enum Connection: Equatable {
        case connecting
        case connected
        case reconnecting
        case failed(String)
    }

    /// De speltafel die de views tonen.
    let game = Game()
    var connection: Connection = .connecting
    var code: String?
    var seat: Int?
    /// De laatste toestand van de server.
    private(set) var state: Wire.State?
    /// Korte melding bovenaan, bijvoorbeeld "Computer speelt voor Anna".
    var notice: String?
    /// Foutmelding in de lobby (bijvoorbeeld een onbekende code).
    var lobbyError: String?

    let serverURL: URL
    let name: String
    @ObservationIgnored private var token: String?
    @ObservationIgnored private var task: URLSessionWebSocketTask?
    @ObservationIgnored private var hello: [String: Any] = [:]
    @ObservationIgnored private var left = false
    @ObservationIgnored private var attempts = 0
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?
    @ObservationIgnored private var pingTask: Task<Void, Never>?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var previousStatus: [Int: OnlineSeatStatus] = [:]
    @ObservationIgnored private var shownResultRound = 0
    @ObservationIgnored private var dealtRound = 0
    @ObservationIgnored private var lastTurn: String = ""
    @ObservationIgnored private let session = URLSession(configuration: .default)

    init(server: String, name: String) throws {
        guard let url = URL(string: server.trimmingCharacters(in: .whitespaces)),
              url.scheme == "ws" || url.scheme == "wss" else {
            throw URLError(.badURL)
        }
        serverURL = url
        self.name = name
        game.remote = self
    }

    // MARK: Lobby

    func create(options: GameSetup) {
        hello = ["type": "create", "name": name,
                 "options": ["minOpen": options.minOpen, "endScore": options.endScore,
                             "jokerToHand": options.jokerToHand, "exactSetSwap": options.exactSetSwap]]
        connect()
    }

    func join(code: String) {
        hello = ["type": "join", "name": name, "code": code.uppercased().trimmingCharacters(in: .whitespaces)]
        connect()
    }

    func resume(_ saved: SavedOnlineSeat) {
        code = saved.code
        token = saved.token
        hello = ["type": "resume", "code": saved.code, "token": saved.token]
        connect()
    }

    func start(bots: Int, difficulty: Difficulty) {
        let level = ["easy", "normal", "hard"][difficulty.rawValue]
        send(["type": "start", "bots": bots, "difficulty": level])
    }

    /// Van tafel gaan: de computer neemt je plaats over.
    func leave() {
        left = true
        send(["type": "leave"])
        SavedOnlineSeat.clear()
        reconnectTask?.cancel()
        pingTask?.cancel()
        let t = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { t?.cancel(with: .normalClosure, reason: nil) }
        task = nil
        game.remote = nil
    }

    var isHost: Bool { state.map { $0.host == $0.you } ?? false }
    var lobbyPlayers: [Wire.PlayerView] { state?.players ?? [] }
    var hostName: String { state.flatMap { s in s.players.first { $0.seat == s.host }?.name } ?? "" }

    // MARK: Verbinding

    private func connect() {
        left = false
        connection = attempts == 0 ? .connecting : .reconnecting
        let task = session.webSocketTask(with: serverURL)
        self.task = task
        task.resume()
        send(hello)
        receive(on: task)
        startPinging(task)
    }

    /// Terug in de app (of het netwerk is terug): meteen opnieuw verbinden als dat nodig is.
    func reconnectIfNeeded() {
        guard !left, token != nil, connection != .connected else { return }
        reconnectTask?.cancel()
        attempts = max(attempts, 1)
        connect()
    }

    private func receive(on task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, self.task === task else { return }
                switch result {
                case .success(.string(let text)):
                    self.handle(text)
                    self.receive(on: task)
                case .success(.data(let data)):
                    self.handle(String(decoding: data, as: UTF8.self))
                    self.receive(on: task)
                case .success:
                    self.receive(on: task)
                case .failure(let error):
                    self.connectionLost(error)
                }
            }
        }
    }

    private func startPinging(_ task: URLSessionWebSocketTask) {
        pingTask?.cancel()
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, self.task === task, !Task.isCancelled else { return }
                task.sendPing { error in
                    guard let error else { return }
                    Task { @MainActor in
                        if self.task === task { self.connectionLost(error) }
                    }
                }
            }
        }
    }

    private func connectionLost(_ error: Error) {
        task?.cancel()
        task = nil
        pingTask?.cancel()
        guard !left else { return }
        // Nog nooit aan tafel geweest: geen token om mee terug te komen.
        guard let code, let token else {
            connection = .failed(error.localizedDescription)
            return
        }
        connection = .reconnecting
        hello = ["type": "resume", "code": code, "token": token]
        attempts += 1
        let delay = min(Double(attempts), 5)
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled, !self.left else { return }
            self.connect()
        }
    }

    private func send(_ message: [String: Any]) {
        guard let task, let data = try? JSONSerialization.data(withJSONObject: message),
              let text = String(data: data, encoding: .utf8) else { return }
        task.send(.string(text)) { _ in }
    }

    // MARK: Berichten van de server

    func handle(_ text: String) {
        let data = Data(text.utf8)
        guard let envelope = try? JSONDecoder().decode(Wire.Envelope.self, from: data) else { return }
        switch envelope.type {
        case "joined":
            code = envelope.code
            seat = envelope.seat
            token = envelope.token
            connection = .connected
            attempts = 0
            lobbyError = nil
            if let code, let token {
                SavedOnlineSeat(server: serverURL.absoluteString, code: code, token: token, name: name).save()
            }
        case "state":
            connection = .connected
            if let state = try? JSONDecoder().decode(Wire.State.self, from: data) { apply(state) }
        case "error":
            let code = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["code"] as? String ?? "?"
            showError(code)
        default:
            break
        }
    }

    private func showError(_ code: String) {
        let text = L.onlineError(code, minOpen: game.minOpen)
        if ["roomNotFound", "badToken"].contains(code) {
            // Terugkomen lukt niet meer: stop met proberen.
            SavedOnlineSeat.clear()
            left = true
            connection = .failed(text)
            lobbyError = text
            return
        }
        if game.started {
            game.message = text
            game.warning = true
        } else {
            lobbyError = text
        }
    }

    /// Zet de toestand van de server in `game`, met jezelf als speler 0.
    func apply(_ s: Wire.State) {
        state = s
        let n = s.players.count
        guard n > 0 else { return }
        func local(_ seat: Int) -> Int { (seat - s.you + n) % n }
        func name(_ seat: Int) -> String { seat == s.you ? L.you : s.players[seat].name }

        noticeStatusChanges(s)

        let g = game
        g.minOpen = s.options.minOpen
        g.endScore = s.options.endScore
        g.jokerToHand = s.options.jokerToHand
        g.exactSetSwap = s.options.exactSetSwap
        g.round = s.round
        guard s.phase != "lobby" else { return }

        // Jouw hand: houd de volgorde die je zelf koos; nieuwe kaarten komen achteraan.
        let serverHand = s.hand.map(\.card)
        let stagedIDs = Set(g.staged.flatMap { $0 }.map(\.id))
        let serverIDs = Set(serverHand.map(\.id))
        let oldHand = g.players.first?.hand ?? []
        var hand = oldHand.filter { serverIDs.contains($0.id) && !stagedIDs.contains($0.id) }
        let have = Set(hand.map(\.id))
        hand += serverHand.filter { !have.contains($0.id) && !stagedIDs.contains($0.id) }

        g.players = (0..<n).map { li in
            let seat = (li + s.you) % n
            let p = s.players[seat]
            var player = Player(id: li, isHuman: li == 0)
            player.displayName = li == 0 ? nil : p.name
            player.onlineStatus = p.status
            player.opened = p.opened
            player.score = p.score
            // Van tegenstanders kennen we alleen het aantal kaarten.
            player.hand = li == 0 ? hand : (0..<p.cards).map { Card(id: -1 - $0, suit: nil, rank: 0) }
            return player
        }
        if s.round != dealtRound {
            dealtRound = s.round
            g.staged = []
            g.stagedInfo = []
            g.sortHand(bySuit: true)
        }
        g.stock = (0..<s.stock).map { Card(id: -1000 - $0, suit: nil, rank: 0) }
        g.discard = s.discard.map(\.card)
        g.melds = s.melds.map { m in
            let layout = m.layout.map { Slot(card: $0.card.card, rank: $0.rank, suit: Suit(rawValue: $0.suit) ?? .spades) }
            let info = MeldInfo(type: m.type == "set" ? .set : .run, layout: layout, value: m.value)
            return Meld(id: m.id, ownerID: local(m.owner), cards: layout.map(\.card), info: info,
                        ownerName: m.owner == s.you ? nil : s.players[m.owner].name)
        }
        g.current = local(s.current)
        g.phase = s.phase == "draw" ? .draw : s.phase == "play" ? .play : .roundOver
        g.tookID = s.tookID
        g.newID = s.newID
        g.swaps = s.swaps.map { JokerSwap(meldID: $0.meldID, jokerID: $0.jokerID, cardID: $0.cardID) }
        g.log = s.log.map { describe($0, you: s.you, name: name) }
        g.started = true
        let handIDs = Set(g.players[0].hand.map(\.id))
        g.selected = g.selected.filter { handIDs.contains($0) }

        // Niet (meer) aan de beurt: klaargelegde kaarten gaan terug in de hand.
        if !g.canPlay, !g.staged.isEmpty {
            for cards in g.staged { g.players[0].hand.append(contentsOf: cards) }
            g.staged = []
            g.stagedInfo = []
        }

        // Melding onder je naam bij een nieuwe beurt.
        let turn = "\(s.round)-\(s.current)-\(s.phase)"
        if turn != lastTurn {
            lastTurn = turn
            updateMessage(s, name: name)
        }

        // Uitslag van de ronde.
        if let r = s.result, s.phase == "roundOver" || s.phase == "gameOver", r.round != shownResultRound,
           !(s.phase == "roundOver" && s.players[s.you].ready) {
            shownResultRound = r.round
            let lowest = r.champions
            g.roundResult = RoundResult(
                winnerName: r.winner.map(name),
                humanWon: r.winner == s.you,
                rows: r.rows.map { RoundResult.Row(id: local($0.p), name: name($0.p), points: $0.points, total: $0.total) }
                    .sorted { $0.id < $1.id },
                gameOver: r.gameOver,
                champions: lowest.map(name),
                humanSoleChampion: lowest == [s.you]
            )
        }
        if s.phase == "gameOver" { SavedOnlineSeat.clear() }
    }

    private func updateMessage(_ s: Wire.State, name: (Int) -> String) {
        let g = game
        if s.phase == "roundOver" {
            g.message = s.players[s.you].ready ? L.waitingForOthers : ""
            g.warning = false
        } else if s.players[s.you].status == .computer {
            g.message = L.computerFinishesYourTurn
            g.warning = false
        } else if s.current == s.you {
            g.refreshMessage()
        } else {
            let p = s.players[s.current]
            g.message = p.status == .computer ? L.computerPlaysFor(p.name) : L.turnOf(p.name)
            g.warning = false
        }
    }

    /// Laat even een melding zien als een speler wegvalt, de computer overneemt of iemand terug is.
    private func noticeStatusChanges(_ s: Wire.State) {
        defer { previousStatus = Dictionary(uniqueKeysWithValues: s.players.map { ($0.seat, $0.status) }) }
        guard s.phase != "lobby", !previousStatus.isEmpty else { return }
        for p in s.players where p.seat != s.you {
            let old = previousStatus[p.seat]
            guard old != p.status else { continue }
            switch p.status {
            case .away: show(L.lostConnection(p.name))
            case .computer: show(L.computerTakesOver(p.name))
            case .human where old == .computer || old == .away: show(L.playerIsBack(p.name, human: false))
            default: break
            }
        }
    }

    private func show(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    /// Een regel uit het verloop in de taal van de app.
    func describe(_ e: Wire.LogEntry, you: Int, name: (Int) -> String) -> String {
        let p = e.p ?? 0
        let who = name(p)
        let human = p == you
        switch e.t {
        case "roundStarts": return L.roundStarts(e.round ?? 0, who)
        case "reshuffled": return L.reshuffled
        case "outOfCards": return L.outOfCards
        case "wentOutAndWon": return L.wentOutAndWon(who, round: e.round ?? 0, human: human)
        case "tookFromDiscard": return L.tookFromDiscard(who, e.card?.card.name ?? "", human: human)
        case "drewFromStock": return L.drewFromStock(who, human: human)
        case "laidMeld":
            let type: MeldType = e.type == "set" ? .set : .run
            return human ? L.youLaidMeld(type, e.value ?? 0) : L.laidMeld(who, type, e.value ?? 0)
        case "laidMelds": return L.laidMelds(who, e.count ?? 1)
        case "wentDown": return L.wentDown(who, e.total ?? 0, human: human)
        case "discarded": return L.discarded(who, e.card?.card.name ?? "", human: human)
        case "putBack": return human ? L.youPutBack : L.putDiscardBackLog(who)
        case "swappedJoker": return L.swappedJoker(who, human: human)
        case "putJokerBack": return L.putJokerBack(who, human: human)
        case "addedCards":
            return L.addedCards(who, (e.cards ?? []).map(\.card.name).joined(separator: ", "), human: human)
        case "joined": return L.joinedTable(who, human: human)
        case "disconnected": return L.lostConnection(who)
        case "computerTakesOver": return L.computerTakesOver(who)
        case "playerBack": return L.playerIsBack(who, human: human)
        default: return e.t
        }
    }

    // MARK: GameRemote: jouw zetten naar de server

    private func jokers(_ info: MeldInfo?) -> [[String: Int]] {
        (info?.layout ?? []).filter(\.card.isJoker).map { ["id": $0.card.id, "rank": $0.rank, "suit": $0.suit.rawValue] }
    }

    func draw(fromDiscard: Bool) { send(["type": "draw", "from": fromDiscard ? "discard" : "stock"]) }
    func undoTake() { send(["type": "undoTake"]) }
    func open(_ melds: [(cards: [Card], info: MeldInfo)]) {
        send(["type": "open", "melds": melds.map { ["cards": $0.cards.map(\.id), "jokers": jokers($0.info)] }])
    }
    func meld(_ cards: [Card], info: MeldInfo) {
        send(["type": "meld", "cards": cards.map(\.id), "jokers": jokers(info)])
    }
    func layOff(_ cards: [Card], meldID: Int, info: MeldInfo?) {
        send(["type": "layoff", "meld": meldID, "cards": cards.map(\.id), "jokers": jokers(info)])
    }
    func swap(meldID: Int, jokerID: Int, cardID: Int) {
        send(["type": "swap", "meld": meldID, "joker": jokerID, "card": cardID])
    }
    func undoSwaps() { send(["type": "undoSwaps"]) }
    func discard(_ card: Card) { send(["type": "discard", "card": card.id]) }
    func ready() {
        send(["type": "ready"])
        game.message = L.waitingForOthers
        game.warning = false
    }
}
