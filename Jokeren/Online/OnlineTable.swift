import Foundation
import Observation

/// Een online tafel op dit toestel. Spreekt met de andere toestellen af wie gastheer is, toont de toestand die
/// de gastheer stuurt in een gewone `Game` (jij bent daar altijd speler 0) en stuurt jouw zetten naar de gastheer.
/// Is dit toestel zelf gastheer, dan draait hier ook een `OnlineHost`; die praat met deze klasse alsof het een
/// gewone speler is. Weet niets van GameKit.
@MainActor
@Observable
final class OnlineTable: GameRemote {
    enum Status: Equatable {
        /// Wachten tot iedereen verbonden is.
        case connecting
        /// De gastheer kiest de regels en start.
        case lobby
        case playing
        /// De gastheer is weg; de reserve neemt het over.
        case hostLost
        /// Dit toestel heeft zelf geen verbinding (meer).
        case offline
        case failed(String)
    }

    /// De speltafel die de views tonen.
    let game = Game()
    private(set) var status: Status = .connecting
    /// De laatste toestand van de gastheer.
    private(set) var state: Wire.State?
    /// Korte melding op tafel, bijvoorbeeld "De computer speelt voor Anna".
    private(set) var notice: String?
    /// Kenmerk van de gastheer.
    private(set) var hostID: String?
    /// Kenmerk van dit spel; ook nodig om later terug te komen.
    private(set) var table: String?
    private(set) var epoch = 0
    /// Wordt aangeroepen als het spel begint of verdergaat, met het kenmerk van het spel.
    @ObservationIgnored var onPlaying: ((String) -> Void)?
    /// Denkpauzes van de computer (0 in tests).
    @ObservationIgnored var aiPauseScale: Double = 1

    @ObservationIgnored private(set) var transport: OnlineTransport
    @ObservationIgnored private(set) var host: OnlineHost?
    @ObservationIgnored private let clock: OnlineClock
    /// Komt dit toestel terug bij een lopend spel, dan wordt het nooit zelf gastheer van een nieuw spel.
    @ObservationIgnored private var rejoining: Bool
    @ObservationIgnored private var greeted: Set<String> = []
    @ObservationIgnored private var hellos: [String: Wire.Hello] = [:]
    /// Spelers die met opzet weggingen.
    @ObservationIgnored private var departed: Set<String> = []
    /// Als reserve: de laatste volledige toestand van de gastheer.
    @ObservationIgnored private(set) var snapshot: (epoch: Int, value: HostSnapshot)?
    @ObservationIgnored private var accepted: Set<String> = []
    @ObservationIgnored private var cancelRetry: (() -> Void)?
    @ObservationIgnored private var cancelClaim: (() -> Void)?
    @ObservationIgnored private var cancelNotice: (() -> Void)?
    @ObservationIgnored private var closed = false

    @ObservationIgnored private var previousStatus: [Int: SeatStatus] = [:]
    @ObservationIgnored private var shownResultRound = 0
    @ObservationIgnored private var dealtRound = 0
    @ObservationIgnored private var lastTurn = ""

    init(transport: OnlineTransport, rejoining: Bool = false, clock: OnlineClock? = nil) {
        self.transport = transport
        self.rejoining = rejoining
        self.clock = clock ?? RealClock()
        game.remote = self
        listen()
    }

    var localID: String { transport.local.id }
    var isHost: Bool { hostID == localID }
    var isOver: Bool { state?.phase == .gameOver }
    var hostName: String { state.flatMap { s in s.players.first { $0.seat == s.host }?.name } ?? "" }

    // MARK: Verbinding

    /// Terug bij de tafel met een nieuwe verbinding (na een uitnodiging of "Terug naar tafel").
    func reattach(_ new: OnlineTransport) {
        transport.onEvent = nil
        transport.close()
        transport = new
        rejoining = epoch > 0
        status = .connecting
        greeted = []
        hellos = [:]
        listen()
    }

