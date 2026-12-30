import Foundation
import Testing
@testable import Jokeren

/// Clock that only runs when the test says so.
@MainActor
private final class ManualClock: OnlineClock {
    private struct Entry { let id: Int; let at: Double; let action: @MainActor () -> Void }
    private var now = 0.0
    private var entries: [Entry] = []
    private var counter = 0

    func after(_ seconds: Double, _ action: @escaping @MainActor () -> Void) -> () -> Void {
        counter += 1
        let id = counter
        entries.append(Entry(id: id, at: now + seconds, action: action))
        return { [weak self] in MainActor.assumeIsolated { self?.entries.removeAll { $0.id == id } } }
    }

    /// Runs the next waiting time that falls within `limit`.
    func step(until limit: Double) -> Bool {
        guard let next = entries.filter({ $0.at <= limit }).min(by: { ($0.at, $0.id) < ($1.at, $1.id) }) else {
            now = max(now, limit)
            return false
        }
        entries.removeAll { $0.id == next.id }
        now = max(now, next.at)
        next.action()
        return true
    }

    var time: Double { now }
}

/// A table with simulated devices, connected through the in-memory network.
@MainActor
private final class Bench {
    let network = MemoryNetwork()
    let clock = ManualClock()
    var tables: [String: OnlineTable] = [:]

    init(_ ids: [String]) async {
        Language.current = .dutch
        for id in ids { add(id) }
        network.connect(ids)
        await settle()
    }

    func add(_ id: String, rejoining: Bool = false) {
        let table = OnlineTable(transport: network.join(id, name: "Naam-\(id)"), rejoining: rejoining, clock: clock)
        table.aiPauseScale = 0
        tables[id] = table
    }

    subscript(_ id: String) -> OnlineTable { tables[id]! }
    var hosts: [OnlineTable] { tables.values.filter { $0.host != nil } }
    var host: OnlineHost { hosts[0].host! }

    /// Delivers messages and lets the computer play until everything is quiet.
    func settle() async {
        var quiet = 0
        while quiet < 60 {
            quiet = network.deliver() ? 0 : quiet + 1
            await Task.yield()
        }
    }

    /// Deals the first round again in a fixed way, with A to start. With random cards someone occasionally goes
    /// out within a few turns, and then the game is over before the test gets to the part it is about.
    func dealFixedCards() async {
        let g = host.game
        var generator = SeededGenerator(seed: 1)
        var deck = makeDeck(using: &generator)
        for i in g.players.indices {
            g.players[i].hand = Array(deck.prefix(13))
            deck.removeFirst(13)
        }
        g.discard = [deck.removeLast()]
        g.stock = deck
        g.current = 0
        g.onSave?(g) // the host sends the new cards to everyone, and to the reserve
        await settle()
        checkCards()
    }

    func pass(_ seconds: Double) async {
        let limit = clock.time + seconds
        while clock.step(until: limit) { await settle() }
        await settle()
    }

    /// Whose turn it is according to the host, if that is a person.
    var turn: OnlineTable? {
        let host = host
        guard host.game.phase != .roundOver, let id = host.seats[host.game.current].playerID else { return nil }
        return host.seats[host.game.current].status == .human ? tables[id] : nil
    }

    /// Plays one turn through the regular buttons of the game table.
    func playTurn(_ table: OnlineTable) async {
        let g = table.game
        guard g.isMyTurn else { return }
        if g.phase == .draw {
            g.humanDraw(fromDiscard: false)
            await settle()
        }
        guard g.canPlay else { return }
        let found = leavingDiscard(findMelds(in: g.me.hand), of: g.me.hand, keep: g.cardsToKeep)
        if !g.me.opened, found.reduce(0, { $0 + $1.value }) >= g.minOpen {
            for meld in found { await lay(meld.cards, table) }
            g.humanOpen()
            await settle()
        } else if g.me.opened {
            for meld in found { await lay(meld.cards, table) }
        }
        if g.canPlay, g.me.opened {
            for card in g.me.hand where g.canPlay && g.me.hand.count > g.cardsToKeep {
                // Keep a joker as long as a new meld is possible.
                if card.isJoker, g.me.hand.count > 3 { continue }
                guard let meld = g.melds.first(where: { g.mayChange(0, $0) && analyze($0.cards + [card]) != nil }) else { continue }
                g.selected = [card.id]
                g.tapMeld(meld.id, slot: nil)
                if let choice = g.jokerChoice { g.resolveJokerChoice(choice, with: choice.options[0]) }
                await settle()
            }
        }
        guard g.canPlay, let card = g.me.hand.max(by: { ($0.isJoker ? -1 : $0.penalty) < ($1.isJoker ? -1 : $1.penalty) }) else { return }
        g.selected = [card.id]
        g.humanDiscard()
        await settle()
    }

    private func lay(_ cards: [Card], _ table: OnlineTable) async {
        let g = table.game
        guard g.canPlay else { return }
        g.selected = Set(cards.map(\.id))
        g.humanMeld()
        if let choice = g.jokerChoice { g.resolveJokerChoice(choice, with: choice.options.last!) }
        await settle()
    }

    /// Plays until the game is over, and checks the cards after every turn.
    func playToTheEnd(limit: Int = 4000) async {
        for _ in 0..<limit {
            if hosts.isEmpty || host.game.finished { return }
            if host.game.phase == .roundOver {
                for table in tables.values where table.game.roundResult != nil { table.game.newRound() }
                await settle()
            } else if let table = turn {
                await playTurn(table)
            } else {
                await settle()
            }
            checkCards()
        }
        Issue.record("het spel kwam niet uit")
    }

