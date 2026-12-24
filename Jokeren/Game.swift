import Foundation
import Observation

struct Player: Identifiable, Codable {
    let id: Int
    /// Naam in de huidige taal ("Jij" / "You" voor speler 0), zodat een taalwissel direct zichtbaar is.
    /// Online heeft een tegenstander zijn eigen naam.
    var name: String { displayName ?? L.playerNames[id] }
    var isHuman: Bool
    /// Hoe sterk deze speler speelt als het een computerspeler is.
    var difficulty: Difficulty = .standard
    var hand: [Card] = []
    var opened = false
    var score = 0
    /// Online: de naam van een andere speler (nil voor jezelf en offline).
    var displayName: String?
    /// Online: of de speler verbonden is of dat de computer voor hem speelt (nil offline).
    var onlineStatus: SeatStatus?
}

enum Phase: String, Codable { case draw, play, roundOver }

/// Een joker die deze beurt van tafel is geruild tegen een echte kaart.
struct JokerSwap: Equatable, Codable {
    let meldID: Int
    let jokerID: Int
    let cardID: Int
}

/// Een joker die meerdere kaarten kan voorstellen: de speler kiest welke.
struct JokerChoice: Identifiable {
    enum Target: Equatable {
        /// Een nieuwe combinatie uit de hand.
        case newMeld
        /// Aanleggen bij de combinatie op tafel met dit id.
        case addTo(meldID: Int)
    }
    let id = UUID()
    let target: Target
    /// De gekozen kaarten uit de hand.
    let cardIDs: [Int]
    /// De mogelijke combinaties, één per betekenis van de joker(s).
    let options: [MeldInfo]
}

struct RoundResult: Identifiable, Codable {
    struct Row: Identifiable, Codable {
        let id: Int
        let name: String
        let points: Int
        let total: Int
    }
    var id = UUID()
    let winnerName: String?
    let humanWon: Bool
    let rows: [Row]
    let gameOver: Bool
    let champions: [String]
    /// De speler (jij) heeft als enige de minste strafpunten.
    let humanSoleChampion: Bool
    /// Het spel is uit en jij hebt de minste strafpunten, eventueel samen met anderen.
    var humanWonGame: Bool {
        gameOver && rows.contains { $0.id == 0 && $0.total == rows.map(\.total).min() }
    }
    /// Index van de winnaar van de ronde.
    var winner: Int?
    /// De ronde stopte omdat niemand nog kon uitgaan. Nil bij een andere afloop en in oudere spellen.
    var stuck: Bool?
}

@MainActor
@Observable
final class Game {
    static var names: [String] { L.playerNames }

    /// Vast kenmerk van dit spel in het overzicht (en in de bestandsnaam waaronder het bewaard wordt).
    let id: UUID
    /// Wanneer het spel begon.
    var createdAt = Date()
    /// Wanneer er voor het laatst iets gebeurde (voor de volgorde in het overzicht).
    var updatedAt = Date()
    /// Het spel is uit: de eindstand is bereikt. Een afgelopen spel speel je niet verder.
    var finished = false

    var players: [Player] = []
    var stock: [Card] = []
    var discard: [Card] = []
    var melds: [Meld] = []
    /// Combinaties die je klaarlegt voordat je uitkomt.
    var staged: [[Card]] = []
    /// Hoe elke klaargelegde combinatie ligt (welke kaart elke joker voorstelt), in dezelfde volgorde als `staged`.
    var stagedInfo: [MeldInfo] = []
    /// Een openstaande vraag welke kaart de joker voorstelt.
    var jokerChoice: JokerChoice?
    /// Je wilt afleggen terwijl er genoeg klaarligt om uit te komen: vraag of je niet eerst wilt uitkomen.
    var askOpenFirst = false
    var selected: Set<Int> = []
    var current = 0
    var phase: Phase = .draw
    /// De kaart die je van de aflegstapel pakte en deze beurt moet gebruiken.
    var tookID: Int?
    var newID: Int?
    /// The text above your hand. Voice assistance reads it aloud, including any texts added later.
    var message = "" { didSet { messageCount += 1 } }
    /// How many messages there have been, so a repeated message is noticed too. Not saved.
    private(set) var messageCount = 0
    var warning = false
    var log: [String] = []
    var round = 0
    var minOpen = 30
    /// 0 betekent: één ronde.
    var endScore = 100
    /// Spelregel "Neem joker op hand": een geruilde joker mag je houden.
    /// Staat de regel uit, dan moet de joker aan het eind van de beurt weer op tafel liggen.
    var jokerToHand = true
    /// Spelregel "Zet joker alleen tegen gekozen kleur in": een joker in een set ruil je alleen tegen de kaart
    /// die hij voorstelt. Staat de regel uit, dan mag het met elke kleur die nog in de set ontbreekt.
    var exactSetSwap = false
    /// Spelregel "Losse aflegkaart vrij pakken": zolang er één kaart op de aflegstapel ligt en nog niemand deze ronde
    /// van de stapel pakte, mag je die kaart pakken zonder hem te gebruiken.
    var freeSingleDiscard = false
    /// Of er deze ronde al iemand een kaart van de (gedekte) stapel pakte.
    var stockDrawn = false
    /// De jokers die deze beurt zijn geruild.
    var swaps: [JokerSwap] = []
    var roundResult: RoundResult?
    var started = false
    /// Hetzelfde verloop als `log`, maar als gegevens (de gastheer stuurt dit naar de andere spelers).
    @ObservationIgnored var events: [GameEvent] = []
    /// Online: voert jouw zetten uit bij de gastheer. Offline nil.
    @ObservationIgnored weak var remote: GameRemote?

