import Foundation

// Zetten en gebeurtenissen als gegevens. `Game` voert een zet uit voor elke stoel; bij online spelen
// gaan dezelfde zetten en gebeurtenissen als JSON over de lijn (zelfde vorm als het server-prototype).

/// De kaart die één bepaalde joker voorstelt.
struct JokerSpec: Codable, Equatable {
    let id: Int
    let rank: Int
    let suit: Suit
}

/// Kaarten uit de hand als combinatie, met wat de jokers voorstellen.
struct MeldPlan: Codable, Equatable {
    var cards: [Int]
    var jokers: [JokerSpec]?

    init(_ cards: [Card], as info: MeldInfo) {
        self.cards = cards.map(\.id)
        jokers = info.jokerSpecs
    }
}

extension MeldInfo {
    var jokerSpecs: [JokerSpec] {
        layout.filter(\.card.isJoker).map { JokerSpec(id: $0.card.id, rank: $0.rank, suit: $0.suit) }
    }
}

/// Eén zet van een speler.
enum GameMove: Equatable {
    case draw(fromDiscard: Bool)
    case undoTake
    /// Uitkomen met alle klaargelegde combinaties tegelijk.
    case open([MeldPlan])
    case meld(MeldPlan)
    case layOff(meld: Int, MeldPlan)
    case swap(meld: Int, joker: Int, card: Int)
    case undoSwaps
    case discard(Int)
    /// Klaar voor de volgende ronde (alleen online).
    case ready
}

/// Waarom een zet niet mag. De ruwe waarde gaat online over de lijn.
enum MoveError: String, Error {
    case roundOver, notYourTurn, alreadyDrew, drawFirst, discardEmpty, unknownCard, unknownMeld
    case alreadyOpened, needPointsToOpen, mustOpenFirst, invalidMeld, doesNotFit, selectCardsFirst
    case cannotSwap, nothingToUndo, mustUseTakenCard, mustDiscardOther, mustPlaceSwappedJoker, notRoundOver
    // Alleen online
    case computerPlaying, paused, gameStarted, version
}

/// Kiest de mogelijkheid waarin de jokers voorstellen wat de speler opgaf.
/// Zonder opgave telt de mogelijkheid met de meeste punten.
func chooseOption(_ options: [MeldInfo], jokers: [JokerSpec]?) -> MeldInfo? {
    guard let jokers, !jokers.isEmpty else { return options.max { $0.value < $1.value } }
    let wanted = jokers.map { JokerMeaning(rank: $0.rank, suit: $0.suit) }.sorted()
    guard let option = options.first(where: { $0.jokerMeanings == wanted }) else { return nil }
    let cards = option.layout.map(\.card).filter(\.isJoker)
    guard Set(cards.map(\.id)) == Set(jokers.map(\.id)) else { return nil }
    // Elke joker op de plek die de speler voor precies die joker koos.
    let layout = option.layout.map { slot in
        guard slot.card.isJoker,
              let spec = jokers.first(where: { $0.rank == slot.rank && $0.suit == slot.suit }),
              let card = cards.first(where: { $0.id == spec.id }) else { return slot }
        return Slot(card: card, rank: slot.rank, suit: slot.suit)
    }
    return MeldInfo(type: option.type, layout: layout, value: option.value)
}

// MARK: - Zetten als JSON

