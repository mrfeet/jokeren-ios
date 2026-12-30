import Foundation
import Observation

/// An online table on this device. Agrees with the other devices on who is the host, shows the state that the
/// host sends in a regular `Game` (where you are always player 0) and sends your moves to the host.
/// If this device is the host itself, an `OnlineHost` also runs here; it talks to this class as if it were a
/// regular player. Knows nothing about GameKit.
@MainActor
@Observable
final class OnlineTable: GameRemote {
    enum Status: Equatable {
        /// Waiting until everyone is connected.
        case connecting
        /// The host chooses the rules and starts.
        case lobby
        case playing
        /// The host is gone; the reserve takes over.
        case hostLost
        /// This device itself has no connection (any more).
        case offline
        /// This app is older than that of another player: this player has to update.
        case outdated
        /// These players (by name) have an older app and have to update.
        case othersOutdated([String])
        case failed(String)
    }

    /// The game table that the views show.
    let game = Game()
    private(set) var status: Status = .connecting
    /// The last state from the host.
    private(set) var state: Wire.State?
    /// Short message on the table, for example "The computer plays for Anna".
    private(set) var notice: String?
    /// Identifier of the host.
    private(set) var hostID: String?
    /// Identifier of this game; also needed to come back later.
    private(set) var table: String?
    private(set) var epoch = 0
    /// Called when the game starts or continues, with the identifier of the game.
    @ObservationIgnored var onPlaying: ((String) -> Void)?
    /// The computer's thinking pauses (0 in tests).
    @ObservationIgnored var aiPauseScale: Double = 1

    @ObservationIgnored private(set) var transport: OnlineTransport
    @ObservationIgnored private(set) var host: OnlineHost?
    @ObservationIgnored private let clock: OnlineClock
    /// If this device returns to a running game, it never becomes the host of a new game itself.
    @ObservationIgnored private var rejoining: Bool
    @ObservationIgnored private var greeted: Set<String> = []
    @ObservationIgnored private var hellos: [String: Wire.Hello] = [:]
    /// Players who left on purpose.
    @ObservationIgnored private var departed: Set<String> = []
    /// Someone at this table has a newer version of the app than this device.
    @ObservationIgnored private var newerVersionSeen = false
    /// Players with an older version of the app: their name by identifier.
    @ObservationIgnored private var olderPlayers: [String: String] = [:]
    /// As the reserve: the last complete state from the host.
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

    // MARK: Connection