    private func listen() {
        transport.onEvent = { [weak self] event in self?.handle(event) }
        for peer in transport.peers { greet(peer.id, ask: true) }
        scheduleRetry()
        refresh()
    }

    private func isConnected(_ id: String?) -> Bool {
        guard let id else { return false }
        return id == localID || transport.peers.contains { $0.id == id }
    }

    private func handle(_ event: TransportEvent) {
        guard !closed else { return }
        switch event {
        case .connected(let peer):
            departed.remove(peer.id)
            greet(peer.id, ask: true)
            if peer.id == hostID { stopClaim() }
            scheduleRetry()
        case .disconnected(let id):
            hellos[id] = nil
            greeted.remove(id)
            if let host {
                host.disconnected(id)
            } else if epoch == 0 {
                if hostID == id { hostID = nil; state = nil }
                elect()
            } else if id == hostID {
                hostGone(after: departed.contains(id) ? 0 : OnlineTiming.hostGrace)
            }
        case .complete:
            elect()
        case .message(let data, let sender):
            receive(data, from: sender)
        case .failed(let text):
            if epoch == 0 { status = .failed(text) }
        }
        refresh()
    }

    private func post(_ body: Wire.Body, to id: String) {
        let packet = Wire.Packet(table: table, epoch: epoch, body)
        if id != localID {
            transport.send(packet.data, to: [id])
        } else if case .state(let state) = body {
            apply(state)
        } else if case .error(let error) = body {
            show(error)
        }
    }

    private func postToAll(_ body: Wire.Body) {
        for peer in transport.peers { post(body, to: peer.id) }
    }

    private func greet(_ id: String, ask: Bool) {
        greeted.insert(id)
        post(.hello(.init(you: id, name: transport.local.name, host: epoch > 0 ? hostID : nil, ask: ask)), to: id)
    }

    /// Een kennismaking kan verloren gaan als de ander nog niet luisterde: herhaal hem dan.
    private func scheduleRetry() {
        cancelRetry?()
        cancelRetry = clock.after(OnlineTiming.retry) { [weak self] in
            guard let self, !self.closed else { return }
            let silent = self.transport.peers.filter { self.hellos[$0.id] == nil }
            for peer in silent { self.greet(peer.id, ask: true) }
            if !silent.isEmpty || (self.epoch == 0 && self.hostID == nil) {
                self.elect()
                self.refresh()
                self.scheduleRetry()
            }
        }
    }

    // MARK: Berichten

    private func receive(_ data: Data, from sender: String) {
        guard let packet = try? JSONDecoder().decode(Wire.Packet.self, from: data) else { return }
        if packet.v != Wire.version {
            if epoch == 0 { status = .failed(L.moveError(.version, minOpen: 0)) }
            return
        }
        switch packet.body {
        case .hello(let hello):
            receive(hello, packet, from: sender)
        case .state(let new):
            receive(new, packet, from: sender)
        case .move(let move):
            // Een zet voor een oude gastheer telt niet; de speler heeft dan al een nieuwe toestand.
            guard let host, packet.table == table, packet.epoch == epoch else { return }
            host.receive(move, from: sender)
        case .error(let error):
            if error == .gameStarted, state == nil {
                status = .failed(L.moveError(error, minOpen: 0))
            } else if sender == hostID, packet.epoch == epoch {
                show(error)
            }
        case .snapshot(let value):
            guard host == nil, sender == hostID, packet.table == table, packet.epoch == epoch else { return }
            snapshot = (packet.epoch, value)
        case .claim:
            receiveClaim(packet, from: sender)
        case .accept:
            guard cancelClaim != nil, packet.table == table, packet.epoch == epoch + 1 else { return }
            accepted.insert(sender)
            tryTakeOver()
        case .leave:
            departed.insert(sender)
            if let host {
                host.left(sender)
            } else if epoch > 0, sender == hostID {
                hostGone(after: 0)
            }
        }
    }