extension GameMove: Codable {
    private enum Key: String, CodingKey { case type, from, melds, cards, jokers, meld, joker, card }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(typeName, forKey: .type)
        switch self {
        case .draw(let fromDiscard): try c.encode(fromDiscard ? "discard" : "stock", forKey: .from)
        case .open(let melds): try c.encode(melds, forKey: .melds)
        case .meld(let plan): try plan.encode(to: encoder)
        case .layOff(let meld, let plan):
            try c.encode(meld, forKey: .meld)
            try plan.encode(to: encoder)
        case .swap(let meld, let joker, let card):
            try c.encode(meld, forKey: .meld)
            try c.encode(joker, forKey: .joker)
            try c.encode(card, forKey: .card)
        case .discard(let card): try c.encode(card, forKey: .card)
        case .undoTake, .undoSwaps, .ready: break
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "draw": self = .draw(fromDiscard: try c.decode(String.self, forKey: .from) == "discard")
        case "undoTake": self = .undoTake
        case "open": self = .open(try c.decode([MeldPlan].self, forKey: .melds))
        case "meld": self = .meld(try MeldPlan(from: decoder))
        case "layoff": self = .layOff(meld: try c.decode(Int.self, forKey: .meld), try MeldPlan(from: decoder))
        case "swap":
            self = .swap(meld: try c.decode(Int.self, forKey: .meld), joker: try c.decode(Int.self, forKey: .joker),
                         card: try c.decode(Int.self, forKey: .card))
        case "undoSwaps": self = .undoSwaps
        case "discard": self = .discard(try c.decode(Int.self, forKey: .card))
        case "ready": self = .ready
        default: throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Onbekende zet: \(type)")
        }
    }

    private var typeName: String {
        switch self {
        case .draw: return "draw"
        case .undoTake: return "undoTake"
        case .open: return "open"
        case .meld: return "meld"
        case .layOff: return "layoff"
        case .swap: return "swap"
        case .undoSwaps: return "undoSwaps"
        case .discard: return "discard"
        case .ready: return "ready"
        }
    }
}

// MARK: - Verloop

/// Een regel in het verloop als gegevens, zodat elk toestel hem in de eigen taal toont.
/// Welke velden gevuld zijn, hangt af van `t`; `p` is de stoel van de speler.
struct GameEvent: Codable, Equatable {
    enum Kind: String, Codable {
        case roundStarts, reshuffled, outOfCards, stuck, wentOutAndWon, tookFromDiscard, drewFromStock
        case laidMeld, laidMelds, wentDown, discarded, putBack, swappedJoker, putJokerBack, addedCards
        // Alleen online
        case disconnected, computerTakesOver, playerBack
    }

    var t: Kind
    var p: Int?
    var round: Int?
    var card: Card?
    var cards: [Card]?
    var type: MeldType?
    var value: Int?
    var count: Int?
    var total: Int?

    init(_ t: Kind, _ p: Int? = nil, round: Int? = nil, card: Card? = nil, cards: [Card]? = nil,
         type: MeldType? = nil, value: Int? = nil, count: Int? = nil, total: Int? = nil) {
        self.t = t
        self.p = p
        self.round = round
        self.card = card
        self.cards = cards
        self.type = type
        self.value = value
        self.count = count
        self.total = total
    }

    /// De regel in de taal van de app, gezien vanaf stoel `you`.
    func text(you: Int, name: (Int) -> String) -> String {
        let who = p.map(name) ?? ""
        let human = p == you
        switch t {
        case .roundStarts: return L.roundStarts(round ?? 0, who)
        case .reshuffled: return L.reshuffled
        case .outOfCards: return L.outOfCards
        case .stuck: return L.stuck
        case .wentOutAndWon: return L.wentOutAndWon(who, round: round ?? 0, human: human)
        case .tookFromDiscard: return L.tookFromDiscard(who, card?.name ?? "", human: human)
        case .drewFromStock: return L.drewFromStock(who, human: human)
        case .laidMeld:
            return human ? L.youLaidMeld(type ?? .set, value ?? 0) : L.laidMeld(who, type ?? .set, value ?? 0)
        case .laidMelds: return L.laidMelds(who, count ?? 1)
        case .wentDown: return L.wentDown(who, total ?? 0, human: human)
        case .discarded: return L.discarded(who, card?.name ?? "", human: human)
        case .putBack: return human ? L.youPutBack : L.putDiscardBackLog(who)
        case .swappedJoker: return L.swappedJoker(who, human: human)
        case .putJokerBack: return L.putJokerBack(who, human: human)
        case .addedCards:
            return L.addedCards(who, (cards ?? []).map(\.name).joined(separator: ", "), human: human)
        case .disconnected: return L.lostConnection(who, human: human)
        case .computerTakesOver: return L.computerTakesOver(who, human: human)
        case .playerBack: return L.playerIsBack(who, human: human)
        }
    }
}

/// Voert jouw zetten ergens anders uit (online: bij de gastheer). Daarna komt de nieuwe toestand terug.
@MainActor
protocol GameRemote: AnyObject {
    func send(_ move: GameMove)
}
