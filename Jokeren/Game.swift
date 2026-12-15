import Foundation
import Observation

struct Player: Identifiable {
    let id: Int
    let name: String
    let isHuman: Bool
    var hand: [Card] = []
    var opened = false
    var score = 0
}

enum Phase { case draw, play, roundOver }

struct RoundResult: Identifiable {
    struct Row: Identifiable {
        let id: Int
        let name: String
        let points: Int
        let total: Int
    }
    let id = UUID()
    let winnerName: String?
    let humanWon: Bool
    let rows: [Row]
    let gameOver: Bool
    let champions: [String]
}

@MainActor
@Observable
final class Game {
    static let names = ["Jij", "Anna", "Bram", "Cor"]

    var players: [Player] = []
    var stock: [Card] = []
    var discard: [Card] = []
    var melds: [Meld] = []
    /// Combinaties die je klaarlegt voordat je uitkomt.
    var staged: [[Card]] = []
    var selected: Set<Int> = []
    var current = 0
    var phase: Phase = .draw
    /// De kaart die je van de aflegstapel pakte en deze beurt moet gebruiken.
    var tookID: Int?
    var newID: Int?
    var message = ""
    var warning = false
    var log: [String] = []
    var round = 0
    var minOpen = 30
    /// 0 betekent: één ronde.
    var endScore = 100
    var roundResult: RoundResult?
    var started = false

    @ObservationIgnored private var dealer = 0
    @ObservationIgnored private var meldCounter = 0
    @ObservationIgnored private var aiTask: Task<Void, Never>?
    /// Vermenigvuldiger voor de denkpauzes van de computer. 0 = geen pauze (voor tests).
    @ObservationIgnored var aiPauseScale: Double = 1

    // MARK: - Afgeleide waarden

    var me: Player { players[0] }
    var isMyTurn: Bool { started && current == 0 && phase != .roundOver }
    var canPlay: Bool { isMyTurn && phase == .play }
    var selectedCards: [Card] { players.isEmpty ? [] : players[0].hand.filter { selected.contains($0.id) } }
    var selectionInfo: MeldInfo? { selectedCards.count >= 3 ? analyze(selectedCards) : nil }
    var stagedTotal: Int { staged.reduce(0) { $0 + (analyze($1)?.value ?? 0) } }
    var tookCardPending: Bool {
        guard let t = tookID else { return false }
        return players[0].hand.contains { $0.id == t } || staged.contains { $0.contains { $0.id == t } }
    }

    // MARK: - Spelverloop

    func newGame(opponents: Int, minOpen: Int, endScore: Int) {
        aiTask?.cancel()
        players = (0...opponents).map { Player(id: $0, name: Self.names[$0], isHuman: $0 == 0) }
        self.minOpen = minOpen
        self.endScore = endScore
        dealer = Int.random(in: 0...opponents)
        round = 0
        log = []
        started = true
        newRound()
    }

    func newRound() {
        aiTask?.cancel()
        round += 1
        dealer = (dealer + 1) % players.count
        var deck = makeDeck()
        melds = []
        staged = []
        tookID = nil
        newID = nil
        selected = []
        roundResult = nil
        for i in players.indices {
            players[i].hand = Array(deck.prefix(13))
            deck.removeFirst(13)
            players[i].opened = false
        }
        discard = [deck.removeLast()]
        stock = deck
        sortHand(bySuit: true)
        current = (dealer + 1) % players.count
        addLog("Ronde \(round) begint. \(players[current].name) begint.")
        startTurn()
    }

    private func startTurn() {
        phase = .draw
        tookID = nil
        let player = players[current]
        if player.isHuman {
            say(player.opened
                ? "Pak een kaart van de stapel of de aflegstapel."
                : "Pak een kaart. Om uit te komen heb je \(minOpen) punten nodig.")
        } else {
            let index = current
            aiTask = Task { await self.aiTurn(index) }
        }
    }

    private func nextTurn() {
        current = (current + 1) % players.count
        startTurn()
    }

    private func drawFromStock() -> Card? {
        if stock.isEmpty {
            guard let top = discard.popLast() else { return nil }
            stock = discard.shuffled()
            discard = [top]
            if !stock.isEmpty { addLog("De aflegstapel is geschud en wordt de nieuwe stapel.") }
        }
        return stock.popLast()
    }

    private func addLog(_ text: String) {
        log.insert(text, at: 0)
        if log.count > 80 { log.removeLast() }
    }

    private func say(_ text: String, warn: Bool = false) {
        message = text
        warning = warn
    }