    @ObservationIgnored private var dealer = 0
    @ObservationIgnored private var meldCounter = 0
    @ObservationIgnored private var aiTask: Task<Void, Never>?
    /// De code waarmee deze ronde na te spelen is; `nil` in een ronde uit een oudere versie van de app en online.
    private(set) var roundCode: RoundCode?
    /// Online staat dit uit. Uit een code volgen alle handen en alle latere rondes, en de seed is zo kort
    /// (30 bits) dat een speler hem met alleen de eigen kaarten kan vinden door alles te proberen.
    @ObservationIgnored var usesRoundCode = true
    /// De seed voor de volgende ronde. Tests zetten een vaste seed, zodat een spel herhaalbaar is.
    @ObservationIgnored var nextSeed = RoundCode.randomSeed()
    /// Toeval bij het schudden. Begint elke ronde opnieuw vanuit `roundCode`.
    @ObservationIgnored private var cardRng = SeededGenerator(seed: UInt64.random(in: .min ... .max))
    /// Toeval in de keuzes van de makkelijke computer, los van het schudden.
    @ObservationIgnored private var computerRng = SeededGenerator(seed: UInt64.random(in: .min ... .max))
    /// Vermenigvuldiger voor de denkpauzes van de computer. 0 = geen pauze (voor tests).
    @ObservationIgnored var aiPauseScale: Double = 1
    /// Wordt aangeroepen als het spel in een rustige toestand is die bewaard kan worden:
    /// aan het begin van elke beurt, na elke actie van jou en aan het eind van een ronde.
    /// Midden in een beurt van de computer wordt nooit bewaard, zodat die beurt na het laden
    /// gewoon opnieuw begint.
    @ObservationIgnored var onSave: ((Game) -> Void)?
    /// Wordt aangeroepen bij elke stap van een computerbeurt, zodat online spelers die ook zien.
    @ObservationIgnored var onStep: (() -> Void)?
    /// While the table is on screen, the computer uses this to wait until the cards of the previous move
    /// have landed and Voice assistance has finished speaking.
    @ObservationIgnored var waitForAnimations: (@MainActor () async -> Void)?
    /// Er is net gedeeld en de tafel heeft dat nog niet laten zien. Wordt niet bewaard: een hervat spel deelt niet opnieuw uit.
    @ObservationIgnored var freshDeal = false

    init(id: UUID = UUID()) {
        self.id = id
    }

    // MARK: - Afgeleide waarden

    var me: Player { players[0] }
    var isMyTurn: Bool { started && current == 0 && phase != .roundOver }
    var canPlay: Bool { isMyTurn && phase == .play }
    var selectedCards: [Card] { players.isEmpty ? [] : players[0].hand.filter { selected.contains($0.id) } }
    var selectionInfo: MeldInfo? { selectedCards.count >= 3 ? analyze(selectedCards) : nil }
    var stagedTotal: Int { stagedInfo.reduce(0) { $0 + $1.value } }
    /// Speler 0 heeft een geruilde joker in de hand die (zonder de regel "Neem joker op hand") nog op tafel moet.
    var swappedJokerPending: Bool { !pendingSwaps(0).isEmpty }
    /// De losse aflegkaart is vrij: wie hem pakt (of deze beurt pakte), hoeft hem niet te gebruiken.
    /// Zolang niemand van de stapel pakt, komt er na elke gepakte aflegkaart precies één kaart terug. Het aantal
    /// kaarten hoeft dus alleen bij het pakken te kloppen; tijdens die beurt is de aflegstapel leeg.
    var discardIsFree: Bool { freeSingleDiscard && !stockDrawn && discard.count <= 1 }
    /// Speler 0 moet de gepakte aflegkaart deze beurt nog gebruiken.
    var tookCardPending: Bool { tookCardPending(0) }
    private func tookCardPending(_ pi: Int) -> Bool { !discardIsFree && holdsTakenCard(pi) }
    /// Speler 0 heeft de gepakte aflegkaart nog niet op tafel en kan hem terugleggen.
    var canPutDiscardBack: Bool { holdsTakenCard(0) }
    private func holdsTakenCard(_ pi: Int) -> Bool {
        guard let t = tookID else { return false }
        return players[pi].hand.contains { $0.id == t } || (pi == 0 && staged.contains { $0.contains { $0.id == t } })
    }

    // MARK: - Spelverloop

    /// `humans` zijn de stoelen die door mensen gespeeld worden: offline alleen jij (stoel 0).
    /// Met een `code` begint het spel met de ronde van die code; het aantal spelers komt dan uit de code.
    func newGame(opponents: Int, minOpen: Int, endScore: Int, difficulty: Difficulty = .standard,
                 jokerToHand: Bool = true, exactSetSwap: Bool = false, freeSingleDiscard: Bool = false,
                 humans: Set<Int> = [0],
                 code: RoundCode? = nil) {
        aiTask?.cancel()
        let opponents = code.map { $0.players - 1 } ?? opponents
        players = (0...opponents).map { Player(id: $0, isHuman: humans.contains($0), difficulty: difficulty) }
        self.minOpen = minOpen
        self.endScore = endScore
        self.jokerToHand = jokerToHand
        self.exactSetSwap = exactSetSwap
        self.freeSingleDiscard = freeSingleDiscard
        nextSeed = code?.seed ?? RoundCode.randomSeed()
        // `newRound` schuift de deler één plaats op, en de speler na de deler begint.
        let starter = code?.starter ?? Int.random(in: 0...opponents)
        dealer = (starter - 2 + 2 * players.count) % players.count
        round = 0
        log = []
        events = []
        finished = false
        createdAt = Date()
        started = true
        newRound()
    }