    /// All 108 cards exist exactly once, and everyone sees their real hand.
    func checkCards(_ location: SourceLocation = #_sourceLocation) {
        let host = host
        #expect(host.game.allCards.map(\.id).sorted() == Array(0..<108), sourceLocation: location)
        for (i, seat) in host.seats.enumerated() where seat.status == .human {
            guard let id = seat.playerID, let table = tables[id] else { continue }
            let g = table.game
            let shown = g.players[0].hand + g.staged.flatMap { $0 }
            #expect(shown.map(\.id).sorted() == host.game.players[i].hand.map(\.id).sorted(), sourceLocation: location)
        }
    }
}

@MainActor
@Suite("Online spelen", .serialized)
struct OnlineTests {
    init() { Language.current = .dutch }

    private func packet(_ sent: MemoryNetwork.Sent) throws -> Wire.Packet {
        try JSONDecoder().decode(Wire.Packet.self, from: sent.data)
    }

    // MARK: Lobby

    @Test func everyoneAgreesOnTheHostAndSeesTheRules() async {
        let bench = await Bench(["C", "A", "B"])
        #expect(["A", "B", "C"].allSatisfy { bench[$0].hostID == "A" }, "laagste kenmerk is gastheer")
        bench["A"].updateLobby(GameSetup(minOpen: 51, endScore: 0, jokerToHand: false))
        await bench.settle()
        for id in ["B", "C"] {
            #expect(bench[id].status == .lobby)
            #expect(bench[id].state?.options.minOpen == 51)
            #expect(bench[id].state?.options.jokerToHand == false)
            bench[id].start(GameSetup(), bots: 0) // only the host can start
        }
        #expect(bench.hosts.isEmpty)
        bench["A"].start(GameSetup(minOpen: 51, endScore: 0, jokerToHand: false), bots: 1)
        await bench.settle()
        #expect(bench["B"].game.players.count == 4)
        #expect(bench["B"].game.minOpen == 51 && !bench["B"].game.jokerToHand)
        #expect(bench["B"].game.players[0].name == "Jij")
        #expect(bench["B"].game.players[1].name == "Naam-C")
    }

    @Test func noHostBeforeEveryoneIsConnected() async {
        let network = MemoryNetwork(), clock = ManualClock()
        let a = OnlineTable(transport: network.join("A", name: "A"), clock: clock)
        let b = OnlineTable(transport: network.join("B", name: "B"), clock: clock)
        network.link("A", "B") // someone is still being waited for
        network.deliver()
        #expect(a.hostID == nil && b.hostID == nil)
        #expect(a.status == .connecting)
    }

    // MARK: Different versions of the app

    /// A table for A with players whose app has a different version. They say hello in the order of the list.
    private func tableWithVersions(_ others: [(id: String, version: Int)]) async -> Bench {
        let bench = await Bench(["A"])
        for other in others { _ = bench.network.join(other.id, name: "Naam-\(other.id)") }
        bench.network.connect(["A"] + others.map(\.id))
        for other in others { sayHello(from: other.id, version: other.version, in: bench) }
        await bench.settle()
        return bench
    }