    private func receive(_ hello: Wire.Hello, _ packet: Wire.Packet, from sender: String) {
        guard hello.you == localID else {
            status = .failed(L.playersDontMatch)
            return
        }
        hellos[sender] = hello
        departed.remove(sender)
        if let theirs = packet.table, packet.epoch > 0 {
            if table != nil, theirs != table {
                // Een ander spel. Heb ik hier een lopend spel met anderen, dan blijft dat; anders schuif ik aan.
                if host != nil, transport.peers.count > 1 { return }
                forget()
            }
            if packet.epoch > epoch {
                // Er is een nieuwere gastheer dan ik ken (of dan ik zelf was).
                stepDown()
                table = theirs
                epoch = packet.epoch
                hostID = hello.host
            }
        }
        if hello.ask || !greeted.contains(sender) { greet(sender, ask: false) }
        if let host {
            host.connected(sender)
        } else {
            elect()
        }
    }

    private func receive(_ new: Wire.State, _ packet: Wire.Packet, from sender: String) {
        guard host == nil else { return }
        if packet.epoch == 0 {
            // De lobby: alleen van de speler die ook volgens mij gastheer is.
            guard epoch == 0, sender == hostID else { return }
        } else if packet.epoch == epoch, packet.table == table {
            guard sender == hostID else { return }
        } else if packet.epoch > epoch, table == nil || packet.table == table {
            // Een nieuw spel van de gastheer uit de lobby, of een overname door de reserve.
            let reserve = state?.reserve.flatMap { seat in state?.players.first { $0.seat == seat }?.id }
            guard state == nil || sender == hostID || sender == reserve || !isConnected(hostID) else { return }
            epoch = packet.epoch
            table = packet.table
            hostID = sender
        } else {
            return
        }
        stopClaim()
        rejoining = false
        apply(new)
    }

    // MARK: Gastheer kiezen (voor het spel begint)

    /// Iedereen is er en heeft zich gemeld: de speler met het laagste kenmerk is gastheer. Elk toestel komt zo
    /// zonder overleg op dezelfde speler uit.
    private func elect() {
        guard epoch == 0, !rejoining, transport.isComplete, !transport.peers.isEmpty else { return }
        let ids = transport.peers.map(\.id)
        guard ids.allSatisfy({ hellos[$0] != nil && hellos[$0]?.host == nil }) else { return }
        let elected = min(localID, ids.min() ?? localID)
        if elected != hostID { state = nil }
        hostID = elected
        if elected == localID { updateLobby(lobbySetup) }
    }

    @ObservationIgnored private var lobbySetup = GameSetup.load()

    /// De gastheer koos (andere) regels: laat ze iedereen zien.
    func updateLobby(_ setup: GameSetup) {
        lobbySetup = setup
        guard epoch == 0, isHost else { return }
        let people = lobbyPlayers
        for (i, person) in people.enumerated() {
            post(.state(Wire.State(
                you: i, host: people.firstIndex { $0.id == localID } ?? 0, phase: .lobby, options: Wire.Options(setup),
                players: people.enumerated().map {
                    Wire.PlayerView(seat: $0, id: $1.id, name: $1.name, status: .human, cards: 0, opened: false,
                                    score: 0, ready: false)
                })), to: person.id)
        }
        refresh()
    }

    /// Alle spelers op volgorde van kenmerk; dat is ook de volgorde aan tafel.
    private var lobbyPlayers: [OnlinePeer] {
        ([transport.local] + transport.peers).sorted { $0.id < $1.id }
    }

    /// De gastheer begint het spel, met `bots` computerspelers erbij.
    func start(_ setup: GameSetup, bots: Int) {
        let players = lobbyPlayers
        guard epoch == 0, isHost, players.count >= 2, players.count <= 4 else { return }
        table = UUID().uuidString
        epoch = 1
        let new = OnlineHost.start(players: players, bots: bots, setup: setup, localID: localID, clock: clock,
                                   aiPauseScale: aiPauseScale) { [weak self] body, id in self?.post(body, to: id) }
        becomeHost(new)
    }

