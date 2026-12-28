import Foundation

/// A seat as the host keeps track of it.
struct HostSeat: Codable, Equatable {
    /// Identifier of the player; nil for a computer opponent.
    let playerID: String?
    let name: String
    var status: SeatStatus
    /// Ready for the next round.
    var ready = false
    /// The player is back, but the computer still finishes this turn.
    var returning = false
    /// The player left on purpose.
    var left = false

    var isPerson: Bool { status == .human || status == .away }
}

/// Everything another player needs to become the host. Contains all cards, so this goes
/// only to the reserve and is not visible anywhere in the app.
struct HostSnapshot: Codable {
    var game: Game.Snapshot
    var events: [GameEvent]
    var seats: [HostSeat]
}

/// The host of an online game. Shuffles, deals, checks every move with the rules of `Game`, lets the
/// computer step in and decides what each player gets to see. Knows nothing about GameKit.
@MainActor
final class OnlineHost {
    private(set) var seats: [HostSeat]
    let game: Game
    let localID: String
    /// Sends a message to one player (including the host itself).
    private let send: (Wire.Body, String) -> Void
    /// Which players are missing right now, so that the transport can bring them back.
    var onMissing: (([String]?) -> Void)?

    private let clock: OnlineClock
    private var graceTimers: [Int: () -> Void] = [:]
    /// The last quiet state of the game; this goes to the reserve.
    private var lastQuiet: (game: Game.Snapshot, events: [GameEvent])?
    private(set) var reserveID: String?
    /// Too few players reachable: the host itself is probably offline. The game then stands still.
    private(set) var isPaused = false
    private var stopped = false

    private init(seats: [HostSeat], game: Game, localID: String, clock: OnlineClock, aiPauseScale: Double,
                 send: @escaping (Wire.Body, String) -> Void) {
        self.seats = seats
        self.game = game
        self.localID = localID
        self.clock = clock
        self.send = send
        game.aiPauseScale = aiPauseScale
        game.usesRoundCode = false // after a takeover too: nobody may be able to compute the next round
        game.onStep = { [weak self] in self?.broadcast() }
        game.onSave = { [weak self] game in self?.quiet(game) }
    }

    /// Starts a new game. Empty seats are filled with `bots` computer players.
    static func start(players: [OnlinePeer], bots: Int, setup: GameSetup, localID: String, clock: OnlineClock,
                      aiPauseScale: Double = 1, send: @escaping (Wire.Body, String) -> Void) -> OnlineHost {
        var seats = players.prefix(4).map { HostSeat(playerID: $0.id, name: String($0.name.prefix(24)), status: .human) }
        let free = Strings(language: .dutch).playerNames.dropFirst() + ["Dirk"]
        let names = free.filter { name in !seats.contains { $0.name == name } }
        seats += names.prefix(max(0, min(bots, 4 - seats.count))).map { HostSeat(playerID: nil, name: $0, status: .bot) }
        let host = OnlineHost(seats: seats, game: Game(), localID: localID, clock: clock, aiPauseScale: aiPauseScale, send: send)
        host.chooseReserve()
        host.game.newGame(opponents: seats.count - 1, minOpen: setup.minOpen, endScore: setup.endScore,
                          difficulty: setup.difficulty, jokerToHand: setup.jokerToHand, exactSetSwap: setup.exactSetSwap,
                          freeSingleDiscard: setup.freeSingleDiscard, layOffNextTurn: setup.layOffNextTurn,
                          hints: setup.hints,
                          humans: Set(seats.indices.filter { seats[$0].status == .human }))
        return host
    }

    /// Takes over a game from a host that dropped out.
    static func takeOver(_ snapshot: HostSnapshot, connected: Set<String>, departed: Set<String>, localID: String,
                         clock: OnlineClock, aiPauseScale: Double = 1,
                         send: @escaping (Wire.Body, String) -> Void) -> OnlineHost {
        let game = Game(snapshot: snapshot.game)
        game.events = snapshot.events
        let host = OnlineHost(seats: snapshot.seats, game: game, localID: localID, clock: clock,
                              aiPauseScale: aiPauseScale, send: send)
        host.lastQuiet = (snapshot.game, snapshot.events)
        for i in host.seats.indices {
            guard let id = host.seats[i].playerID else { continue }
            if host.seats[i].returning { host.seats[i].status = .human }
            host.seats[i].returning = false
            if connected.contains(id) || id == localID {
                host.seats[i].status = .human
                host.seats[i].left = false
            } else if departed.contains(id) {
                host.seats[i].status = .computer
                host.seats[i].left = true
                game.addLog(GameEvent(.computerTakesOver, i))
            } else if host.seats[i].isPerson {
                host.seats[i].status = .away
                game.addLog(GameEvent(.disconnected, i))
                // The reserve already waited a while itself.
                host.startGrace(i, OnlineTiming.grace - OnlineTiming.hostGrace)
            }
            game.players[i].isHuman = host.seats[i].isPerson
        }
        host.changed()
        host.runComputer()
        return host
    }

