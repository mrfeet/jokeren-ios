import Foundation

// Moves and events as data. `Game` carries out a move for every seat; in online play the same
// moves and events go over the wire as JSON (same shape as the server prototype).

/// The card that one particular joker represents.
struct JokerSpec: Codable, Equatable {
    let id: Int
    let rank: Int
    let suit: Suit
}

/// Cards from the hand as a meld, with what the jokers represent.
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

/// One move of a player.
enum GameMove: Equatable {
    case draw(fromDiscard: Bool)
    case undoTake
    /// Going down with all staged melds at once.
    case open([MeldPlan])
    case meld(MeldPlan)
    case layOff(meld: Int, MeldPlan)
    case swap(meld: Int, joker: Int, card: Int)
    case undoSwaps
    case discard(Int)
    /// Ready for the next round (online only).
    case ready
}

/// Why a move is not allowed. The raw value goes over the wire online.
enum MoveError: String, Error {
    case roundOver, notYourTurn, alreadyDrew, drawFirst, discardEmpty, unknownCard, unknownMeld
    case alreadyOpened, needPointsToOpen, mustOpenFirst, invalidMeld, doesNotFit, selectCardsFirst
    case cannotSwap, nothingToUndo, mustUseTakenCard, mustDiscardOther, mustPlaceSwappedJoker, notRoundOver
    case mustKeepCard, waitForFirstTurns, waitToLayOff, waitToSwap
    // Online only
    case computerPlaying, paused, gameStarted, version
}

/// Picks the possibility in which the jokers represent what the player specified.
/// If nothing was specified, the possibility with the most points counts.
func chooseOption(_ options: [MeldInfo], jokers: [JokerSpec]?) -> MeldInfo? {
    guard let jokers, !jokers.isEmpty else { return options.max { $0.value < $1.value } }
    let wanted = jokers.map { JokerMeaning(rank: $0.rank, suit: $0.suit) }.sorted()
    guard let option = options.first(where: { $0.jokerMeanings == wanted }) else { return nil }
    let cards = option.layout.map(\.card).filter(\.isJoker)
    guard Set(cards.map(\.id)) == Set(jokers.map(\.id)) else { return nil }
    // Each joker in the position the player chose for that exact joker.
    let layout = option.layout.map { slot in
        guard slot.card.isJoker,
              let spec = jokers.first(where: { $0.rank == slot.rank && $0.suit == slot.suit }),
              let card = cards.first(where: { $0.id == spec.id }) else { return slot }
        return Slot(card: card, rank: slot.rank, suit: slot.suit)
    }
    return MeldInfo(type: option.type, layout: layout, value: option.value)
}

// MARK: - Moves as JSON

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

// MARK: - History

/// A line in the history as data, so that every device shows it in its own language.
/// Which fields are filled depends on `t`; `p` is the seat of the player.
struct GameEvent: Codable, Equatable {
    enum Kind: String, Codable {
        case roundStarts, reshuffled, outOfCards, stuck, wentOutAndWon, tookFromDiscard, drewFromStock
        case laidMeld, laidMelds, wentDown, discarded, putBack, swappedJoker, putJokerBack, addedCards
        // Online only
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

    /// The line in the language of the app, seen from seat `you`.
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

extension GameEvent {
    /// Adds the latest events from the host to the ones already known, both newest first. The host sends at most
    /// `limit` events, so a shorter list is the whole history. Events that a new host does not have were
    /// undone by the takeover and disappear here too.
    static func merge(_ latest: [GameEvent], into known: [GameEvent], limit: Int = Wire.historyLength) -> [GameEvent] {
        guard latest.count >= limit, !known.isEmpty else { return latest }
        /// Whether the lists are the same from these positions on, over at least `least` events.
        func overlaps(_ new: Int, _ old: Int, least: Int) -> Bool {
            let count = min(latest.count - new, known.count - old)
            return count >= least && latest[new..<(new + count)] == known[old..<(old + count)]
        }
        let least = min(20, known.count)
        for undone in 0..<min(known.count, limit) {
            for new in latest.indices where overlaps(new, undone, least: least) {
                return Array(latest[..<new]) + Array(known[undone...])
            }
        }
        // Long out of touch: use what little overlap there is. Without any, a part in between is missing.
        let new = latest.indices.first { overlaps($0, 0, least: 1) } ?? latest.count
        return Array(latest[..<new]) + known
    }
}

/// Carries out your moves elsewhere (online: at the host). The new state comes back afterwards.
@MainActor
protocol GameRemote: AnyObject {
    func send(_ move: GameMove)
}