    @discardableResult
    private func placeMeld(_ pi: Int, _ cards: [Card]) -> Bool {
        guard let info = analyze(cards) else { return false }
        let ids = Set(cards.map(\.id))
        players[pi].hand.removeAll { ids.contains($0.id) }
        melds.append(Meld(id: meldCounter, owner: players[pi].name, cards: cards, info: info))
        meldCounter += 1
        return true
    }

    private func addTo(_ pi: Int, meld mi: Int, _ cards: [Card]) {
        melds[mi].cards += cards
        if let info = analyze(melds[mi].cards) { melds[mi].info = info }
        let ids = Set(cards.map(\.id))
        players[pi].hand.removeAll { ids.contains($0.id) }
    }

    func canSwap(_ meld: Meld, _ slot: Slot, with card: Card) -> Bool {
        guard !card.isJoker, slot.card.isJoker else { return false }
        if meld.info.type == .set {
            guard card.rank == slot.rank,
                  !meld.cards.contains(where: { !$0.isJoker && $0.suit == card.suit }) else { return false }
        } else {
            guard card.suit == slot.suit, card.rank == (slot.rank == 14 ? 1 : slot.rank) else { return false }
        }
        return analyze(meld.cards.map { $0.id == slot.card.id ? card : $0 }) != nil
    }

    private func swapJoker(_ pi: Int, meld mi: Int, _ slot: Slot, with card: Card) {
        melds[mi].cards = melds[mi].cards.map { $0.id == slot.card.id ? card : $0 }
        if let info = analyze(melds[mi].cards) { melds[mi].info = info }
        players[pi].hand.removeAll { $0.id == card.id }
        players[pi].hand.append(slot.card)
    }

    /// Eindigt de ronde als de speler geen kaarten meer heeft.
    private func checkOut(_ pi: Int) -> Bool {
        guard players[pi].hand.isEmpty, !(players[pi].isHuman && !staged.isEmpty) else { return false }
        endRound(winner: pi)
        return true
    }

    /// Beide stapels zijn op: de ronde stopt zonder winnaar.
    private func endRoundNoCards() {
        addLog("De kaarten zijn op.")
        endRound(winner: nil)
    }

    private func endRound(winner: Int?) {
        phase = .roundOver
        selected = []
        var rows: [RoundResult.Row] = []
        for i in players.indices {
            let points = i == winner ? 0 : players[i].hand.reduce(0) { $0 + $1.penalty }
            players[i].score += points
            rows.append(.init(id: i, name: players[i].name, points: points, total: players[i].score))
        }
        if let winner { addLog("\(players[winner].name) gaat uit en wint ronde \(round).") }
        let over = endScore == 0 || players.contains { $0.score >= endScore }
        let lowest = players.map(\.score).min() ?? 0
        roundResult = RoundResult(
            winnerName: winner.map { players[$0].name },
            humanWon: winner == 0,
            rows: rows,
            gameOver: over,
            champions: over ? players.filter { $0.score == lowest }.map(\.name) : []
        )
    }

    // MARK: - Jouw acties

    func toggle(_ card: Card) {
        guard started, phase != .roundOver else { return }
        if selected.contains(card.id) { selected.remove(card.id) } else { selected.insert(card.id) }
    }

    func humanDraw(fromDiscard: Bool) {
        guard isMyTurn, phase == .draw else { return }
        let card: Card
        if fromDiscard {
            guard let top = discard.popLast() else { return }
            card = top
            tookID = top.id
            say("Gebruik deze kaart deze beurt in een combinatie.")
            addLog("Jij pakt \(card.name) van de aflegstapel.")
        } else {
            guard let top = drawFromStock() else { endRoundNoCards(); return }
            card = top
            say(players[0].opened
                ? "Leg combinaties, leg aan of leg een kaart af."
                : "Leg combinaties klaar en kom uit, of leg een kaart af.")
            addLog("Jij pakt een kaart van de stapel.")
        }
        players[0].hand.append(card)
        newID = card.id
        phase = .play
        selected = []
    }

    func humanMeld() {
        guard canPlay else { return }
        let cards = selectedCards
        guard let info = analyze(cards) else {
            say("Geen geldige combinatie: 3–4 gelijke waarden in verschillende kleuren, of minstens 3 opeenvolgende van één kleur, met minstens 2 echte kaarten.", warn: true)
            return
        }
        if players[0].opened {
            placeMeld(0, cards)
            addLog("Jij legt een \(info.type == .set ? "set" : "rij") (\(info.value) punten).")
            selected = []
            if checkOut(0) { return }
            say("Gelegd.")
        } else {
            let ids = Set(cards.map(\.id))
            players[0].hand.removeAll { ids.contains($0.id) }
            staged.append(cards)
            selected = []
            let total = stagedTotal
            say(total >= minOpen
                ? "Klaargelegd: \(total) punten. Tik op Uitkomen."
                : "Klaargelegd: \(total) van de \(minOpen) punten.")
        }
    }