    func newRound() {
        if let remote {
            roundResult = nil
            remote.send(.ready)
            return
        }
        aiTask?.cancel()
        round += 1
        dealer = (dealer + 1) % players.count
        current = (dealer + 1) % players.count
        if usesRoundCode {
            let code = RoundCode(seed: nextSeed, players: players.count, starter: current)
            roundCode = code
            nextSeed = code.nextSeed
            cardRng = code.cardGenerator
            computerRng = code.computerGenerator
        } else {
            roundCode = nil
            cardRng = SeededGenerator(seed: UInt64.random(in: .min ... .max))
            computerRng = SeededGenerator(seed: UInt64.random(in: .min ... .max))
        }
        var deck = makeDeck(using: &cardRng)
        melds = []
        staged = []
        stagedInfo = []
        jokerChoice = nil
        askOpenFirst = false
        tookID = nil
        newID = nil
        swaps = []
        selected = []
        roundResult = nil
        for i in players.indices {
            players[i].hand = Array(deck.prefix(13))
            deck.removeFirst(13)
            players[i].opened = false
        }
        discard = [deck.removeLast()]
        stockDrawn = false
        stock = deck
        sortHand(bySuit: true)
        freshDeal = true
        addLog(GameEvent(.roundStarts, current, round: round))
        startTurn()
    }

    private func startTurn() {
        phase = .draw
        tookID = nil
        swaps = []
        if isStuck { endRoundStuck(); return }
        let player = players[current]
        if player.isHuman {
            aiTask = nil
            say(drawMessage)
            save()
        } else {
            save()
            let index = current
            aiTask = Task { await self.aiTurn(index) }
        }
    }

    /// Bewaart het spel (via `onSave`) als het in een rustige toestand is.
    private func save() {
        updatedAt = Date()
        onSave?(self)
    }

    /// Het spel staat stil tot jij iets doet: het is jouw beurt of de ronde is voorbij.
    /// Alleen dan is de huidige toestand veilig te bewaren.
    var isStable: Bool { !started || current == 0 || phase == .roundOver }

    /// Bewaart het spel als dat veilig kan, bijvoorbeeld als de app naar de achtergrond gaat.
    func saveIfStable() {
        guard isStable else { return }
        onSave?(self)
    }

    /// Stopt een lopende beurt van de computer (als het spel uit het overzicht verdwijnt).
    func stop() {
        aiTask?.cancel()
        aiTask = nil
    }

    /// Na het laden: is de computer aan de beurt, dan begint die zijn beurt (opnieuw).
    func resume() {
        guard started, !finished, phase != .roundOver, aiTask == nil,
              players.indices.contains(current) else { return }
        // Een spel uit een oudere versie kan al vastzitten.
        if phase == .draw, isStuck { endRoundStuck(); return }
        guard !players[current].isHuman else { return }
        let index = current
        aiTask = Task { await self.aiTurn(index) }
    }

    private func nextTurn() {
        current = (current + 1) % players.count
        startTurn()
    }

    private func drawFromStock() -> Card? {
        stockDrawn = true
        if stock.isEmpty {
            guard let top = discard.popLast() else { return nil }
            stock = cardRng.shuffled(discard)
            discard = [top]
            if !stock.isEmpty { addLog(GameEvent(.reshuffled)) }
        }
        return stock.popLast()
    }

    func addLog(_ event: GameEvent) {
        log.insert(event.text(you: 0) { players[$0].name }, at: 0)
        if log.count > 80 { log.removeLast() }
        events.insert(event, at: 0)
        if events.count > 80 { events.removeLast() }
    }

    /// De melding aan het begin van een beurt.
    private var drawMessage: String {
        if discardIsFree, !discard.isEmpty { return L.drawFreeDiscard }
        return players[current].opened ? L.drawEitherPile : L.drawToOpen(minOpen)
    }

    private func say(_ text: String, warn: Bool = false) {
        message = text
        warning = warn
    }

    @discardableResult
    private func placeMeld(_ pi: Int, _ cards: [Card], as chosen: MeldInfo? = nil) -> Bool {
        guard let info = chosen ?? analyze(cards) else { return false }
        let ids = Set(cards.map(\.id))
        players[pi].hand.removeAll { ids.contains($0.id) }
        melds.append(Meld(id: meldCounter, ownerID: pi, cards: cards, info: info))
        meldCounter += 1
        return true
    }

    private func addTo(_ pi: Int, meld mi: Int, _ cards: [Card], as chosen: MeldInfo? = nil) {
        melds[mi].cards += cards
        if let info = chosen ?? analyze(melds[mi].cards, keeping: melds[mi].info) { melds[mi].info = info }
        let ids = Set(cards.map(\.id))
        players[pi].hand.removeAll { ids.contains($0.id) }
    }

    func canSwap(_ meld: Meld, _ slot: Slot, with card: Card) -> Bool {
        guard !card.isJoker, slot.card.isJoker else { return false }
        if meld.info.type == .set {
            guard card.rank == slot.rank, !exactSetSwap || card.suit == slot.suit,
                  !meld.cards.contains(where: { !$0.isJoker && $0.suit == card.suit }) else { return false }
        } else {
            guard card.suit == slot.suit, card.rank == (slot.rank == 14 ? 1 : slot.rank) else { return false }
        }
        return analyze(meld.cards.map { $0.id == slot.card.id ? card : $0 }) != nil
    }

    private func swapJoker(_ pi: Int, meld mi: Int, _ slot: Slot, with card: Card) {
        melds[mi].cards = melds[mi].cards.map { $0.id == slot.card.id ? card : $0 }
        // De echte kaart neemt precies de plek van de joker in; de andere jokers blijven wat ze waren.
        let layout = melds[mi].info.layout.map { $0.card.id == slot.card.id ? Slot(card: card, rank: $0.rank, suit: $0.suit) : $0 }
        melds[mi].info = MeldInfo(type: melds[mi].info.type, layout: layout, value: melds[mi].info.value)
        players[pi].hand.removeAll { $0.id == card.id }
        players[pi].hand.append(slot.card)
        swaps.append(JokerSwap(meldID: melds[mi].id, jokerID: slot.card.id, cardID: card.id))
    }