    /// This player is no longer the host.
    func stop() {
        stopped = true
        game.stop()
        game.onStep = nil
        game.onSave = nil
        graceTimers.values.forEach { $0() }
        graceTimers = [:]
        onMissing?(nil)
    }

    // MARK: Players

    func seat(of playerID: String) -> Int? { seats.firstIndex { $0.playerID == playerID } }

    /// A player is connected (again). A known player gets their own seat back; a stranger does not.
    func connected(_ playerID: String) {
        guard let seat = seat(of: playerID) else {
            send(.error(.gameStarted), playerID)
            return
        }
        cancelGrace(seat)
        seats[seat].left = false
        switch seats[seat].status {
        case .away:
            seats[seat].status = .human
        case .computer where !seats[seat].returning:
            game.addLog(GameEvent(.playerBack, seat))
            if game.current == seat, game.phase == .play {
                seats[seat].returning = true // the computer has already drawn and finishes the turn
            } else {
                giveBack(seat)
            }
        default:
            break
        }
        changed()
    }

    /// The connection with a player is gone. After the waiting time the computer plays for that seat.
    func disconnected(_ playerID: String) {
        guard let seat = seat(of: playerID) else { return }
        if seats[seat].returning {
            seats[seat].returning = false
            changed()
        }
        guard seats[seat].status == .human else { return }
        seats[seat].status = .away
        game.addLog(GameEvent(.disconnected, seat))
        startGrace(seat, OnlineTiming.grace)
        changed()
    }

    /// A player leaves the table on purpose: the computer takes over immediately.
    func left(_ playerID: String) {
        guard let seat = seat(of: playerID) else { return }
        cancelGrace(seat)
        seats[seat].left = true
        seats[seat].returning = false
        if seats[seat].isPerson { computerTakes(seat) } else { changed() }
    }

    private func startGrace(_ seat: Int, _ seconds: Double) {
        cancelGrace(seat)
        graceTimers[seat] = clock.after(seconds) { [weak self] in
            guard let self, !self.stopped else { return }
            self.graceTimers[seat] = nil
            // If the game is standing still, the waiting time starts again once it continues.
            guard !self.isPaused, self.seats[seat].status == .away else { return }
            self.computerTakes(seat)
        }
    }

    private func cancelGrace(_ seat: Int) {
        graceTimers.removeValue(forKey: seat)?()
    }

    private func computerTakes(_ seat: Int) {
        seats[seat].status = .computer
        game.players[seat].isHuman = false
        game.addLog(GameEvent(.computerTakesOver, seat))
        changed()
        runComputer()
    }

    private func giveBack(_ seat: Int) {
        seats[seat].returning = false
        seats[seat].status = .human
        game.players[seat].isHuman = true
        if game.current == seat { game.stop() } // the computer had not done anything yet
    }

    // MARK: Moves

    /// A move of a player. The seat follows from the sender, never from the message.
    func receive(_ move: GameMove, from playerID: String) {
        guard !stopped, let seat = seat(of: playerID) else { return }
        do {
            guard !isPaused else { throw MoveError.paused }
            guard seats[seat].status == .human else { throw MoveError.computerPlaying }
            if move == .ready {
                guard game.phase == .roundOver, !game.finished else { throw MoveError.notRoundOver }
                seats[seat].ready = true
                changed()
            } else {
                try game.perform(move, by: seat)
            }
        } catch {
            // First the real state, then why it was not allowed.
            sendState(to: seat)
            send(.error(error as? MoveError ?? .notYourTurn), playerID)
        }
    }

    // MARK: Progress

    /// The game is in a quiet state: start of a turn, after a move, or end of a round.
    private func quiet(_ game: Game) {
        guard !stopped else { return }
        // Whoever came back while the computer was finishing the turn now plays for themselves again.
        for i in seats.indices where seats[i].returning && (game.current != i || game.phase == .roundOver) {
            giveBack(i)
        }
        var snapshot = game.snapshot
        snapshot.log = [] // the reserve builds the history from `events`
        snapshot.message = ""
        lastQuiet = (snapshot, game.events)
        changed()
    }