    func humanOpen() {
        guard canPlay, !players[0].opened else { return }
        let total = stagedTotal
        guard !staged.isEmpty, total >= minOpen else {
            say("Je hebt minstens \(minOpen) punten nodig om uit te komen.", warn: true)
            return
        }
        for cards in staged {
            if let info = analyze(cards) {
                melds.append(Meld(id: meldCounter, owner: players[0].name, cards: cards, info: info))
                meldCounter += 1
            }
        }
        staged = []
        players[0].opened = true
        addLog("Jij komt uit met \(total) punten.")
        say("Uitgekomen! Je kunt nu ook aanleggen en jokers ruilen.")
        _ = checkOut(0)
    }

    func unstage() {
        for cards in staged { players[0].hand.append(contentsOf: cards) }
        staged = []
        say("Kaarten teruggenomen.")
    }

    func humanDiscard() {
        guard canPlay else { return }
        let cards = selectedCards
        guard cards.count == 1, let card = cards.first else {
            say("Selecteer precies één kaart om af te leggen.", warn: true)
            return
        }
        if tookCardPending || card.id == tookID {
            say("Gebruik eerst de gepakte aflegkaart in een combinatie, of leg hem terug.", warn: true)
            return
        }
        if !staged.isEmpty { unstage() }
        players[0].hand.removeAll { $0.id == card.id }
        discard.append(card)
        selected = []
        addLog("Jij legt \(card.name) af.")
        say("")
        if checkOut(0) { return }
        nextTurn()
    }

    func undoTake() {
        guard canPlay, let t = tookID else { return }
        if staged.contains(where: { $0.contains { $0.id == t } }) { unstage() }
        guard let card = players[0].hand.first(where: { $0.id == t }) else { return }
        players[0].hand.removeAll { $0.id == t }
        discard.append(card)
        tookID = nil
        phase = .draw
        selected = []
        addLog("Jij legt de aflegkaart terug.")
        say("Pak een kaart.")
    }

    /// Tik op een combinatie op tafel: aanleggen, of een joker ruilen als je op de joker tikt.
    func tapMeld(_ meldID: Int, slot: Slot?) {
        guard canPlay, let mi = melds.firstIndex(where: { $0.id == meldID }) else { return }
        guard players[0].opened else {
            say("Je moet eerst uitkomen (\(minOpen) punten) voordat je mag aanleggen.", warn: true)
            return
        }
        let cards = selectedCards
        guard !cards.isEmpty else {
            say("Selecteer eerst kaarten uit je hand.", warn: true)
            return
        }
        if let slot, slot.card.isJoker, cards.count == 1, canSwap(melds[mi], slot, with: cards[0]) {
            swapJoker(0, meld: mi, slot, with: cards[0])
            selected = [slot.card.id]
            addLog("Jij ruilt een joker in.")
            say("Joker geruild! Hij zit nu in je hand.")
            return
        }
        guard analyze(melds[mi].cards + cards) != nil else {
            say("Die kaart(en) passen niet bij deze combinatie.", warn: true)
            return
        }
        addTo(0, meld: mi, cards)
        addLog("Jij legt \(cards.map(\.name).joined(separator: ", ")) aan.")
        selected = []
        if checkOut(0) { return }
        say("Aangelegd.")
    }

    func sortHand(bySuit: Bool) {
        guard !players.isEmpty else { return }
        func value(_ c: Card) -> Int { c.isJoker ? 99 : c.rank == 1 ? 14 : c.rank }
        func order(_ c: Card) -> Int { c.suit?.rawValue ?? 9 }
        players[0].hand.sort { a, b in
            if bySuit {
                if order(a) != order(b) { return order(a) < order(b) }
                return value(a) < value(b)
            }
            if value(a) != value(b) { return value(a) < value(b) }
            return order(a) < order(b)
        }
    }

    // MARK: - Computerspelers

    private func pause(_ ms: Int) async -> Bool {
        if aiPauseScale > 0 {
            try? await Task.sleep(nanoseconds: UInt64(Double(ms) * aiPauseScale * 1_000_000))
        } else {
            await Task.yield()
        }
        return !Task.isCancelled && phase != .roundOver
    }