    /// Geruilde jokers die nog in de hand van speler `pi` zitten terwijl ze terug op tafel moeten.
    private func pendingSwaps(_ pi: Int) -> [JokerSwap] {
        guard !jokerToHand, players.indices.contains(pi) else { return [] }
        return swaps.filter { swap in players[pi].hand.contains { $0.id == swap.jokerID } }
    }

    /// Draait een ruil terug: de joker gaat weer in de combinatie, de echte kaart terug in de hand.
    private func reverseSwap(_ pi: Int, _ swap: JokerSwap) {
        guard let mi = melds.firstIndex(where: { $0.id == swap.meldID }),
              let card = melds[mi].cards.first(where: { $0.id == swap.cardID }),
              let joker = players[pi].hand.first(where: { $0.id == swap.jokerID }) else { return }
        let restored = melds[mi].cards.map { $0.id == card.id ? joker : $0 }
        let old = melds[mi].info
        let layout = old.layout.map { $0.card.id == card.id ? Slot(card: joker, rank: $0.rank, suit: $0.suit) : $0 }
        melds[mi].cards = restored
        melds[mi].info = MeldInfo(type: old.type, layout: layout, value: old.value)
        players[pi].hand.removeAll { $0.id == joker.id }
        players[pi].hand.append(card)
        swaps.removeAll { $0 == swap }
    }

    /// Eindigt de ronde als de speler geen kaarten meer heeft.
    private func checkOut(_ pi: Int) -> Bool {
        guard players[pi].hand.isEmpty, !(players[pi].isHuman && !staged.isEmpty) else { return false }
        endRound(winner: pi)
        return true
    }

    /// Beide stapels zijn op: de ronde stopt zonder winnaar.
    private func endRoundNoCards() {
        addLog(GameEvent(.outOfCards))
        endRound(winner: nil)
    }

    /// Niemand kan ooit nog uitgaan (te beoordelen tussen twee beurten).
    ///
    /// Aan het eind van een beurt is een hand nooit groter dan aan het begin: pakken en afleggen heffen elkaar op
    /// en een joker ruilen is één om één. Heeft iedereen nog één kaart, dan heeft een speler er in zijn beurt dus
    /// hooguit twee. Een nieuwe combinatie vraagt er drie, dus uitgaan kan alleen nog door een kaart aan te leggen.
    /// Dat houdt op als geen enkele kaart die nog in handen kan komen op tafel past. Twee kaarten tegelijk
    /// aanleggen helpt niet: past een paar, dan past ook één van beide los.
    var isStuck: Bool {
        guard players.count > 1, players.allSatisfy({ $0.hand.count == 1 }) else { return false }
        var reachable = players.flatMap(\.hand) + stock + discard
        // Een joker op tafel komt alleen vrij door hem te ruilen. Ruilen maakt nooit een andere ruil of een
        // nieuwe plek om aan te leggen mogelijk, dus één keer kijken is genoeg.
        for meld in melds {
            for slot in meld.info.layout where slot.card.isJoker && reachable.contains(where: { canSwap(meld, slot, with: $0) }) {
                reachable.append(slot.card)
            }
        }
        return !melds.contains { meld in reachable.contains { analyze(meld.cards + [$0]) != nil } }
    }

    /// Niemand kan nog uitgaan: de ronde stopt zonder winnaar en ieders laatste kaart telt als strafpunten.
    private func endRoundStuck() {
        say("")
        addLog(GameEvent(.stuck))
        endRound(winner: nil, stuck: true)
    }

    private func endRound(winner: Int?, stuck: Bool = false) {
        phase = .roundOver
        selected = []
        var rows: [RoundResult.Row] = []
        for i in players.indices {
            let points = i == winner ? 0 : players[i].hand.reduce(0) { $0 + $1.penalty }
            players[i].score += points
            rows.append(.init(id: i, name: players[i].name, points: points, total: players[i].score))
        }
        if let winner {
            addLog(GameEvent(.wentOutAndWon, winner, round: round))
        }
        let over = endScore == 0 || players.contains { $0.score >= endScore }
        finished = over
        let lowest = players.map(\.score).min() ?? 0
        roundResult = RoundResult(
            winnerName: winner.map { players[$0].name },
            humanWon: winner == 0,
            rows: rows,
            gameOver: over,
            champions: over ? players.filter { $0.score == lowest }.map(\.name) : [],
            humanSoleChampion: over && players.filter { $0.score == lowest }.map(\.id) == [0],
            winner: winner,
            stuck: stuck ? true : nil
        )
        save()
    }

    // MARK: - Zetten, voor elke stoel

    /// Een gecontroleerde zet: alles wat nodig is om hem uit te voeren.
    private enum Plan {
        case draw(fromDiscard: Bool)
        case undoTake(Card)
        case open([(cards: [Card], info: MeldInfo)])
        case meld([Card], MeldInfo)
        case layOff(Int, [Card], MeldInfo)
        case swap(Int, Slot, Card)
        case undoSwaps([JokerSwap])
        case discard(Card)
    }

    /// Voert een zet van stoel `pi` uit (de gastheer van een online spel). Een zet die niet mag, geeft een
    /// `MoveError` en verandert niets.
    func perform(_ move: GameMove, by pi: Int) throws {
        carryOut(try check(move, by: pi), by: pi)
        // Na afleggen begint een nieuwe beurt, die zelf al bewaart; een ronde die uit is ook.
        if case .discard = move { return }
        if phase != .roundOver { save() }
    }