    private func becomeHost(_ new: OnlineHost) {
        host = new
        hostID = localID
        snapshot = nil
        // De computer wacht ook online tot de kaarten op dit scherm liggen.
        new.game.waitForAnimations = { [weak self] in await self?.game.waitForAnimations?() }
        new.onMissing = { [weak self] in self?.transport.bringBack($0) }
        // Wie wegviel tussen het lezen van de toestand en nu, telt ook als weg.
        for seat in new.seats {
            if let id = seat.playerID, seat.status == .human, !isConnected(id) { new.disconnected(id) }
        }
        refresh()
    }

    // MARK: De gastheer valt weg

    private func hostGone(after delay: Double) {
        guard host == nil, epoch > 0, !isOver, let snapshot, snapshot.epoch == epoch else { return }
        stopClaim()
        cancelClaim = clock.after(delay) { [weak self] in self?.claim() }
    }

    private func stopClaim() {
        cancelClaim?()
        cancelClaim = nil
        accepted = []
    }

    /// Als reserve: vraag de anderen of zij de gastheer ook kwijt zijn, en neem het dan over.
    private func claim() {
        guard !closed, host == nil, !isConnected(hostID) || departed.contains(hostID ?? "") else { return stopClaim() }
        cancelClaim = clock.after(OnlineTiming.retry) { [weak self] in self?.claim() }
        for peer in transport.peers where !departed.contains(peer.id) {
            transport.send(Wire.Packet(table: table, epoch: epoch + 1, .claim).data, to: [peer.id])
        }
        tryTakeOver()
        refresh()
    }

    private func tryTakeOver() {
        guard host == nil, let snapshot, snapshot.epoch == epoch else { return }
        let people = snapshot.value.seats.filter { $0.isPerson && !departed.contains($0.playerID ?? "") }.count
        // Met drie of meer mensen is een meerderheid nodig: anders is waarschijnlijk alleen mijn eigen verbinding weg,
        // en spelen de anderen gewoon door met de oude gastheer.
        guard people <= 2 || (accepted.count + 1) * 2 > people else { return }
        stopClaim()
        epoch += 1
        let connected = Set(transport.peers.map(\.id)).subtracting(departed)
        hostID = localID
        for id in connected { greet(id, ask: false) }
        becomeHost(OnlineHost.takeOver(snapshot.value, connected: connected, departed: departed, localID: localID,
                                       clock: clock, aiPauseScale: aiPauseScale) { [weak self] body, id in self?.post(body, to: id) })
    }

    private func receiveClaim(_ packet: Wire.Packet, from sender: String) {
        guard host == nil, packet.table == table else { return }
        if packet.epoch == epoch + 1 {
            let reserve = state?.reserve.flatMap { seat in state?.players.first { $0.seat == seat }?.id }
            guard sender == reserve, !isConnected(hostID) || departed.contains(hostID ?? "") else { return }
            epoch = packet.epoch
            hostID = sender
        }
        guard packet.epoch == epoch, sender == hostID else { return }
        post(.accept, to: sender)
    }

    /// Een ander is gastheer geworden: ga als gewone speler verder.
    private func stepDown() {
        host?.stop()
        host = nil
        snapshot = nil
        stopClaim()
    }

    private func forget() {
        stepDown()
        table = nil
        epoch = 0
        hostID = nil
        state = nil
        previousStatus = [:]
        shownResultRound = 0
        dealtRound = 0
        lastTurn = ""
    }

    // MARK: Weggaan

    /// Van tafel gaan: de computer neemt je plaats over. Een gastheer draagt het spel over aan de reserve.
    func leave() {
        guard !closed else { return }
        postToAll(.leave)
        closed = true
        host?.stop()
        host = nil
        stopClaim()
        cancelRetry?()
        cancelNotice?()
        let transport = transport
        transport.onEvent = nil
        // Even wachten, zodat het laatste bericht nog weg kan.
        _ = clock.after(0.5) { transport.close() }
    }