    /// Back at the table with a new connection (after an invitation or "Back to the table").
    func reattach(_ new: OnlineTransport) {
        transport.onEvent = nil
        transport.close()
        transport = new
        rejoining = epoch > 0
        status = .connecting
        greeted = []
        hellos = [:]
        newerVersionSeen = false
        olderPlayers = [:]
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

    /// A hello can get lost if the other device was not listening yet: repeat it in that case.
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

    // MARK: Messages

    private func receive(_ data: Data, from sender: String) {
        guard let packet = try? JSONDecoder().decode(Wire.Packet.self, from: data) else { return }
        if packet.v != Wire.version {
            if epoch == 0 { noteVersion(packet.v, of: sender) }
            return
        }
        switch packet.body {
        case .hello(let hello):
            receive(hello, packet, from: sender)
        case .state(let new):
            receive(new, packet, from: sender)
        case .move(let move):
            // A move for an old host does not count; the player then already has a new state.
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

    /// Remembers everyone with a different version, so that the outcome does not depend on the order of the messages.
    private func noteVersion(_ version: Int, of sender: String) {
        if version > Wire.version {
            newerVersionSeen = true
        } else {
            olderPlayers[sender] = transport.peers.first { $0.id == sender }?.name
                ?? olderPlayers[sender] ?? L.unknownPlayer
        }
    }

    /// Why this game cannot start because of different versions, if that is so. An outdated app on this device
    /// comes first: that is the one thing this player can solve.
    private var versionProblem: Status? {
        guard epoch == 0 else { return nil }
        if newerVersionSeen { return .outdated }
        guard !olderPlayers.isEmpty else { return nil }
        return .othersOutdated(olderPlayers.sorted { $0.key < $1.key }.map(\.value))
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
                // A different game. If I have a running game with others here, that one stays; otherwise I join.
                if host != nil, transport.peers.count > 1 { return }
                forget()
            }
            if packet.epoch > epoch {
                // There is a newer host than the one I know (or than I was myself).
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
            // The lobby: only from the player who is the host according to me as well.
            guard epoch == 0, sender == hostID else { return }
        } else if packet.epoch == epoch, packet.table == table {
            guard sender == hostID else { return }
        } else if packet.epoch > epoch, table == nil || packet.table == table {
            // A new game from the host in the lobby, or a takeover by the reserve.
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

    // MARK: Choosing a host (before the game starts)

    /// Everyone is present and has said hello: the player with the lowest identifier is the host. This way every
    /// device arrives at the same player without consultation.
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

    /// The host chose (different) rules: show them to everyone.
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

    /// All players ordered by identifier; that is also the order at the table.
    private var lobbyPlayers: [OnlinePeer] {
        ([transport.local] + transport.peers).sorted { $0.id < $1.id }
    }

    /// The host starts the game, with `bots` computer players added.
    func start(_ setup: GameSetup, bots: Int) {
        let players = lobbyPlayers
        guard epoch == 0, isHost, versionProblem == nil, players.count >= 2, players.count <= 4 else { return }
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
        // Online too, the computer waits until the cards are in place on this screen.
        new.game.waitForAnimations = { [weak self] in await self?.game.waitForAnimations?() }
        new.onMissing = { [weak self] in self?.transport.bringBack($0) }
        // Whoever dropped out between reading the state and now also counts as gone.
        for seat in new.seats {
            if let id = seat.playerID, seat.status == .human, !isConnected(id) { new.disconnected(id) }
        }
        refresh()
    }

    // MARK: The host drops out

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

    /// As the reserve: ask the others whether they have lost the host too, and take over if so.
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
        // With three or more people a majority is needed: otherwise probably only my own connection is gone,
        // and the others simply continue with the old host.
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

    /// Someone else has become the host: continue as a regular player.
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

    // MARK: Leaving

    /// Leaving the table: the computer takes your seat. A host hands the game over to the reserve.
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
        // Wait a moment, so that the last message can still be sent.
        _ = clock.after(0.5) { transport.close() }
    }

    private func refresh() {
        if let versionProblem {
            if status != versionProblem { status = versionProblem }
            return
        }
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

    // MARK: Your moves

    func send(_ move: GameMove) {
        if host != nil {
            // Just like for the other players: first settled on the table, only then to the host.
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.host?.receive(move, from: self.localID)
            }
        } else if status == .playing, let hostID {
            post(.move(move), to: hostID)
        } else {
            game.forgetUnconfirmedMoves()
            game.message = L.notConnectedNow
            game.warning = true
            return
        }
        if move == .ready {
            game.message = L.waitingForOthers
            game.warning = false
        }
    }

    // MARK: The state on the table

    /// After a language switch: all texts again, in the new language.
    func refreshTexts() {
        lastTurn = ""
        if let state { apply(state) }
    }

    /// Puts the state from the host into `game`, with yourself as player 0.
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
        g.layOffNextTurn = s.options.layOffNextTurn
        g.hints = s.options.hints
        g.round = s.round
        guard s.phase != .lobby else { return }

        if s.round != dealtRound {
            dealtRound = s.round
            g.staged = []
            g.stagedInfo = []
            g.selected = []
            g.jokerChoice = nil
            g.players = []
            g.forgetUnconfirmedMoves()
        }
        // Your hand: keep the order you chose yourself; new cards go at the end.
        let newDeal = g.players.isEmpty
        let stagedIDs = Set(g.staged.flatMap { $0 }.map(\.id))
        let ids = Set(s.hand.map(\.id))
        g.confirmMoves(hand: ids)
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
            // For the others we only know the number of cards.
            player.hand = i == 0 ? hand : (0..<p.cards).map { Card(id: -1 - $0, suit: nil, rank: 0) }
            return player
        }
        if newDeal {
            g.sortHand(bySuit: true)
            // If you come back into a running round, there is nothing to deal.
            g.freshDeal = s.phase == .draw && !s.stockDrawn
        }
        g.stock = (0..<s.stock).map { Card(id: -1000 - $0, suit: nil, rank: 0) }
        g.discard = s.discard
        g.stockDrawn = s.stockDrawn
        g.firstTurnsToCome = s.firstTurnsToCome
        g.openedThisTurn = s.openedThisTurn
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
        let latest = s.log.map { event in
            var event = event
            event.p = event.p.map(local)
            return event
        }
        g.events = GameEvent.merge(latest, into: g.events)
        g.log = g.events.map { $0.text(you: 0) { g.players.indices.contains($0) ? g.players[$0].name : "" } }
        g.started = true
        g.updatedAt = Date()

        // Not your turn (any more): staged cards go back into the hand.
        if !g.canPlay {
            for cards in g.staged { g.players[0].hand.append(contentsOf: cards) }
            g.staged = []
            g.stagedInfo = []
            g.jokerChoice = nil
        }
        let handIDs = Set(g.players[0].hand.map(\.id))
        g.selected = g.selected.filter { handIDs.contains($0) }

        // Message under your name at a new turn.
        let turn = "\(s.round)-\(s.current)-\(s.phase)-\(s.players[s.current].status)-\(s.players[s.you].status)"
        if turn != lastTurn {
            lastTurn = turn
            updateMessage(s)
        }
        showResult(s, local: local, name: name)
    }

    private func showResult(_ s: Wire.State, local: (Int) -> Int, name: (Int) -> String) {
        guard let r = s.result, s.phase == .roundOver || s.phase == .gameOver else {
            game.roundResult = nil // the next round has started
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
        // A round that the computer finished for you does not count.
        if s.players[s.you].status == .human, let result = game.roundResult, let achievements = game.achievements,
           achievements.isNewOnlineRound("\(table ?? "")-\(r.round)") {
            game.noteResult(result, online: true)
        }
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
        game.forgetUnconfirmedMoves()
        game.message = L.moveError(error, minOpen: game.minOpen)
        game.warning = true
    }

    /// Briefly shows a message when a player drops out, the computer takes over or someone is back.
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