    /// Controleert een zet van stoel `pi` volgens de spelregels, zonder iets te veranderen.
    private func check(_ move: GameMove, by pi: Int) throws -> Plan {
        guard started, phase != .roundOver else { throw MoveError.roundOver }
        guard players.indices.contains(pi), pi == current else { throw MoveError.notYourTurn }
        if case .draw(let fromDiscard) = move {
            guard phase == .draw else { throw MoveError.alreadyDrew }
            if fromDiscard, discard.isEmpty { throw MoveError.discardEmpty }
            return .draw(fromDiscard: fromDiscard)
        }
        guard phase == .play else { throw MoveError.drawFirst }

        func inHand(_ ids: [Int]) throws -> [Card] {
            guard Set(ids).count == ids.count else { throw MoveError.unknownCard }
            return try ids.map { id in
                guard let card = players[pi].hand.first(where: { $0.id == id }) else { throw MoveError.unknownCard }
                return card
            }
        }
        func newMeld(_ plan: MeldPlan) throws -> (cards: [Card], info: MeldInfo) {
            let cards = try inHand(plan.cards)
            guard let info = chooseOption(analyzeAll(cards), jokers: plan.jokers) else { throw MoveError.invalidMeld }
            return (cards, info)
        }
        func meldIndex(_ id: Int) throws -> Int {
            guard players[pi].opened else { throw MoveError.mustOpenFirst }
            guard let mi = melds.firstIndex(where: { $0.id == id }) else { throw MoveError.unknownMeld }
            return mi
        }

        switch move {
        case .draw, .ready:
            throw MoveError.notRoundOver
        case .undoTake:
            guard let card = players[pi].hand.first(where: { $0.id == tookID }) else { throw MoveError.nothingToUndo }
            return .undoTake(card)
        case .open(let plans):
            guard !players[pi].opened else { throw MoveError.alreadyOpened }
            _ = try inHand(plans.flatMap(\.cards)) // elke kaart hooguit één keer
            let new = try plans.map(newMeld)
            guard !new.isEmpty, new.reduce(0, { $0 + $1.info.value }) >= minOpen else { throw MoveError.needPointsToOpen }
            return .open(new)
        case .meld(let plan):
            guard players[pi].opened else { throw MoveError.mustOpenFirst }
            let new = try newMeld(plan)
            return .meld(new.cards, new.info)
        case .layOff(let id, let plan):
            let mi = try meldIndex(id)
            let cards = try inHand(plan.cards)
            guard !cards.isEmpty else { throw MoveError.selectCardsFirst }
            let all = analyzeAll(melds[mi].cards + cards)
            let kept = keptOptions(all, previous: melds[mi].info)
            guard let info = chooseOption(kept.isEmpty ? all : kept, jokers: plan.jokers) else { throw MoveError.doesNotFit }
            return .layOff(mi, cards, info)
        case .swap(let id, let jokerID, let cardID):
            let mi = try meldIndex(id)
            let card = try inHand([cardID])[0]
            guard let slot = melds[mi].info.layout.first(where: { $0.card.id == jokerID }),
                  canSwap(melds[mi], slot, with: card) else { throw MoveError.cannotSwap }
            return .swap(mi, slot, card)
        case .undoSwaps:
            let pending = pendingSwaps(pi)
            guard !pending.isEmpty else { throw MoveError.nothingToUndo }
            return .undoSwaps(pending)
        case .discard(let id):
            let card = try inHand([id])[0]
            if tookCardPending(pi) { throw MoveError.mustUseTakenCard }
            // Een vrij gepakte aflegkaart leg je niet meteen weer af, tenzij je niets anders meer hebt.
            let held = players[pi].hand.count + (pi == 0 ? staged.reduce(0) { $0 + $1.count } : 0)
            if id == tookID, held > 1 { throw MoveError.mustDiscardOther }
            if !pendingSwaps(pi).isEmpty { throw MoveError.mustPlaceSwappedJoker }
            return .discard(card)
        }
    }

    private func carryOut(_ plan: Plan, by pi: Int) {
        switch plan {
        case .draw(let fromDiscard):
            guard let card = fromDiscard ? discard.popLast() : drawFromStock() else { endRoundNoCards(); return }
            if fromDiscard { tookID = card.id }
            addLog(fromDiscard ? GameEvent(.tookFromDiscard, pi, card: card) : GameEvent(.drewFromStock, pi))
            players[pi].hand.append(card)
            newID = card.id
            phase = .play
        case .undoTake(let card):
            players[pi].hand.removeAll { $0.id == card.id }
            discard.append(card)
            tookID = nil
            phase = .draw
            addLog(GameEvent(.putBack, pi))
        case .open(let new):
            for meld in new { placeMeld(pi, meld.cards, as: meld.info) }
            players[pi].opened = true
            addLog(GameEvent(.wentDown, pi, total: new.reduce(0) { $0 + $1.info.value }))
            _ = checkOut(pi)
        case .meld(let cards, let info):
            placeMeld(pi, cards, as: info)
            addLog(GameEvent(.laidMeld, pi, type: info.type, value: info.value))
            _ = checkOut(pi)
        case .layOff(let mi, let cards, let info):
            addTo(pi, meld: mi, cards, as: info)
            addLog(GameEvent(.addedCards, pi, cards: cards))
            _ = checkOut(pi)
        case .swap(let mi, let slot, let card):
            swapJoker(pi, meld: mi, slot, with: card)
            addLog(GameEvent(.swappedJoker, pi))
        case .undoSwaps(let pending):
            for swap in pending.reversed() { reverseSwap(pi, swap) }
            addLog(GameEvent(.putJokerBack, pi))
        case .discard(let card):
            players[pi].hand.removeAll { $0.id == card.id }
            discard.append(card)
            addLog(GameEvent(.discarded, pi, card: card))
            if checkOut(pi) { return }
            nextTurn()
        }
    }

    // MARK: - Jouw acties

    /// Na een taalwissel: zet de melding onder je naam opnieuw, in de nieuwe taal.
    func refreshMessage() {
        guard started, !players.isEmpty else { return }
        guard isMyTurn else { message = ""; warning = false; return }
        if phase == .draw {
            say(drawMessage)
        } else {
            say(players[0].opened ? L.playOrDiscard : L.stageOrDiscard)
        }
    }