    private func refresh() {
        if case .failed = status { return }
        let new: Status
        if closed {
            new = .offline
        } else if let host {
            new = host.isPaused ? .offline : .playing
        } else if epoch == 0 {
            new = state == nil ? .connecting : .lobby
        } else if state == nil {
            new = .connecting
        } else if isOver || isConnected(hostID) {
            new = .playing
        } else {
            new = transport.peers.isEmpty ? .offline : .hostLost
        }
        guard new != status else { return }
        status = new
        if new == .playing, let table { onPlaying?(table) }
    }

    // MARK: Jouw zetten

    func send(_ move: GameMove) {
        if host != nil {
            // Net als bij de andere spelers: eerst klaar op tafel, dan pas naar de gastheer.
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.host?.receive(move, from: self.localID)
            }
        } else if status == .playing, let hostID {
            post(.move(move), to: hostID)
        } else {
            game.message = L.notConnectedNow
            game.warning = true
            return
        }
        if move == .ready {
            game.message = L.waitingForOthers
            game.warning = false
        }
    }

    // MARK: De toestand op tafel

    /// Na een taalwissel: alle teksten opnieuw, in de nieuwe taal.
    func refreshTexts() {
        lastTurn = ""
        if let state { apply(state) }
    }

    /// Zet de toestand van de gastheer in `game`, met jezelf als speler 0.
    private func apply(_ s: Wire.State) {
        let n = s.players.count
        guard n > 0, s.players.indices.contains(s.you), s.players.indices.contains(s.host),
              s.players.indices.contains(s.current) else { return }
        noticeStatusChanges(s)
        state = s
        defer { refresh() }
        func local(_ seat: Int) -> Int { (seat - s.you + n) % n }
        func name(_ seat: Int) -> String {
            seat == s.you ? L.you : s.players.indices.contains(seat) ? s.players[seat].name : ""
        }

        let g = game
        g.minOpen = s.options.minOpen
        g.endScore = s.options.endScore
        g.jokerToHand = s.options.jokerToHand
        g.exactSetSwap = s.options.exactSetSwap
        g.freeSingleDiscard = s.options.freeSingleDiscard
        g.round = s.round
        guard s.phase != .lobby else { return }

        if s.round != dealtRound {
            dealtRound = s.round
            g.staged = []
            g.stagedInfo = []
            g.selected = []
            g.jokerChoice = nil
            g.players = []
        }
        // Jouw hand: houd de volgorde die je zelf koos; nieuwe kaarten komen achteraan.
        let newDeal = g.players.isEmpty
        let stagedIDs = Set(g.staged.flatMap { $0 }.map(\.id))
        let ids = Set(s.hand.map(\.id))
        var hand = (g.players.first?.hand ?? []).filter { ids.contains($0.id) && !stagedIDs.contains($0.id) }
        let have = Set(hand.map(\.id))
        hand += s.hand.filter { !have.contains($0.id) && !stagedIDs.contains($0.id) }

        g.players = (0..<n).map { i in
            let p = s.players[(i + s.you) % n]
            var player = Player(id: i, isHuman: i == 0)
            player.displayName = i == 0 ? nil : p.name
            player.onlineStatus = p.status
            player.opened = p.opened
            player.score = p.score
            // Van de anderen kennen we alleen het aantal kaarten.
            player.hand = i == 0 ? hand : (0..<p.cards).map { Card(id: -1 - $0, suit: nil, rank: 0) }
            return player
        }
        if newDeal {
            g.sortHand(bySuit: true)
            // Kom je terug in een lopende ronde, dan is er niets uit te delen.
            g.freshDeal = s.phase == .draw && !s.stockDrawn
        }
        g.stock = (0..<s.stock).map { Card(id: -1000 - $0, suit: nil, rank: 0) }
        g.discard = s.discard
        g.stockDrawn = s.stockDrawn
        g.melds = s.melds.map { m in
            Meld(id: m.id, ownerID: local(m.owner), cards: m.layout.map(\.card),
                 info: MeldInfo(type: m.type, layout: m.layout, value: m.value),
                 ownerName: m.owner == s.you ? nil : name(m.owner))
        }
        g.current = local(s.current)
        switch s.phase {
        case .draw: g.phase = .draw
        case .play: g.phase = .play
        case .lobby, .roundOver, .gameOver: g.phase = .roundOver
        }
        g.finished = s.phase == .gameOver
        g.tookID = s.tookID
        g.newID = s.newID
        g.swaps = s.swaps
        g.log = s.log.map { $0.text(you: s.you, name: name) }
        g.started = true
        g.updatedAt = Date()

        // Niet (meer) aan de beurt: klaargelegde kaarten gaan terug in de hand.
        if !g.canPlay {
            for cards in g.staged { g.players[0].hand.append(contentsOf: cards) }
            g.staged = []
            g.stagedInfo = []
            g.jokerChoice = nil
        }
        let handIDs = Set(g.players[0].hand.map(\.id))
        g.selected = g.selected.filter { handIDs.contains($0) }

        // Melding onder je naam bij een nieuwe beurt.
        let turn = "\(s.round)-\(s.current)-\(s.phase)-\(s.players[s.current].status)-\(s.players[s.you].status)"
        if turn != lastTurn {
            lastTurn = turn
            updateMessage(s)
        }
        showResult(s, local: local, name: name)
    }

    private func showResult(_ s: Wire.State, local: (Int) -> Int, name: (Int) -> String) {
        guard let r = s.result, s.phase == .roundOver || s.phase == .gameOver else {
            game.roundResult = nil // de volgende ronde is begonnen
            return
        }
        guard r.round != shownResultRound, !(s.phase == .roundOver && s.players[s.you].ready) else { return }
        shownResultRound = r.round
        game.roundResult = RoundResult(
            winnerName: r.winner.map(name),
            humanWon: r.winner == s.you,
            rows: r.rows.map { .init(id: local($0.p), name: name($0.p), points: $0.points, total: $0.total) }
                .sorted { $0.id < $1.id },
            gameOver: r.gameOver,
            champions: r.champions.map(name),
            humanSoleChampion: r.champions == [s.you],
            winner: r.winner.map(local),
            stuck: r.stuck)
    }

    private func updateMessage(_ s: Wire.State) {
        let g = game
        g.warning = false
        if s.phase == .roundOver || s.phase == .gameOver {
            g.message = s.phase == .roundOver && s.players[s.you].ready ? L.waitingForOthers : ""
        } else if s.players[s.you].status == .computer {
            g.message = L.computerFinishesYourTurn
        } else if s.current == s.you {
            g.refreshMessage()
            if g.phase == .play, g.tookCardPending { g.message = L.useTakenCard }
        } else {
            let p = s.players[s.current]
            g.message = p.status == .computer ? L.computerPlaysFor(p.name) : L.turnOf(p.name)
        }
    }

    private func show(_ error: MoveError) {
        game.message = L.moveError(error, minOpen: game.minOpen)
        game.warning = true
    }

    /// Laat even een melding zien als een speler wegvalt, de computer het overneemt of iemand terug is.
    private func noticeStatusChanges(_ s: Wire.State) {
        guard s.phase != .lobby else { return }
        defer { previousStatus = Dictionary(uniqueKeysWithValues: s.players.map { ($0.seat, $0.status) }) }
        for p in s.players where p.seat != s.you {
            guard let old = previousStatus[p.seat], old != p.status else { continue }
            switch p.status {
            case .away: showNotice(L.lostConnection(p.name, human: false))
            case .computer: showNotice(L.computerTakesOver(p.name, human: false))
            case .human: showNotice(L.playerIsBack(p.name, human: false))
            case .bot: break
            }
        }
    }

    private func showNotice(_ text: String) {
        notice = text
        cancelNotice?()
        cancelNotice = clock.after(4) { [weak self] in self?.notice = nil }
    }
}