    /// After every change: are there still enough connections, who is the reserve, can the next round start.
    private func changed() {
        guard !stopped, lastQuiet != nil else { return }
        checkConnection()
        chooseReserve()
        if game.phase == .roundOver, !game.finished, !isPaused {
            for i in seats.indices where !seats[i].isPerson { seats[i].ready = true }
            if seats.allSatisfy(\.ready) {
                for i in seats.indices { seats[i].ready = false }
                game.newRound() // comes back here through `quiet`
                return
            }
        }
        onMissing?(seats.filter { !$0.left && !$0.returning && ($0.status == .away || $0.status == .computer) }.compactMap(\.playerID))
        // First the state: only through that does the reserve know this game and accept the snapshot.
        broadcast()
        sendSnapshot()
    }

    private func runComputer() {
        if !isPaused { game.resume() }
    }

    /// With three or more people at the table the host only continues if at least half of them are reachable.
    /// Otherwise its own connection is probably gone and the reserve has taken over the game.
    private func checkConnection() {
        let people = seats.filter(\.isPerson).count
        let here = seats.filter { $0.status == .human }.count
        let pause = people >= 3 && here * 2 < people
        guard pause != isPaused else { return }
        isPaused = pause
        if pause {
            game.stop()
        } else {
            for i in seats.indices where seats[i].status == .away { startGrace(i, OnlineTiming.grace) }
            runComputer()
        }
    }

    /// The reserve stays the same as long as it is connected.
    private func chooseReserve() {
        let candidates = seats.filter { $0.status == .human && $0.playerID != localID }.compactMap(\.playerID)
        if let reserveID, candidates.contains(reserveID) { return }
        reserveID = candidates.min()
    }

    private func sendSnapshot() {
        guard let reserveID, let lastQuiet, !game.finished else { return }
        send(.snapshot(HostSnapshot(game: lastQuiet.game, events: lastQuiet.events, seats: seats)), reserveID)
    }

    // MARK: What each player sees

    private func broadcast() {
        guard !stopped, lastQuiet != nil else { return }
        for i in seats.indices { sendState(to: i) }
    }

    private func sendState(to seat: Int) {
        guard let id = seats[seat].playerID, seats[seat].status == .human || seats[seat].returning else { return }
        send(.state(view(for: seat)), id)
    }

    func view(for seat: Int) -> Wire.State {
        let mine = game.current == seat
        let stage: Wire.Stage
        switch game.phase {
        case .draw: stage = .draw
        case .play: stage = .play
        case .roundOver: stage = game.finished ? .gameOver : .roundOver
        }
        let lowest = game.players.map(\.score).min()
        return Wire.State(
            you: seat,
            host: self.seat(of: localID) ?? 0,
            reserve: reserveID.flatMap { self.seat(of: $0) },
            phase: stage,
            paused: isPaused,
            options: Wire.Options(GameSetup(minOpen: game.minOpen, endScore: game.endScore,
                                            jokerToHand: game.jokerToHand, exactSetSwap: game.exactSetSwap,
                                            freeSingleDiscard: game.freeSingleDiscard,
                                            layOffNextTurn: game.layOffNextTurn, hints: game.hints)),
            round: game.round,
            current: game.current,
            players: seats.indices.map { i in
                Wire.PlayerView(seat: i, id: seats[i].playerID, name: seats[i].name, status: seats[i].status,
                                cards: game.players[i].hand.count, opened: game.players[i].opened,
                                score: game.players[i].score, ready: seats[i].ready)
            },
            hand: game.players[seat].hand,
            stock: game.stock.count,
            discard: game.discard.suffix(3),
            stockDrawn: game.stockDrawn,
            firstTurnsToCome: game.firstTurnsToCome,
            openedThisTurn: game.openedThisTurn,
            melds: game.melds.map {
                Wire.MeldView(id: $0.id, owner: $0.ownerID, type: $0.info.type, value: $0.info.value, layout: $0.info.layout)
            },
            tookID: mine ? game.tookID : nil,
            newID: mine ? game.newID : nil,
            swaps: mine ? game.swaps : [],
            log: Array(game.events.prefix(Wire.historyLength)),
            result: game.roundResult.map { r in
                Wire.Result(round: game.round, winner: r.winner,
                            rows: r.rows.map { .init(p: $0.id, points: $0.points, total: $0.total) },
                            gameOver: r.gameOver,
                            champions: r.gameOver ? game.players.filter { $0.score == lowest }.map(\.id) : [],
                            stuck: r.stuck)
            })
    }
}