    func toggle(_ card: Card) {
        guard started, phase != .roundOver else { return }
        if selected.contains(card.id) { selected.remove(card.id) } else { selected.insert(card.id) }
    }

    /// Speelt een zet van jou: hier, of online bij de gastheer. Mag de zet niet, dan staat onder je naam waarom.
    private func play(_ move: GameMove) -> Bool {
        do {
            let checked = try check(move, by: 0)
            if let remote { remote.send(move) } else { carryOut(checked, by: 0) }
            return true
        } catch {
            warn(error)
            return false
        }
    }

    private func warn(_ error: Error) {
        guard let error = error as? MoveError else { return }
        say(L.moveError(error, minOpen: minOpen), warn: true)
    }

    func humanDraw(fromDiscard: Bool) {
        guard isMyTurn, phase == .draw, !(fromDiscard && discard.isEmpty) else { return }
        guard play(.draw(fromDiscard: fromDiscard)), remote == nil, phase == .play else { return }
        say(tookCardPending ? L.useTakenCard : players[0].opened ? L.playOrDiscard : L.stageOrDiscard)
        selected = []
        save()
    }

    func humanMeld() {
        guard canPlay else { return }
        let cards = selectedCards
        let options = analyzeAll(cards)
        guard let first = options.first else {
            say(L.invalidMeld, warn: true)
            return
        }
        if options.count > 1 {
            jokerChoice = JokerChoice(target: .newMeld, cardIDs: cards.map(\.id), options: options)
            return
        }
        layMeld(cards, as: first)
    }

    /// Legt de kaarten als combinatie, met de jokers zoals in `info`.
    private func layMeld(_ cards: [Card], as info: MeldInfo) {
        if players[0].opened {
            guard play(.meld(MeldPlan(cards, as: info))) else { return }
            selected = []
            if phase == .roundOver { return }
            say(L.laidDown)
        } else {
            let ids = Set(cards.map(\.id))
            players[0].hand.removeAll { ids.contains($0.id) }
            staged.append(cards)
            stagedInfo.append(info)
            selected = []
            let total = stagedTotal
            say(total >= minOpen ? L.stagedEnough(total) : L.stagedProgress(total, minOpen))
        }
        save()
    }

    func humanOpen() {
        guard canPlay, !players[0].opened else { return }
        let total = stagedTotal
        guard !staged.isEmpty, total >= minOpen else {
            say(L.needPointsToOpen(minOpen), warn: true)
            return
        }
        let plans = zip(staged, stagedInfo).map { MeldPlan($0, as: $1) }
        let ids = Set(staged.flatMap { $0 }.map(\.id))
        for cards in staged { players[0].hand.append(contentsOf: cards) }
        staged = []
        stagedInfo = []
        say(L.openedMessage)
        guard play(.open(plans)) else { return }
        // Online: haal de kaarten alvast uit je hand, tot de gastheer de nieuwe toestand stuurt.
        if remote != nil { players[0].hand.removeAll { ids.contains($0.id) } }
        if phase != .roundOver { save() }
    }

    func unstage() {
        for cards in staged { players[0].hand.append(contentsOf: cards) }
        staged = []
        stagedInfo = []
        say(L.cardsTakenBack)
    }

    /// Legt de gekozen kaart af. Ligt er genoeg klaar om uit te komen, dan volgt eerst een vraag (`askOpenFirst`);
    /// met `withoutOpening` heb je die al beantwoord.
    func humanDiscard(withoutOpening: Bool = false) {
        guard canPlay else { return }
        let cards = selectedCards
        guard cards.count == 1, let card = cards.first else {
            say(L.selectOneToDiscard, warn: true)
            return
        }
        if !withoutOpening, !players[0].opened, !staged.isEmpty, stagedTotal >= minOpen {
            askOpenFirst = true
            return
        }
        do { _ = try check(.discard(card.id), by: 0) } catch { return warn(error) }
        let notOpened = !staged.isEmpty
        if notOpened { unstage() }
        selected = []
        say(notOpened ? L.discardedWithoutOpening : "", warn: notOpened)
        _ = play(.discard(card.id))
    }

    func undoTake() {
        guard canPlay, let t = tookID else { return }
        if staged.contains(where: { $0.contains { $0.id == t } }) { unstage() }
        guard players[0].hand.contains(where: { $0.id == t }), play(.undoTake) else { return }
        selected = []
        say(L.drawACard)
        save()
    }

    /// Zonder de regel "Neem joker op hand": leg de geruilde jokers terug en neem de echte kaarten weer op hand.
    func undoSwaps() {
        guard canPlay, swappedJokerPending, play(.undoSwaps) else { return }
        selected = []
        say(L.playOrDiscard)
        save()
    }

    /// De gekozen handkaarten kunnen nu samen bij deze combinatie op tafel.
    func selectionFits(_ meld: Meld) -> Bool {
        let cards = selectedCards
        guard canPlay, me.opened, !cards.isEmpty else { return false }
        return analyze(meld.cards + cards) != nil
    }

    /// De jokers in deze combinatie die je nu tegen de gekozen handkaart kunt ruilen.
    func swappableJokers(in meld: Meld) -> Set<Int> {
        let cards = selectedCards
        guard canPlay, me.opened, cards.count == 1 else { return [] }
        return Set(meld.info.layout.filter { canSwap(meld, $0, with: cards[0]) }.map(\.card.id))
    }

