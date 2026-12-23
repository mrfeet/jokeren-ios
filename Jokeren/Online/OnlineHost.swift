import Foundation

/// Een stoel zoals de gastheer hem bijhoudt.
struct HostSeat: Codable, Equatable {
    /// Kenmerk van de speler; nil bij een computertegenstander.
    let playerID: String?
    let name: String
    var status: SeatStatus
    /// Klaar voor de volgende ronde.
    var ready = false
    /// De speler is terug, maar de computer maakt deze beurt nog af.
    var returning = false
    /// De speler is met opzet weggegaan.
    var left = false

    var isPerson: Bool { status == .human || status == .away }
}

/// Alles wat een andere speler nodig heeft om gastheer te worden. Bevat alle kaarten, dus dit gaat
/// alleen naar de reserve en is nergens in de app te zien.
struct HostSnapshot: Codable {
    var game: Game.Snapshot
    var events: [GameEvent]
    var seats: [HostSeat]
}

/// De gastheer van een online spel. Schudt, deelt, controleert elke zet met de regels van `Game`, laat de
/// computer invallen en bepaalt wat elke speler te zien krijgt. Weet niets van GameKit.
@MainActor
final class OnlineHost {
    private(set) var seats: [HostSeat]
    let game: Game
    let localID: String
    /// Verstuurt een bericht naar één speler (ook naar de gastheer zelf).
    private let send: (Wire.Body, String) -> Void
    /// Welke spelers nu gemist worden, zodat het transport ze kan terughalen.
    var onMissing: (([String]?) -> Void)?

    private let clock: OnlineClock
    private var graceTimers: [Int: () -> Void] = [:]
    /// De laatste rustige toestand van het spel; die gaat naar de reserve.
    private var lastQuiet: (game: Game.Snapshot, events: [GameEvent])?
    private(set) var reserveID: String?
    /// Te weinig spelers bereikbaar: waarschijnlijk is de gastheer zelf offline. Dan staat het spel stil.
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
        game.usesRoundCode = false // ook na een overname: de volgende ronde mag voor niemand te berekenen zijn
        game.onStep = { [weak self] in self?.broadcast() }
        game.onSave = { [weak self] game in self?.quiet(game) }
    }

    /// Begint een nieuw spel. Lege stoelen worden met `bots` computerspelers gevuld.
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
                          freeSingleDiscard: setup.freeSingleDiscard,
                          humans: Set(seats.indices.filter { seats[$0].status == .human }))
        return host
    }

    /// Neemt een spel over van een gastheer die wegviel.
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
                // De reserve wachtte zelf al even.
                host.startGrace(i, OnlineTiming.grace - OnlineTiming.hostGrace)
            }
            game.players[i].isHuman = host.seats[i].isPerson
        }
        host.changed()
        host.runComputer()
        return host
    }

    /// Deze speler is geen gastheer meer.
    func stop() {
        stopped = true
        game.stop()
        game.onStep = nil
        game.onSave = nil
        graceTimers.values.forEach { $0() }
        graceTimers = [:]
        onMissing?(nil)
    }

    // MARK: Spelers

    func seat(of playerID: String) -> Int? { seats.firstIndex { $0.playerID == playerID } }

    /// Een speler is (weer) verbonden. Een bekende krijgt de eigen plaats terug; een vreemde niet.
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
                seats[seat].returning = true // de computer heeft al gepakt en maakt de beurt af
            } else {
                giveBack(seat)
            }
        default:
            break
        }
        changed()
    }

    /// De verbinding met een speler is weg. Na de wachttijd speelt de computer voor die plaats.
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

    /// Een speler verlaat de tafel met opzet: de computer neemt het meteen over.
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
            // Staat het spel stil, dan begint de wachttijd opnieuw zodra het verder gaat.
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
        if game.current == seat { game.stop() } // de computer had nog niets gedaan
    }

    // MARK: Zetten

    /// Een zet van een speler. De stoel volgt uit de afzender, nooit uit het bericht.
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
            // Eerst de echte toestand, dan waarom het niet mocht.
            sendState(to: seat)
            send(.error(error as? MoveError ?? .notYourTurn), playerID)
        }
    }

    // MARK: Verloop

    /// Het spel is in een rustige toestand: begin van een beurt, na een zet, of einde van een ronde.
    private func quiet(_ game: Game) {
        guard !stopped else { return }
        // Wie terugkwam terwijl de computer de beurt afmaakte, speelt nu weer zelf.
        for i in seats.indices where seats[i].returning && (game.current != i || game.phase == .roundOver) {
            giveBack(i)
        }
        var snapshot = game.snapshot
        snapshot.log = [] // de reserve maakt het verloop uit `events`
        snapshot.message = ""
        lastQuiet = (snapshot, game.events)
        changed()
    }

    /// Na elke verandering: is er nog genoeg verbinding, wie is reserve, kan de volgende ronde beginnen.
    private func changed() {
        guard !stopped, lastQuiet != nil else { return }
        checkConnection()
        chooseReserve()
        if game.phase == .roundOver, !game.finished, !isPaused {
            for i in seats.indices where !seats[i].isPerson { seats[i].ready = true }
            if seats.allSatisfy(\.ready) {
                for i in seats.indices { seats[i].ready = false }
                game.newRound() // komt via `quiet` hier terug
                return
            }
        }
        onMissing?(seats.filter { !$0.left && !$0.returning && ($0.status == .away || $0.status == .computer) }.compactMap(\.playerID))
        // Eerst de toestand: pas daardoor kent de reserve dit spel en neemt hij de momentopname aan.
        broadcast()
        sendSnapshot()
    }

    private func runComputer() {
        if !isPaused { game.resume() }
    }

    /// Met drie of meer mensen aan tafel speelt de gastheer alleen verder als minstens de helft bereikbaar is.
    /// Anders is waarschijnlijk zijn eigen verbinding weg en heeft de reserve het spel overgenomen.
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

    /// De reserve blijft dezelfde zolang die verbonden is.
    private func chooseReserve() {
        let candidates = seats.filter { $0.status == .human && $0.playerID != localID }.compactMap(\.playerID)
        if let reserveID, candidates.contains(reserveID) { return }
        reserveID = candidates.min()
    }

    private func sendSnapshot() {
        guard let reserveID, let lastQuiet, !game.finished else { return }
        send(.snapshot(HostSnapshot(game: lastQuiet.game, events: lastQuiet.events, seats: seats)), reserveID)
    }

    // MARK: Wat elke speler ziet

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
                                            freeSingleDiscard: game.freeSingleDiscard)),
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
            melds: game.melds.map {
                Wire.MeldView(id: $0.id, owner: $0.ownerID, type: $0.info.type, value: $0.info.value, layout: $0.info.layout)
            },
            tookID: mine ? game.tookID : nil,
            newID: mine ? game.newID : nil,
            swaps: mine ? game.swaps : [],
            log: Array(game.events.prefix(60)),
            result: game.roundResult.map { r in
                Wire.Result(round: game.round, winner: r.winner,
                            rows: r.rows.map { .init(p: $0.id, points: $0.points, total: $0.total) },
                            gameOver: r.gameOver,
                            champions: r.gameOver ? game.players.filter { $0.score == lowest }.map(\.id) : [],
                            stuck: r.stuck)
            })
    }
}