    /// Another version may use a different format, so only the number is readable.
    private func sayHello(from id: String, version: Int, to receiver: String = "A", in bench: Bench) {
        bench.network.inject(Data(#"{"v":\#(version),"type":"unknown"}"#.utf8), from: id, to: receiver)
    }

    private func expectNoStart(_ bench: Bench, _ location: SourceLocation = #_sourceLocation) async {
        for table in bench.tables.values { table.start(GameSetup(), bots: 1) }
        await bench.settle()
        #expect(bench.hosts.isEmpty, sourceLocation: location)
        for table in bench.tables.values {
            #expect(table.epoch == 0 && !table.game.started, sourceLocation: location)
        }
    }

    @Test func newerVersionOfAnotherPlayerMeansThisAppIsOutdated() async {
        let bench = await tableWithVersions([("B", Wire.version + 1)])
        #expect(bench["A"].status == .outdated)
        await expectNoStart(bench)
        #expect(bench["A"].status == .outdated)
    }

    @Test func olderVersionNamesThatPlayer() async {
        let bench = await tableWithVersions([("B", Wire.version - 1)])
        #expect(bench["A"].status == .othersOutdated(["Naam-B"]))
        await expectNoStart(bench)
        // Neither the repeated hellos nor the end of the connection replaces the message.
        await bench.pass(OnlineTiming.retry * 3)
        bench["A"].transport.onEvent?(.failed("verbroken"))
        bench.network.isolate("B")
        await bench.settle()
        #expect(bench["A"].status == .othersOutdated(["Naam-B"]))
    }

    @Test(arguments: [["B", "C", "D"], ["B", "D", "C"], ["C", "B", "D"], ["C", "D", "B"], ["D", "B", "C"], ["D", "C", "B"]])
    func orderOfDifferentVersionsDoesNotMatter(_ order: [String]) async {
        // One newer and two older: this app has to be updated anyway.
        let mixed = ["B": Wire.version + 1, "C": Wire.version - 1, "D": Wire.version - 2]
        var bench = await tableWithVersions(order.map { ($0, mixed[$0]!) })
        #expect(bench["A"].status == .outdated)
        await expectNoStart(bench)
        // Only older ones: all of them are named, always in the same order.
        bench = await tableWithVersions(order.map { ($0, Wire.version - 1) })
        #expect(bench["A"].status == .othersOutdated(["Naam-B", "Naam-C", "Naam-D"]))
        await expectNoStart(bench)
    }

    @Test(arguments: [["B", "C"], ["C", "B"]])
    func threePlayersWithMixedVersions(_ order: [String]) async {
        let versions = ["B": Wire.version + 1, "C": Wire.version - 1]
        let bench = await tableWithVersions(order.map { ($0, versions[$0]!) })
        #expect(bench["A"].status == .outdated)
        await expectNoStart(bench)
    }

    @Test func oneOutdatedPlayerStopsAWaitingLobby() async {
        let bench = await Bench(["A", "B"])
        #expect(bench["A"].isHost && bench["B"].status == .lobby)
        _ = bench.network.join("C", name: "Naam-C")
        bench.network.connect(["A", "B", "C"])
        for id in ["A", "B"] { sayHello(from: "C", version: Wire.version - 1, to: id, in: bench) }
        await bench.settle()
        for id in ["A", "B"] { #expect(bench[id].status == .othersOutdated(["Naam-C"])) }
        await expectNoStart(bench)
    }

    @Test func otherVersionDoesNotDisturbARunningGame() async {
        let bench = await Bench(["A", "B"])
        bench["A"].start(GameSetup(), bots: 0)
        await bench.settle()
        for version in [Wire.version - 1, Wire.version + 1] { sayHello(from: "B", version: version, in: bench) }
        await bench.settle()
        #expect(bench["A"].status == .playing)
    }

    @Test func versionTextsNameThePlayers() {
        #expect(L.othersOutdated(["Anna"]).hasPrefix("Anna heeft een oudere versie"))
        #expect(L.othersOutdated(["Anna", "Bram", "Cas"]).hasPrefix("Anna, Bram en Cas hebben een oudere versie"))
        Language.current = .english
        defer { Language.current = .dutch }
        #expect(L.othersOutdated(["Anna"]).hasPrefix("Anna has an older version"))
        #expect(L.othersOutdated(["Anna", "Bram"]).hasPrefix("Anna and Bram have an older version"))
        #expect(L.outdated.hasPrefix("Your version of Potje Jokeren is too old"))
    }

    @Test func appStoreLinkNeedsARealID() {
        #expect(AppStorePage.url(for: "1234567890")?.absoluteString == "https://apps.apple.com/app/id1234567890")
        #expect(AppStorePage.url(for: "") == nil && AppStorePage.url(for: "id123") == nil)
        #expect(AppStorePage.appID == nil || AppStorePage.url != nil, "een ingevuld ID geeft altijd een link")
    }

    // MARK: Complete games

    @Test(arguments: [(["A", "B"], 0), (["A", "B", "C", "D"], 0), (["A", "B"], 2)])
    func fullGame(_ ids: [String], _ bots: Int) async throws {
        let bench = await Bench(ids)
        var trackers: [String: AchievementTracker] = [:]
        for id in ids {
            let defaults = try #require(UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)"))
            trackers[id] = AchievementTracker(defaults: defaults)
            bench[id].game.achievements = trackers[id]
        }
        bench["A"].start(GameSetup(endScore: 100), bots: bots)
        await bench.settle()
        await bench.playToTheEnd()
        // The achievements follow from what the host sends, also for the host itself.
        for id in ids {
            let tracker = try #require(trackers[id]), game = bench[id].game
            #expect(tracker.count(.regular) == game.round, "elke ronde telt één keer")
            #expect(tracker.isEarned(.onlineGame))
            #expect(tracker.isEarned(.wentDown) == game.events.contains { $0.t == .wentDown && $0.p == 0 })
            #expect(tracker.isEarned(.firstWin) == game.roundResult?.humanWonGame)
        }
        #expect(bench.host.game.finished)
        for id in ids {
            #expect(bench[id].isOver)
            #expect(bench[id].game.roundResult?.gameOver == true)
            #expect(bench[id].game.log.contains { $0.contains("wint ronde") })
            // The host sends only the latest part each time, but everyone keeps the whole history.
            let game = bench[id].game
            #expect(game.log.last?.hasPrefix("Ronde 1 begint.") == true)
            #expect(game.events.filter { $0.t == .roundStarts }.compactMap(\.round) == Array((1...game.round).reversed()))
            let report = ProblemReport(game: game).text
            #expect(!report.contains("Naam-"), "geen namen van andere spelers in een melding")
            #expect(report.contains("Speler 2") && report.contains("Een online spel heeft geen codes."))
        }

        // Check the bytes that were really sent: nobody gets someone else's cards.
        var hands: [String: Set<Int>] = [:]
        for sent in bench.network.sent {
            #expect(sent.data.count < 80_000, "past in één GameKit-bericht")
            let text = String(decoding: sent.data, as: UTF8.self)
            switch try packet(sent).body {
            case .snapshot:
                #expect(sent.to == "B", "de volledige toestand gaat alleen naar de vaste reserve")
            case .state(let state):
                #expect(state.players[state.you].id == sent.to)
                #expect(text.components(separatedBy: "\"hand\":").count == 2, "precies één hand in het bericht")
                if state.phase != .lobby { #expect(state.hand.count == state.players[state.you].cards) }
                hands[sent.to] = Set(state.hand.map(\.id))
                // No card that someone else holds in their hand at this moment.
                let visible = Set((state.discard + state.melds.flatMap { $0.layout.map(\.card) }).map(\.id))
                #expect(visible.isDisjoint(with: hands[sent.to] ?? []))
            default:
                break
            }
        }
    }

    @Test func stateNeverContainsHiddenCards() async throws {
        let bench = await Bench(["A", "B", "C"])
        bench["A"].start(GameSetup(), bots: 1)
        await bench.settle()
        for _ in 0..<12 {
            guard bench.host.game.phase != .roundOver, let table = bench.turn else { break }
            await bench.playTurn(table)
            let game = bench.host.game
            guard game.phase != .roundOver else { break }
            for seat in game.players.indices {
                let data = Wire.Packet(table: "t", epoch: 1, .state(bench.host.view(for: seat))).data
                let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
                var ids: Set<Int> = []
                // Every card in the message is an object with `id` and `rank`; the history may mention old, face-up cards.
                func collect(_ value: Any) {
                    if let list = value as? [Any] { list.forEach(collect) }
                    if let dict = value as? [String: Any] {
                        if let id = dict["id"] as? Int, dict["rank"] != nil { ids.insert(id) }
                        dict.filter { $0.key != "log" }.values.forEach(collect)
                    }
                }
                collect(object)
                let others = game.players.indices.filter { $0 != seat }.flatMap { game.players[$0].hand.map(\.id) }
                #expect(ids.isDisjoint(with: others))
                #expect(ids.isDisjoint(with: game.stock.map(\.id)))
            }
        }
    }

    /// All hands follow from a round code or a random number generator. So those are in no message to a
    /// regular player and on no device at the table; only the reserve gets the generators.
    private func checkNothingRevealsTheDeal(_ bench: Bench, reserves: [Int: String],
                                            _ location: SourceLocation = #_sourceLocation) throws {
        func keys(_ value: Any) -> Set<String> {
            if let list = value as? [Any] { return list.reduce(into: []) { $0.formUnion(keys($1)) } }
            guard let dict = value as? [String: Any] else { return [] }
            return dict.values.reduce(into: Set(dict.keys)) { $0.formUnion(keys($1)) }
        }
        let secret: Set = ["roundCode", "roundCodes", "nextSeed", "seed", "starter", "cardRng", "computerRng"]
        var snapshots = 0
        for sent in bench.network.sent {
            let packet = try packet(sent)
            let found = keys(try JSONSerialization.jsonObject(with: sent.data)).intersection(secret)
            if case .snapshot(let value) = packet.body {
                snapshots += 1
                #expect(sent.to == reserves[packet.epoch], sourceLocation: location)
                #expect(value.game.roundCode == nil, sourceLocation: location)
                #expect(value.game.cardRng != nil, "de reserve schudt verder met dezelfde reeks", sourceLocation: location)
                #expect(found.isSuperset(of: ["cardRng", "computerRng"]), "de controle herkent de namen", sourceLocation: location)
            } else {
                #expect(found.isEmpty, "\(found) in een bericht aan \(sent.to)", sourceLocation: location)
            }
        }
        #expect(snapshots > 0, sourceLocation: location)
        for table in bench.tables.values {
            #expect(table.game.roundCode == nil, "geen code op tafel, ook niet bij de gastheer", sourceLocation: location)
            #expect(table.host?.game.roundCode == nil, sourceLocation: location)
        }
    }

    @Test func dealStaysSecretAlsoAfterATakeOverAReshuffleAndANewRound() async throws {
        let bench = await Bench(["A", "B", "C"])
        bench["A"].start(GameSetup(endScore: 500), bots: 0)
        await bench.settle()
        await bench.dealFixedCards()
        for _ in 0..<3 { if let table = bench.turn { await bench.playTurn(table) } }
        try checkNothingRevealsTheDeal(bench, reserves: [1: "B"])

        bench["A"].leave()
        await bench.settle()
        await bench.pass(1)
        bench.tables["A"] = nil
        let host = try #require(bench["B"].host)
        #expect(bench["C"].hostID == "B")
        // The computer (A) plays by itself; after that it is a person's turn, who starts with an empty draw pile.
        try #require(host.game.phase == .draw)
        let table = try #require(bench.turn)
        host.game.discard = host.game.stock + host.game.discard
        host.game.stock = []
        table.game.humanDraw(fromDiscard: false)
        await bench.settle()
        #expect(host.game.events.contains { $0.t == .reshuffled })
        #expect(host.game.stock.count > 1)
        bench.checkCards()

        // Play on into the next round, which the new host shuffles and deals.
        let round = host.game.round
        for _ in 0..<2000 where host.game.round == round {
            if host.game.phase == .roundOver {
                for table in bench.tables.values where table.game.roundResult != nil { table.game.newRound() }
                await bench.settle()
            } else if let table = bench.turn {
                await bench.playTurn(table)
            }
            bench.checkCards()
        }
        #expect(host.game.round == round + 1)
        #expect(bench["C"].game.round == round + 1)
        try checkNothingRevealsTheDeal(bench, reserves: [1: "B", 2: "C"])
    }

    @Test func roundsWithoutCodeAreNotDerivedFromTheSeed() {
        // Same seed, but online: the cards must then not follow from it, not in later rounds either.
        let games = (0..<2).map { _ in
            let game = Game()
            game.aiPauseScale = 0
            game.usesRoundCode = false
            game.newGame(opponents: 2, minOpen: 30, endScore: 100, humans: [0, 1, 2],
                         code: RoundCode(seed: 1, players: 3, starter: 0))
            return game
        }
        for _ in 0..<3 {
            #expect(games.allSatisfy { $0.roundCode == nil })
            #expect(games[0].players.map(\.hand) != games[1].players.map(\.hand))
            games.forEach { $0.newRound() }
        }
    }

    @Test func everyoneSeesTheSameResultWhenNobodyCanGoOut() async throws {
        let bench = await Bench(["A", "B", "C"])
        bench["A"].start(GameSetup(endScore: 100), bots: 0)
        await bench.settle()
        let host = bench.host, g = host.game
        // Set the table just before the deadlock: only full sets, and whoever's turn it is has two cards left.
        g.melds = [meld("5S 5H 5D 5C", id: 90, from: 500), meld("9S 9H 9D 9C", id: 91, from: 510)]
        g.stock = cards("2S 3H", from: 520)
        g.discard = cards("4D", from: 530)
        for i in g.players.indices { g.players[i].opened = true }
        g.players[g.current].hand = cards("HS 7C", from: 540)
        g.players[(g.current + 1) % 3].hand = cards("AH", from: 550)
        g.players[(g.current + 2) % 3].hand = cards("*", from: 560)
        g.phase = .play
        let seat = g.current
        host.receive(.discard(541), from: ["A", "B", "C"][seat])
        await bench.settle()

        var points = [0, 0, 0]
        points[seat] = 10
        points[(seat + 1) % 3] = 11
        points[(seat + 2) % 3] = 25
        for (i, id) in ["A", "B", "C"].enumerated() {
            let result = try #require(bench[id].game.roundResult)
            #expect(result.stuck == true && result.winner == nil && result.winnerName == nil && !result.humanWon)
            // On every device you are at the top.
            #expect(result.rows.map(\.points) == (0..<3).map { points[(i + $0) % 3] })
            #expect(bench[id].game.log.first == "Niemand kan nog uitgaan.")
        }
        for table in bench.tables.values { table.game.newRound() }
        await bench.settle()
        #expect(g.round == 2 && g.phase == .draw)
        bench.checkCards()
        #expect(bench["C"].game.roundResult == nil)
    }

    // MARK: Moves that are not allowed

    @Test func nobodyWinsBeforeEveryoneHadATurnOnline() async throws {
        let bench = await Bench(["A", "B", "C"])
        bench["A"].start(GameSetup(endScore: 100), bots: 0)
        await bench.settle()
        let g = bench.host.game
        #expect(bench.tables.values.allSatisfy { $0.game.firstTurnsToCome == 2 })
        let seat = g.current, id = ["A", "B", "C"][seat]
        g.melds = [meld("5H 6H 7H", id: 90, from: 500)]
        g.players[seat].opened = true
        g.players[seat].hand = cards("8H 2C", from: 540)
        g.phase = .play
        let eight = [g.players[seat].hand[0]]
        let info = try #require(analyze(g.melds[0].cards + eight))
        bench.host.receive(.layOff(meld: 90, MeldPlan(eight, as: info)), from: id)
        await bench.settle()
        #expect(g.players[seat].hand.count == 2 && bench[id].game.message == L.waitForFirstTurns)
        bench.host.receive(.discard(541), from: id)
        await bench.settle()
        #expect(g.roundResult == nil)
        #expect(bench.tables.values.allSatisfy { $0.game.firstTurnsToCome == 1 })
    }

    @Test func hostRefusesLayingOffInTheTurnOfGoingDown() async throws {
        let bench = await Bench(["A", "B"])
        bench["A"].start(GameSetup(endScore: 100), bots: 0)
        await bench.settle()
        let g = bench.host.game, seat = g.current, id = ["A", "B"][seat]
        g.melds = [meld("5H 6H 7H", id: 90, owner: 1 - seat, from: 500)]
        g.players[seat].hand = cards("HS HH HD 8H 2C 3S", from: 540)
        g.phase = .play
        let set = Array(g.players[seat].hand.prefix(3)), eight = g.players[seat].hand[3]
        bench.host.receive(.open([MeldPlan(set, as: try #require(analyze(set)))]), from: id)
        await bench.settle()
        let mine = bench[id].game
        #expect(bench.tables.values.allSatisfy { $0.game.openedThisTurn && $0.game.layOffNextTurn })
        // On the device itself the run of the other does not light up, your own set would.
        mine.selected = [eight.id]
        #expect(!mine.melds.contains { mine.selectionFits($0) })
        #expect(mine.melds.map { mine.mayChange(0, $0) } == [false, true])
        // Straight to the host, as a changed app could do.
        let info = try #require(analyze(g.melds[0].cards + [eight]))
        bench.host.receive(.layOff(meld: 90, MeldPlan([eight], as: info)), from: id)
        await bench.settle()
        #expect(g.melds[0].cards.count == 3 && mine.message == L.waitToLayOff)
        bench.host.receive(.discard(544), from: id)
        await bench.settle()
        #expect(bench.tables.values.allSatisfy { !$0.game.openedThisTurn })
    }

    @Test func hostRefusesToLayTheLastCard() async throws {
        let bench = await Bench(["A", "B"])
        bench["A"].start(GameSetup(endScore: 100), bots: 0)
        await bench.settle()
        let g = bench.host.game
        g.melds = [meld("5H 6H 7H", id: 90, from: 500)]
        g.firstTurnsToCome = 0
        for i in g.players.indices { g.players[i].opened = true }
        g.players[g.current].hand = cards("8H", from: 540)
        g.phase = .play
        let seat = g.current, id = ["A", "B"][seat]
        let info = try #require(analyze(g.melds[0].cards + g.players[seat].hand))
        // Straight to the host, as a changed app could do.
        bench.host.receive(.layOff(meld: 90, MeldPlan(g.players[seat].hand, as: info)), from: id)
        await bench.settle()
        #expect(g.phase == .play && g.players[seat].hand.count == 1)
        #expect(bench[id].game.message == L.mustKeepCard)
        bench.host.receive(.discard(540), from: id)
        await bench.settle()
        #expect(g.roundResult?.winner == seat)
        #expect(bench[id].game.roundResult?.humanWon == true)
    }

    @Test func movesOutOfTurnAndInvalidMovesAreRefused() async throws {
        let bench = await Bench(["A", "B", "C"])
        bench["A"].start(GameSetup(), bots: 0)
        await bench.settle()
        let host = bench.host
        let current = host.game.current
        let ids = ["A", "B", "C"]
        let other = ids[(current + 1) % 3]
        let me = ids[current]

        func unchanged(_ move: GameMove, by id: String) {
            let before = host.game.players.map(\.hand), phase = host.game.phase
            host.receive(move, from: id)
            #expect(host.game.players.map(\.hand) == before)
            #expect(host.game.phase == phase && host.game.current == current)
        }
        unchanged(.draw(fromDiscard: false), by: other)
        unchanged(.discard(host.game.players[current].hand[0].id), by: me) // not drawn yet
        unchanged(.draw(fromDiscard: false), by: "Z") // is not at the table
        host.receive(.draw(fromDiscard: false), from: me)
        #expect(host.game.phase == .play)
        let hand = host.game.players[current].hand
        unchanged(.draw(fromDiscard: false), by: me)
        unchanged(.discard(host.game.players[(current + 1) % 3].hand[0].id), by: me) // someone else's card
        var twice = MeldPlan([hand[0]], as: MeldInfo(type: .set, layout: [], value: 0))
        twice.cards = [hand[0].id, hand[0].id, hand[0].id]
        unchanged(.open([twice]), by: me)
        unchanged(.open([]), by: me)
        unchanged(.meld(twice), by: me) // not gone down yet
        unchanged(.ready, by: me)
        await bench.settle()
        #expect(bench[me].game.warning, "de speler ziet waarom het niet mocht")
        bench.checkCards()
    }

    @Test func senderComesFromTheTransport() async {
        let bench = await Bench(["A", "B", "C"])
        bench["A"].start(GameSetup(), bots: 0)
        await bench.settle()
        let host = bench.host
        let table = bench["A"].table, current = host.game.current
        let ids = ["A", "B", "C"]
        let liar = ids.first { $0 != ids[current] && $0 != "A" }!
        // A move in which the sender specifies a different seat: the seat number does not count.
        let text = "{\"v\":1,\"table\":\"\(table!)\",\"epoch\":1,\"type\":\"draw\",\"from\":\"stock\",\"seat\":\(current),\"you\":\(current)}"
        bench.network.inject(Data(text.utf8), from: liar, to: "A")
        await bench.settle()
        #expect(host.game.phase == .draw)

        // A state from someone who is not the host is ignored, even with a higher epoch number.
        let victim = liar == "B" ? "C" : "B"
        let before = bench[victim].game.players[0].hand
        for epoch in [1, 9] {
            let fake = Wire.State(you: 0, host: 0, phase: .play, options: .init(GameSetup()),
                                  players: [.init(seat: 0, id: victim, name: "x", status: .human, cards: 0,
                                                  opened: false, score: 0, ready: false)])
            // Only the reserve (B) may start a new epoch; so C never may.
            if liar == "B" && epoch == 9 { continue }
            bench.network.inject(Wire.Packet(table: table, epoch: epoch, .state(fake)).data, from: liar, to: victim)
        }
        await bench.settle()
        #expect(bench[victim].game.players[0].hand == before)
        #expect(bench[victim].hostID == "A")
        // Garbage does not break anything.
        bench.network.inject(Data("geen json".utf8), from: liar, to: "A")
        bench.network.inject(Data("{\"v\":2}".utf8), from: liar, to: "A")
        await bench.settle()
        #expect(bench["A"].status == .playing)
    }

    // MARK: Dropping out

    @Test func computerTakesOverAndPlayerReturns() async {
        let bench = await Bench(["A", "B", "C"])
        bench["A"].start(GameSetup(), bots: 0)
        await bench.settle()
        await bench.dealFixedCards()
        bench.network.isolate("C")
        await bench.settle()
        #expect(bench.host.seats[2].status == .away)
        #expect(bench["C"].status == .offline, "de wegvaller ziet dat de eigen verbinding weg is")
        #expect((bench["A"].transport as? MemoryTransport)?.missing == ["C"])
        await bench.pass(9)
        #expect(bench.host.seats[2].status == .away)
        await bench.pass(2)
        #expect(bench.host.seats[2].status == .computer)
        #expect(bench["B"].game.players.first { $0.name == "Naam-C" }?.onlineStatus == .computer)
        #expect(bench["B"].notice == "De computer speelt voor Naam-C.")
        #expect(bench.hosts.count == 1, "wie alleen zelf offline is, wordt geen gastheer")
        // The computer plays C's turns.
        for _ in 0..<6 { if let table = bench.turn { await bench.playTurn(table) } }
        #expect(bench.host.game.events.contains { $0.p == 2 && $0.t == .discarded } || bench.host.game.phase == .roundOver)

        // C comes back on a freshly started app: only the Game Center player counts.
        bench.add("C")
        bench.network.connect(["A", "B", "C"])
        await bench.settle()
        #expect(bench.host.seats[2].status == .human)
        #expect(bench["C"].status == .playing)
        #expect(bench["C"].state?.you == 2)
        bench.checkCards()
        await bench.playToTheEnd()
        #expect(bench["C"].isOver)
    }

    @Test func shortInterruptionKeepsYourSeat() async {
        let bench = await Bench(["A", "B"])
        bench["A"].start(GameSetup(), bots: 1)
        await bench.settle()
        bench.network.isolate("B")
        await bench.pass(4)
        bench.network.link("A", "B")
        await bench.settle()
        await bench.pass(20)
        #expect(bench.host.seats[1].status == .human)
        #expect(bench["B"].status == .playing)
        #expect(bench.hosts.count == 1)
    }

    @Test func takeOverInTheMiddleOfATurnPutsTheDiscardBack() async {
        let bench = await Bench(["A", "B", "C"])
        bench["A"].start(GameSetup(), bots: 0)
        await bench.settle()
        await bench.dealFixedCards()
        // Play until it is C's turn; C takes a discard and then drops out.
        while bench.host.game.current != 2, let table = bench.turn { await bench.playTurn(table) }
        bench["C"].game.humanDraw(fromDiscard: true)
        await bench.settle()
        #expect(bench.host.game.phase == .play)
        #expect(bench["C"].game.tookCardPending)
        bench.network.isolate("C")
        await bench.pass(11)
        #expect(bench.host.game.current != 2, "de computer maakte de beurt af")
        bench.checkCards()
    }

    @Test func singleDiscardIsFreeForTheGuestToo() async {
        let bench = await Bench(["A", "B"])
        bench["A"].start(GameSetup(freeSingleDiscard: true), bots: 0)
        await bench.settle()
        for _ in 0..<2 {
            guard let table = bench.turn else { Issue.record("niemand aan de beurt"); return }
            #expect(table.game.discardIsFree)
            table.game.humanDraw(fromDiscard: true)
            await bench.settle()
            #expect(!table.game.tookCardPending)
            let taken = table.game.tookID
            table.game.selected = [table.game.me.hand.first { $0.id != taken }!.id]
            table.game.humanDiscard()
            await bench.settle()
        }
        #expect(!bench.host.game.stockDrawn)
        await bench.playTurn(bench.turn!)
        #expect(bench.host.game.stockDrawn)
        #expect(bench["A"].game.stockDrawn && bench["B"].game.stockDrawn)
        bench.checkCards()
    }

    @Test func leavingOnPurposeIsImmediateAndNotInvitedBack() async {
        let bench = await Bench(["A", "B", "C"])
        bench["A"].start(GameSetup(), bots: 0)
        await bench.settle()
        bench["C"].leave()
        await bench.settle()
        #expect(bench.host.seats[2].status == .computer)
        await bench.pass(1)
        #expect((bench["A"].transport as? MemoryTransport)?.missing == [])
    }

    @Test func strangerCannotJoinARunningGame() async {
        let bench = await Bench(["A", "B"])
        bench["A"].start(GameSetup(), bots: 0)
        await bench.settle()
        bench.add("Z")
        bench.network.connect(["A", "Z"])
        await bench.settle()
        #expect(bench["Z"].status == .failed("Dit spel is al begonnen zonder jou."))
        #expect(bench["Z"].state == nil)
    }

    // MARK: The host drops out

    @Test func reserveTakesOverAndOldHostReturnsAsPlayer() async {
        let bench = await Bench(["A", "B", "C", "D"])
        bench["A"].start(GameSetup(), bots: 0)
        await bench.settle()
        await bench.dealFixedCards()
        for _ in 0..<5 { if let table = bench.turn { await bench.playTurn(table) } }
        let hands = bench.host.game.players.map { Set($0.hand.map(\.id)) }
        #expect(bench.host.game.phase != .roundOver, "de overname valt midden in een ronde")

        bench.network.isolate("A")
        await bench.settle()
        #expect(bench["A"].status == .offline, "de oude gastheer speelt niet alleen door")
        #expect(bench["A"].host?.isPaused == true)
        await bench.pass(6)
        #expect(bench["B"].host != nil)
        #expect(["B", "C", "D"].allSatisfy { bench[$0].epoch == 2 && bench[$0].hostID == "B" })
        #expect(bench["C"].status == .playing)
        #expect(bench["B"].host?.game.players.map { Set($0.hand.map(\.id)) } == hands, "zelfde kaarten als voor de overname")
        await bench.pass(6)
        #expect(bench["B"].host?.seats[0].status == .computer)

        // The old host comes back and becomes a regular player.
        bench.network.connect(["A", "B", "C", "D"])
        await bench.settle()
        #expect(bench["A"].host == nil && bench["A"].epoch == 2 && bench["A"].hostID == "B")
        #expect(bench["A"].status == .playing)
        #expect(bench["B"].host?.seats[0].status == .human)
        #expect(bench.hosts.count == 1)
        bench.checkCards()

        // An old message from the first epoch no longer changes anything.
        let before = bench["C"].game.players[0].hand
        if let old = bench.network.sent.first(where: { $0.from == "A" && $0.to == "C" && (try? packet($0))?.epoch == 1 }) {
            bench.network.inject(old.data, from: "A", to: "C")
        }
        await bench.settle()
        #expect(bench["C"].game.players[0].hand == before && bench["C"].hostID == "B")
        await bench.playToTheEnd()
        #expect(["A", "B", "C", "D"].allSatisfy { bench[$0].isOver })
    }

    @Test func isolatedReserveDoesNotBecomeHost() async {
        let bench = await Bench(["A", "B", "C"])
        bench["A"].start(GameSetup(), bots: 0)
        await bench.settle()
        bench.network.unlink("A", "B") // B first notices that A is gone and only later that C is gone
        await bench.pass(6)
        #expect(bench["B"].host == nil, "C heeft A nog, dus C gaat niet akkoord")
        bench.network.unlink("B", "C")
        await bench.pass(30)
        #expect(bench["B"].host == nil)
        #expect(bench["B"].status == .offline)
        #expect(bench["A"].host?.seats[1].status == .computer)
        #expect(bench["A"].epoch == 1)
        #expect(bench["A"].host?.reserveID == "C", "er is een nieuwe reserve")
    }

    @Test func hostLeavingHandsOverAtOnce() async {
        let bench = await Bench(["A", "B", "C"])
        bench["A"].start(GameSetup(), bots: 0)
        await bench.settle()
        bench["A"].leave()
        await bench.settle()
        await bench.pass(1)
        #expect(bench["B"].host != nil)
        #expect(bench["B"].host?.seats[0].status == .computer)
        #expect(bench["C"].hostID == "B")
        await bench.pass(10)
        #expect(bench["C"].status == .playing)
        bench.checkCards()
    }

    @Test func withTwoPlayersTheOtherPlaysOn() async {
        let bench = await Bench(["A", "B"])
        bench["A"].start(GameSetup(), bots: 0)
        await bench.settle()
        bench.network.isolate("A")
        bench.tables["A"] = nil // the host's app has been closed
        await bench.pass(12)
        #expect(bench["B"].host?.seats[0].status == .computer)
        #expect(bench["B"].status == .playing)
        bench.add("A", rejoining: true)
        bench.network.connect(["A", "B"])
        await bench.settle()
        #expect(bench["A"].host == nil && bench["A"].status == .playing && bench["A"].epoch == 2)
        bench.checkCards()
    }

    // MARK: Saving and messages

    @Test func oldSavedGameStillLoads() throws {
        // As a version without online play saved it: without displayName, onlineStatus, winner and ownerName.
        let game = makeGame(hands: [cards("2C 5H *"), cards("9S 9H", from: 50)], melds: [meld("5H * 7H")], phase: .play)
        game.roundResult = RoundResult(winnerName: "Anna", humanWon: false, rows: [], gameOver: false, champions: [],
                                       humanSoleChampion: false, winner: 1)
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(game.snapshot)) as? [String: Any])
        var result = try #require(object["roundResult"] as? [String: Any])
        result["winner"] = nil
        object["roundResult"] = result
        let data = try JSONSerialization.data(withJSONObject: object)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!["displayName", "onlineStatus", "ownerName", "\"winner\""].contains { text.contains($0) })
        let copy = Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: data))
        #expect(copy.players.map(\.name) == ["Jij", "Anna"])
        #expect(copy.melds[0].owner == "Anna")
    }

    @Test func movesKeepThePrototypeFormat() throws {
        let joker = JokerSpec(id: 104, rank: 6, suit: .hearts)
        var plan = MeldPlan([], as: MeldInfo(type: .run, layout: [], value: 0))
        plan.cards = [1, 104]
        plan.jokers = [joker]
        let moves: [GameMove] = [.draw(fromDiscard: true), .undoTake, .open([plan]), .meld(plan), .layOff(meld: 3, plan),
                                 .swap(meld: 1, joker: 2, card: 3), .undoSwaps, .discard(7), .ready]
        for move in moves {
            let body = try JSONDecoder().decode(Wire.Packet.self, from: Wire.Packet(table: "t", epoch: 1, .move(move)).data).body
            guard case .move(let copy) = body else { Issue.record("geen zet"); continue }
            #expect(copy == move)
        }
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(GameMove.layOff(meld: 3, plan))) as? [String: Any])
        #expect(json["type"] as? String == "layoff" && json["meld"] as? Int == 3 && json["cards"] as? [Int] == [1, 104])
    }

    @Test func tableGroupIsStableAndRolesFitTogether() {
        #expect(GameKitTransport.group(for: "abc") == GameKitTransport.group(for: "abc"))
        #expect(GameKitTransport.group(for: "abc") != GameKitTransport.group(for: "abd"))
        #expect(GameKitTransport.group(for: "abc") > Wire.version)
        // Only host + returning player together form a complete match.
        #expect(GameKitTransport.hostAttributes | GameKitTransport.returningAttributes == .max)
    }
}