    /// Tik op een combinatie op tafel: aanleggen, of een joker ruilen als je op de joker tikt.
    func tapMeld(_ meldID: Int, slot: Slot?) {
        guard canPlay, let mi = melds.firstIndex(where: { $0.id == meldID }) else { return }
        guard players[0].opened else {
            say(L.mustOpenFirst(minOpen), warn: true)
            return
        }
        let cards = selectedCards
        guard !cards.isEmpty else {
            say(L.selectCardsFirst, warn: true)
            return
        }
        if let slot, slot.card.isJoker, cards.count == 1, canSwap(melds[mi], slot, with: cards[0]) {
            guard play(.swap(meld: meldID, joker: slot.card.id, card: cards[0].id)) else { return }
            selected = [slot.card.id]
            say(jokerToHand ? L.jokerSwapped : L.jokerSwappedMustPlace)
            save()
            return
        }
        let all = analyzeAll(melds[mi].cards + cards)
        guard !all.isEmpty else {
            say(L.doesNotFit, warn: true)
            return
        }
        // Jokers die al op tafel lagen, houden zo mogelijk hun betekenis. Kan dat niet (je legt de echte
        // kaart aan die de joker voorstelde), dan schuift de joker op en tellen alle mogelijkheden mee.
        // Blijft er meer dan één over, dan kies je welke kaart de joker voorstelt.
        let kept = keptOptions(all, previous: melds[mi].info)
        let options = kept.isEmpty ? all : kept
        if options.count > 1 {
            jokerChoice = JokerChoice(target: .addTo(meldID: meldID), cardIDs: cards.map(\.id), options: options)
            return
        }
        layOff(cards, onMeld: mi, as: options[0])
    }

    /// Legt kaarten aan bij combinatie `mi` (met de jokers zoals in `info`).
    private func layOff(_ cards: [Card], onMeld mi: Int, as info: MeldInfo) {
        guard play(.layOff(meld: melds[mi].id, MeldPlan(cards, as: info))) else { return }
        selected = []
        if phase == .roundOver { return }
        say(L.addedToTable)
        save()
    }

    /// De speler heeft gekozen welke kaart de joker voorstelt: leg de combinatie of leg aan.
    func resolveJokerChoice(_ choice: JokerChoice, with info: MeldInfo) {
        jokerChoice = nil
        guard canPlay else { return }
        let hand = players[0].hand
        let cards = choice.cardIDs.compactMap { id in hand.first { $0.id == id } }
        guard cards.count == choice.cardIDs.count else { return }
        switch choice.target {
        case .newMeld:
            layMeld(cards, as: info)
        case .addTo(let meldID):
            guard let mi = melds.firstIndex(where: { $0.id == meldID }),
                  Set(info.layout.map(\.card.id)) == Set((melds[mi].cards + cards).map(\.id)) else { return }
            layOff(cards, onMeld: mi, as: info)
        }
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
        onStep?()
        if aiPauseScale > 0 {
            try? await Task.sleep(nanoseconds: UInt64(Double(ms) * aiPauseScale * 1_000_000))
            await waitForAnimations?()
        } else {
            await Task.yield()
        }
        return !Task.isCancelled && phase != .roundOver
    }