    /// Een volledige beurt van computerspeler `pi`. Intern zichtbaar voor de tests.
    func aiTurn(_ pi: Int) async {
        guard await pause(700) else { return }

        // 1. Trekken
        var mustUse = false
        var takeDiscard = false
        if let top = discard.last, !top.isJoker {
            let melds = findMelds(in: players[pi].hand + [top])
            let uses = melds.contains { $0.cards.contains(top) }
            let total = melds.reduce(0) { $0 + $1.value }
            let canLayOff = players[pi].opened && self.melds.contains { analyze($0.cards + [top]) != nil }
            if uses && (players[pi].opened || total >= minOpen) {
                takeDiscard = true
                mustUse = true
            } else if canLayOff && players[pi].hand.count > 2 {
                takeDiscard = true
            }
        }
        let card: Card
        if takeDiscard, let top = discard.popLast() {
            card = top
            addLog("\(players[pi].name) pakt \(card.name) van de aflegstapel.")
        } else {
            guard let top = drawFromStock() else { endRoundNoCards(); return }
            card = top
            addLog("\(players[pi].name) pakt een kaart van de stapel.")
        }
        players[pi].hand.append(card)

        guard await pause(700) else { return }

        // 2. Uitkomen, combinaties leggen, aanleggen, jokers ruilen
        if !players[pi].opened {
            let found = findMelds(in: players[pi].hand)
            let total = found.reduce(0) { $0 + $1.value }
            if total >= minOpen {
                for m in found { placeMeld(pi, m.cards) }
                players[pi].opened = true
                addLog("\(players[pi].name) komt uit met \(total) punten.")
            }
        }
        if players[pi].opened {
            for _ in 0..<30 {
                var changed = false

                swapSearch: for mi in melds.indices {
                    for slot in melds[mi].info.layout where slot.card.isJoker {
                        if let c = players[pi].hand.first(where: { canSwap(melds[mi], slot, with: $0) }) {
                            swapJoker(pi, meld: mi, slot, with: c)
                            addLog("\(players[pi].name) ruilt een joker in.")
                            changed = true
                            break swapSearch
                        }
                    }
                }

                let found = findMelds(in: players[pi].hand)
                if !found.isEmpty {
                    for m in found { placeMeld(pi, m.cards) }
                    addLog("\(players[pi].name) legt \(found.count) combinatie\(found.count > 1 ? "s" : "").")
                    changed = true
                }

                for c in players[pi].hand {
                    guard players[pi].hand.contains(c) else { continue }
                    if c.isJoker && players[pi].hand.count > 1 { continue }
                    if let mi = melds.firstIndex(where: { analyze($0.cards + [c]) != nil }) {
                        addTo(pi, meld: mi, [c])
                        addLog("\(players[pi].name) legt \(c.name) aan.")
                        changed = true
                    }
                }

                if !changed || players[pi].hand.isEmpty { break }
            }
        }
        if mustUse, players[pi].hand.contains(card),
           let m = findMelds(in: players[pi].hand).first(where: { $0.cards.contains(card) }) {
            placeMeld(pi, m.cards)
        }
        if checkOut(pi) { return }

        guard await pause(600) else { return }

        // 3. Afleggen
        let d = chooseDiscard(pi, avoid: card)
        players[pi].hand.removeAll { $0.id == d.id }
        discard.append(d)
        addLog("\(players[pi].name) legt \(d.name) af.")
        if checkOut(pi) { return }
        nextTurn()
    }

    private func chooseDiscard(_ pi: Int, avoid: Card) -> Card {
        let hand = players[pi].hand
        let options = hand.filter { !$0.isJoker && $0.id != avoid.id }
        let pool = options.isEmpty ? hand : options
        var best = pool[0]
        var bestScore = Double.greatestFiniteMagnitude
        for c in pool {
            var use = 0.0
            for o in hand where o.id != c.id && !o.isJoker && !c.isJoker {
                if o.rank == c.rank && o.suit != c.suit { use += 3 }
                if o.suit == c.suit {
                    let d = abs(o.rank - c.rank)
                    if d == 1 { use += 3 } else if d == 2 { use += 1.5 }
                }
            }
            if players[pi].opened && melds.contains(where: { analyze($0.cards + [c]) != nil }) { use += 5 }
            let score = use * 10 - Double(c.penalty)
            if score < bestScore { bestScore = score; best = c }
        }
        return best
    }
}
