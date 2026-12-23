import Foundation
import Testing
@testable import Jokeren

/// Klok die alleen loopt als de test dat zegt.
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

    /// Voert de eerstvolgende wachttijd uit die binnen `limit` valt.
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

/// Een tafel met nagemaakte toestellen, verbonden via het netwerk in het geheugen.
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

    /// Bezorgt berichten en laat de computer spelen tot alles stil is.
    func settle() async {
        var quiet = 0
        while quiet < 60 {
            quiet = network.deliver() ? 0 : quiet + 1
            await Task.yield()
        }
    }

    func pass(_ seconds: Double) async {
        let limit = clock.time + seconds
        while clock.step(until: limit) { await settle() }
        await settle()
    }

    /// Wie volgens de gastheer aan de beurt is, als dat een mens is.
    var turn: OnlineTable? {
        let host = host
        guard host.game.phase != .roundOver, let id = host.seats[host.game.current].playerID else { return nil }
        return host.seats[host.game.current].status == .human ? tables[id] : nil
    }

    /// Speelt één beurt via de gewone knoppen van de speltafel.
    func playTurn(_ table: OnlineTable) async {
        let g = table.game
        guard g.isMyTurn else { return }
        if g.phase == .draw {
            g.humanDraw(fromDiscard: false)
            await settle()
        }
        guard g.canPlay else { return }
        let found = findMelds(in: g.me.hand)
        if !g.me.opened, found.reduce(0, { $0 + $1.value }) >= g.minOpen {
            for meld in found { await lay(meld.cards, table) }
            g.humanOpen()
            await settle()
        } else if g.me.opened {
            for meld in found { await lay(meld.cards, table) }
        }
        if g.canPlay, g.me.opened {
            for card in g.me.hand where g.canPlay {
                // Een joker alleen aanleggen om uit te gaan.
                if card.isJoker, g.me.hand.count > 2 { continue }
                guard let meld = g.melds.first(where: { analyze($0.cards + [card]) != nil }) else { continue }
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

    /// Speelt tot het spel uit is, en controleert na elke beurt de kaarten.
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

    /// Alle 108 kaarten bestaan precies één keer, en iedereen ziet zijn echte hand.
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
            bench[id].start(GameSetup(), bots: 0) // alleen de gastheer kan beginnen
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
        network.link("A", "B") // er wordt nog op iemand gewacht
        network.deliver()
        #expect(a.hostID == nil && b.hostID == nil)
        #expect(a.status == .connecting)
    }

    // MARK: Volledige spellen

    @Test(arguments: [(["A", "B"], 0), (["A", "B", "C", "D"], 0), (["A", "B"], 2)])
    func fullGame(_ ids: [String], _ bots: Int) async throws {
        let bench = await Bench(ids)
        bench["A"].start(GameSetup(endScore: 100), bots: bots)
        await bench.settle()
        await bench.playToTheEnd()
        #expect(bench.host.game.finished)
        for id in ids {
            #expect(bench[id].isOver)
            #expect(bench[id].game.roundResult?.gameOver == true)
            #expect(bench[id].game.log.contains { $0.contains("wint ronde") })
        }

        // Controleer de bytes die echt verstuurd zijn: niemand krijgt andermans kaarten.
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
                // Geen kaart die een ander op dit moment in de hand heeft.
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
                // Elke kaart in het bericht is een object met `id` en `rank`; het verloop mag oude, open kaarten noemen.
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

    /// Uit een rondecode of een toevalsgenerator volgen alle handen. Die staan dus in geen enkel bericht aan een
    /// gewone speler en op geen enkel toestel op tafel; alleen de reserve krijgt de generatoren.
    private func checkNothingRevealsTheDeal(_ bench: Bench, reserves: [Int: String],
                                            _ location: SourceLocation = #_sourceLocation) throws {
        func keys(_ value: Any) -> Set<String> {
            if let list = value as? [Any] { return list.reduce(into: []) { $0.formUnion(keys($1)) } }
            guard let dict = value as? [String: Any] else { return [] }
            return dict.values.reduce(into: Set(dict.keys)) { $0.formUnion(keys($1)) }
        }
        let secret: Set = ["roundCode", "nextSeed", "seed", "starter", "cardRng", "computerRng"]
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
        for _ in 0..<3 { if let table = bench.turn { await bench.playTurn(table) } }
        try checkNothingRevealsTheDeal(bench, reserves: [1: "B"])

        bench["A"].leave()
        await bench.settle()
        await bench.pass(1)
        bench.tables["A"] = nil
        let host = try #require(bench["B"].host)
        #expect(bench["C"].hostID == "B")
        // De computer (A) speelt vanzelf; daarna is een mens aan de beurt en begint met een lege stapel.
        try #require(host.game.phase == .draw)
        let table = try #require(bench.turn)
        host.game.discard = host.game.stock + host.game.discard
        host.game.stock = []
        table.game.humanDraw(fromDiscard: false)
        await bench.settle()
        #expect(host.game.events.contains { $0.t == .reshuffled })
        #expect(host.game.stock.count > 1)
        bench.checkCards()

        // Speel door tot in de volgende ronde, die de nieuwe gastheer schudt en deelt.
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
        // Zelfde seed, maar online: dan mogen de kaarten er niet uit volgen, ook niet in latere rondes.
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
        // Zet de tafel vlak voor de patstelling: alleen volle sets, en wie aan de beurt is heeft nog twee kaarten.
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
            // Op elk toestel sta jij bovenaan.
            #expect(result.rows.map(\.points) == (0..<3).map { points[(i + $0) % 3] })
            #expect(bench[id].game.log.first == "Niemand kan nog uitgaan.")
        }
        for table in bench.tables.values { table.game.newRound() }
        await bench.settle()
        #expect(g.round == 2 && g.phase == .draw)
        bench.checkCards()
        #expect(bench["C"].game.roundResult == nil)
    }

    // MARK: Zetten die niet mogen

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
        unchanged(.discard(host.game.players[current].hand[0].id), by: me) // nog niet gepakt
        unchanged(.draw(fromDiscard: false), by: "Z") // zit niet aan tafel
        host.receive(.draw(fromDiscard: false), from: me)
        #expect(host.game.phase == .play)
        let hand = host.game.players[current].hand
        unchanged(.draw(fromDiscard: false), by: me)
        unchanged(.discard(host.game.players[(current + 1) % 3].hand[0].id), by: me) // kaart van een ander
        var twice = MeldPlan([hand[0]], as: MeldInfo(type: .set, layout: [], value: 0))
        twice.cards = [hand[0].id, hand[0].id, hand[0].id]
        unchanged(.open([twice]), by: me)
        unchanged(.open([]), by: me)
        unchanged(.meld(twice), by: me) // nog niet uitgekomen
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
        // Een zet waarin de afzender een andere stoel opgeeft: het stoelnummer telt niet.
        let text = "{\"v\":1,\"table\":\"\(table!)\",\"epoch\":1,\"type\":\"draw\",\"from\":\"stock\",\"seat\":\(current),\"you\":\(current)}"
        bench.network.inject(Data(text.utf8), from: liar, to: "A")
        await bench.settle()
        #expect(host.game.phase == .draw)

        // Een toestand van iemand die geen gastheer is, wordt genegeerd, ook met een hoger termijnnummer.
        let victim = liar == "B" ? "C" : "B"
        let before = bench[victim].game.players[0].hand
        for epoch in [1, 9] {
            let fake = Wire.State(you: 0, host: 0, phase: .play, options: .init(GameSetup()),
                                  players: [.init(seat: 0, id: victim, name: "x", status: .human, cards: 0,
                                                  opened: false, score: 0, ready: false)])
            // Alleen de reserve (B) mag een nieuwe termijn beginnen; C dus nooit.
            if liar == "B" && epoch == 9 { continue }
            bench.network.inject(Wire.Packet(table: table, epoch: epoch, .state(fake)).data, from: liar, to: victim)
        }
        await bench.settle()
        #expect(bench[victim].game.players[0].hand == before)
        #expect(bench[victim].hostID == "A")
        // Rommel laat niets omvallen.
        bench.network.inject(Data("geen json".utf8), from: liar, to: "A")
        bench.network.inject(Data("{\"v\":2}".utf8), from: liar, to: "A")
        await bench.settle()
        #expect(bench["A"].status == .playing)
    }

    // MARK: Wegvallen

    @Test func computerTakesOverAndPlayerReturns() async {
        let bench = await Bench(["A", "B", "C"])
        bench["A"].start(GameSetup(), bots: 0)
        await bench.settle()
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
        // De computer speelt de beurten van C.
        for _ in 0..<6 { if let table = bench.turn { await bench.playTurn(table) } }
        #expect(bench.host.game.events.contains { $0.p == 2 && $0.t == .discarded } || bench.host.game.phase == .roundOver)

        // C komt terug op een nieuw opgestarte app: alleen de Game Center-speler telt.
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
        // Speel tot C aan de beurt is; C pakt een aflegkaart en valt dan weg.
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

    // MARK: De gastheer valt weg

    @Test func reserveTakesOverAndOldHostReturnsAsPlayer() async {
        let bench = await Bench(["A", "B", "C", "D"])
        bench["A"].start(GameSetup(), bots: 0)
        await bench.settle()
        for _ in 0..<5 { if let table = bench.turn { await bench.playTurn(table) } }
        let hands = bench.host.game.players.map { Set($0.hand.map(\.id)) }
        let phase = bench.host.game.phase

        bench.network.isolate("A")
        await bench.settle()
        #expect(bench["A"].status == .offline, "de oude gastheer speelt niet alleen door")
        #expect(bench["A"].host?.isPaused == true)
        await bench.pass(6)
        #expect(bench["B"].host != nil)
        #expect(["B", "C", "D"].allSatisfy { bench[$0].epoch == 2 && bench[$0].hostID == "B" })
        #expect(bench["C"].status == .playing)
        if phase != .roundOver {
            #expect(bench["B"].host?.game.players.map { Set($0.hand.map(\.id)) } == hands, "zelfde kaarten als voor de overname")
        }
        await bench.pass(6)
        #expect(bench["B"].host?.seats[0].status == .computer)

        // De oude gastheer komt terug en wordt gewone speler.
        bench.network.connect(["A", "B", "C", "D"])
        await bench.settle()
        #expect(bench["A"].host == nil && bench["A"].epoch == 2 && bench["A"].hostID == "B")
        #expect(bench["A"].status == .playing)
        #expect(bench["B"].host?.seats[0].status == .human)
        #expect(bench.hosts.count == 1)
        bench.checkCards()

        // Een oud bericht uit de eerste termijn verandert niets meer.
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
        bench.network.unlink("A", "B") // B merkt eerst dat A weg is en pas later dat C weg is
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
        bench.tables["A"] = nil // de app van de gastheer is afgesloten
        await bench.pass(12)
        #expect(bench["B"].host?.seats[0].status == .computer)
        #expect(bench["B"].status == .playing)
        bench.add("A", rejoining: true)
        bench.network.connect(["A", "B"])
        await bench.settle()
        #expect(bench["A"].host == nil && bench["A"].status == .playing && bench["A"].epoch == 2)
        bench.checkCards()
    }

    // MARK: Bewaren en berichten

    @Test func oldSavedGameStillLoads() throws {
        // Zoals een versie zonder online spelen het bewaarde: zonder displayName, onlineStatus, winner en ownerName.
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
        // Alleen gastheer + terugkeerder vormen samen een volledige match.
        #expect(GameKitTransport.hostAttributes | GameKitTransport.returningAttributes == .max)
    }
}