    /// Een volledige beurt van computerspeler `pi`. Intern zichtbaar voor de tests.
    func aiTurn(_ pi: Int) async {
        guard await pause(700) else { return }
        let level = players[pi].difficulty
        // Neemt de computer het online midden in een beurt over, dan gaat een ongebruikte aflegkaart eerst terug.
        if phase == .play, tookCardPending(pi), let took = players[pi].hand.first(where: { $0.id == tookID }) {
            carryOut(.undoTake(took), by: pi)
        }

        // 1. Trekken
        var mustUse = false
        var takeDiscard = false
        if phase == .draw, level != .easy, let top = discard.last, discardIsFree, freeCardHelps(pi, top) {
            takeDiscard = true
        } else if phase == .draw, level != .easy, let top = discard.last, !top.isJoker {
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
        if phase == .play, let last = players[pi].hand.first(where: { $0.id == tookID }) ?? players[pi].hand.last {
            card = last // er was deze beurt al gepakt
        } else {
            if takeDiscard, let top = discard.popLast() {
                card = top
                addLog(GameEvent(.tookFromDiscard, pi, card: card))
            } else {
                guard let top = drawFromStock() else { endRoundNoCards(); return }
                card = top
                addLog(GameEvent(.drewFromStock, pi))
            }
            players[pi].hand.append(card)
            phase = .play
        }

        guard await pause(700) else { return }

        // 2. Uitkomen, combinaties leggen, aanleggen, jokers ruilen
        if !players[pi].opened {
            // De moeilijke computer zoekt de beste verdeling van zijn hand, zodat hij eerder uitkomt.
            let found = level == .hard ? bestMelds(in: players[pi].hand) : findMelds(in: players[pi].hand)
            let total = found.reduce(0) { $0 + $1.value }
            if total >= minOpen {
                for m in found { placeMeld(pi, m.cards) }
                players[pi].opened = true
                addLog(GameEvent(.wentDown, pi, total: total))
            }
        }
        if players[pi].opened {
            // De makkelijke computer kijkt maar één keer rond en ruilt geen jokers.
            for _ in 0..<(level == .easy ? 1 : 30) {
                var changed = false

                swapSearch: for mi in melds.indices where level != .easy {
                    for slot in melds[mi].info.layout where slot.card.isJoker {
                        if let c = players[pi].hand.first(where: { canSwap(melds[mi], slot, with: $0) }) {
                            swapJoker(pi, meld: mi, slot, with: c)
                            addLog(GameEvent(.swappedJoker, pi))
                            changed = true
                            break swapSearch
                        }
                    }
                }

                let found = findMelds(in: players[pi].hand)
                if !found.isEmpty {
                    for m in found { placeMeld(pi, m.cards) }
                    addLog(GameEvent(.laidMelds, pi, count: found.count))
                    changed = true
                }

                var laidOff = 0
                for c in players[pi].hand {
                    if level == .easy && laidOff >= 1 { break }
                    guard players[pi].hand.contains(c) else { continue }
                    // Een joker bewaart de computer, behalve met nog twee kaarten: aanleggen, de andere afleggen en uit.
                    if c.isJoker && players[pi].hand.count > 2 { continue }
                    if let mi = melds.firstIndex(where: { analyze($0.cards + [c]) != nil }) {
                        addTo(pi, meld: mi, [c])
                        addLog(GameEvent(.addedCards, pi, cards: [c]))
                        laidOff += 1
                        changed = true
                    }
                }

                if !changed || players[pi].hand.isEmpty { break }
            }
        }
        // Zonder de regel "Neem joker op hand" moet een geruilde joker terug op tafel;
        // past hij nergens, dan draait de computer de ruil terug.
        for swap in pendingSwaps(pi) {
            guard let joker = players[pi].hand.first(where: { $0.id == swap.jokerID }) else { continue }
            if let mi = melds.firstIndex(where: { analyze($0.cards + [joker]) != nil }) {
                addTo(pi, meld: mi, [joker])
                addLog(GameEvent(.addedCards, pi, cards: [joker]))
            } else {
                reverseSwap(pi, swap)
                addLog(GameEvent(.putJokerBack, pi))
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
        addLog(GameEvent(.discarded, pi, card: d))
        if checkOut(pi) { return }
        nextTurn()
    }

    /// Of een vrije aflegkaart (die niet meteen gebruikt hoeft te worden) de hand van de computer beter maakt:
    /// een joker, of een kaart waarmee er meer punten aan combinaties in de hand zitten.
    private func freeCardHelps(_ pi: Int, _ card: Card) -> Bool {
        if card.isJoker { return true }
        func value(_ hand: [Card]) -> Int { findMelds(in: hand).reduce(0) { $0 + $1.value } }
        return value(players[pi].hand + [card]) > value(players[pi].hand)
    }

    private func chooseDiscard(_ pi: Int, avoid: Card) -> Card {
        let hand = players[pi].hand
        let options = hand.filter { !$0.isJoker && $0.id != avoid.id }
        let pool = options.isEmpty ? hand : options
        let level = players[pi].difficulty
        if level == .easy { return pool[computerRng.index(below: pool.count)] }
        let opponents = players.indices.filter { $0 != pi }
        let almostOut = opponents.contains { players[$0].hand.count <= 5 }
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
            let fitsTable = melds.contains(where: { analyze($0.cards + [c]) != nil })
            if players[pi].opened && fitsTable { use += 5 }
            // De moeilijke computer gooit eerst de dure kaarten weg als een tegenstander bijna uit is.
            let penaltyWeight = level == .hard && almostOut ? 4.0 : 1.0
            let score = use * 10 - Double(c.penalty) * penaltyWeight
            if score < bestScore { bestScore = score; best = c }
        }
        return best
    }
}

// MARK: - Bewaren en laden

extension Game {
    /// Alles wat nodig is om een spel te bewaren en later verder te spelen.
    /// Een openstaande jokerkeuze en je selectie horen er niet bij: die kies je na het laden opnieuw.
    struct Snapshot: Codable {
        /// Versie van het formaat, voor als er later velden bijkomen.
        var version = 1
        var id: UUID
        var createdAt: Date
        var updatedAt: Date
        var finished: Bool
        var players: [Player]
        var stock: [Card]
        var discard: [Card]
        var melds: [Meld]
        var staged: [[Card]]
        var stagedInfo: [MeldInfo]
        var current: Int
        var phase: Phase
        var tookID: Int?
        var newID: Int?
        var message: String
        var warning: Bool
        var log: [String]
        var round: Int
        var minOpen: Int
        var endScore: Int
        var jokerToHand: Bool
        var exactSetSwap: Bool
        var swaps: [JokerSwap]
        var roundResult: RoundResult?
        var started: Bool
        var dealer: Int
        var meldCounter: Int
        // Deze ontbreken in spellen uit een oudere versie.
        var roundCode: RoundCode?
        var cardRng: SeededGenerator?
        var computerRng: SeededGenerator?
        var freeSingleDiscard: Bool?
        var stockDrawn: Bool?
    }

    var snapshot: Snapshot {
        Snapshot(id: id, createdAt: createdAt, updatedAt: updatedAt, finished: finished, players: players,
                 stock: stock, discard: discard, melds: melds, staged: staged, stagedInfo: stagedInfo,
                 current: current, phase: phase, tookID: tookID, newID: newID, message: message,
                 warning: warning, log: log, round: round, minOpen: minOpen, endScore: endScore,
                 jokerToHand: jokerToHand, exactSetSwap: exactSetSwap, swaps: swaps,
                 roundResult: roundResult, started: started, dealer: dealer, meldCounter: meldCounter,
                 roundCode: roundCode, cardRng: cardRng, computerRng: computerRng,
                 freeSingleDiscard: freeSingleDiscard, stockDrawn: stockDrawn)
    }

    /// Een spel zoals het bewaard was. Roep daarna `resume()` aan om de computer verder te laten spelen.
    convenience init(snapshot s: Snapshot) {
        self.init(id: s.id)
        createdAt = s.createdAt
        updatedAt = s.updatedAt
        finished = s.finished
        players = s.players
        stock = s.stock
        discard = s.discard
        melds = s.melds
        staged = s.staged
        stagedInfo = s.stagedInfo
        current = s.current
        phase = s.phase
        tookID = s.tookID
        newID = s.newID
        message = s.message
        warning = s.warning
        log = s.log
        round = s.round
        minOpen = s.minOpen
        endScore = s.endScore
        jokerToHand = s.jokerToHand
        exactSetSwap = s.exactSetSwap
        swaps = s.swaps
        roundResult = s.roundResult
        started = s.started
        dealer = s.dealer
        meldCounter = s.meldCounter
        roundCode = s.roundCode
        if let code = s.roundCode { nextSeed = code.nextSeed }
        if let rng = s.cardRng { cardRng = rng }
        if let rng = s.computerRng { computerRng = rng }
        freeSingleDiscard = s.freeSingleDiscard ?? false
        stockDrawn = s.stockDrawn ?? false
    }
}
