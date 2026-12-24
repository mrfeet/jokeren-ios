import Foundation

/// The four suits of a deck of cards.
enum Suit: Int, CaseIterable, Hashable, Codable {
    case spades, hearts, diamonds, clubs

    var symbol: String { ["♠", "♥", "♦", "♣"][rawValue] }
    var isRed: Bool { self == .hearts || self == .diamonds }
}

/// A playing card. A joker has no suit (`suit == nil`) and rank 0.
struct Card: Identifiable, Hashable, Codable {
    let id: Int
    let suit: Suit?
    let rank: Int

    var isJoker: Bool { suit == nil }

    /// Penalty points if the card is still in the hand at the end of the round.
    var penalty: Int {
        if isJoker { return 25 }
        if rank == 1 { return 11 }
        return rank >= 11 ? 10 : rank
    }

    var name: String {
        guard let suit else { return L.aJoker }
        return rankLabel(rank) + suit.symbol
    }
}

/// Card name in the language of the app: B/V/H in Dutch, J/Q/K in English.
func rankLabel(_ rank: Int) -> String { L.rank(rank) }

/// Value of a rank in a meld. 14 is a high ace (11), 1 a low ace (1).
func meldValue(ofRank rank: Int) -> Int {
    if rank == 14 { return 11 }
    if rank == 1 { return 1 }
    return rank >= 11 ? 10 : rank
}

/// Two decks of 52 cards plus 4 jokers, shuffled.
func makeDeck() -> [Card] {
    var rng = SeededGenerator(seed: UInt64.random(in: .min ... .max))
    return makeDeck(using: &rng)
}

/// Two decks of 52 cards plus 4 jokers, shuffled with the given random number generator.
func makeDeck(using rng: inout SeededGenerator) -> [Card] {
    var cards: [Card] = []
    var id = 0
    for _ in 0..<2 {
        for suit in Suit.allCases {
            for rank in 1...13 {
                cards.append(Card(id: id, suit: suit, rank: rank))
                id += 1
            }
        }
    }
    for _ in 0..<4 {
        cards.append(Card(id: id, suit: nil, rank: 0))
        id += 1
    }
    return rng.shuffled(cards)
}

// MARK: - Melds

enum MeldType: String, Codable { case set, run }

/// A position in a meld: which card lies there and which card it represents.
struct Slot: Hashable, Codable {
    let card: Card
    let rank: Int
    let suit: Suit
}

struct MeldInfo: Codable {
    let type: MeldType
    let layout: [Slot]
    let value: Int
}

struct Meld: Identifiable, Codable {
    let id: Int
    /// Index of the player who laid the meld.
    let ownerID: Int
    /// Name of that player in the current language (online: the other player's own name).
    var owner: String { ownerName ?? L.playerNames[ownerID] }
    var cards: [Card]
    var info: MeldInfo
    /// Online: the name of another player. Nil for yourself and offline.
    var ownerName: String?
}

/// Checks whether cards form a valid set or run.
/// Set: 3–4 equal ranks in different suits. Run: at least 3 consecutive ranks in one suit,
/// ace low (A-2-3) or high (Q-K-A). At least two real cards per meld.
func analyze(_ cards: [Card]) -> MeldInfo? {
    guard cards.count >= 3 else { return nil }
    let naturals = cards.filter { !$0.isJoker }
    let jokers = cards.filter { $0.isJoker }
    guard naturals.count >= 2 else { return nil }

    // Set
    if naturals.allSatisfy({ $0.rank == naturals[0].rank }) && cards.count <= 4 {
        let suits = Set(naturals.compactMap(\.suit))
        guard suits.count == naturals.count else { return nil }
        let rank = naturals[0].rank
        let missing = Suit.allCases.filter { !suits.contains($0) }
        var layout = naturals
            .sorted { ($0.suit?.rawValue ?? 0) < ($1.suit?.rawValue ?? 0) }
            .map { Slot(card: $0, rank: rank, suit: $0.suit!) }
        for (i, joker) in jokers.enumerated() {
            layout.append(Slot(card: joker, rank: rank, suit: missing[i]))
        }
        let each = rank == 1 ? 11 : meldValue(ofRank: rank)
        return MeldInfo(type: .set, layout: layout, value: each * cards.count)
    }

    // Run
    guard let suit = naturals[0].suit,
          naturals.allSatisfy({ $0.suit == suit }),
          cards.count <= 13 else { return nil }
    let hasAce = naturals.contains { $0.rank == 1 }
    var best: MeldInfo?

    for aceHigh in (hasAce ? [false, true] : [false]) {
        let ranks = naturals.map { $0.rank == 1 && aceHigh ? 14 : $0.rank }
        guard Set(ranks).count == ranks.count else { continue }
        var low = 1, high = 14
        if hasAce {
            if aceHigh { low = 2 } else { high = 13 }
        }
        var lo = ranks.min()!, hi = ranks.max()!
        let gaps = hi - lo + 1 - ranks.count
        guard gaps <= jokers.count else { continue }
        var extra = jokers.count - gaps
        while extra > 0 && hi < high { hi += 1; extra -= 1 }
        while extra > 0 && lo > low { lo -= 1; extra -= 1 }
        guard extra == 0 else { continue }

        var byRank: [Int: Card] = [:]
        for (i, card) in naturals.enumerated() { byRank[ranks[i]] = card }
        var jokerQueue = jokers[...]
        var layout: [Slot] = []
        var value = 0
        for r in lo...hi {
            guard let card = byRank[r] ?? jokerQueue.popFirst() else { break }
            layout.append(Slot(card: card, rank: r, suit: suit))
            value += meldValue(ofRank: r)
        }
        if layout.count == cards.count, value > (best?.value ?? -1) {
            best = MeldInfo(type: .run, layout: layout, value: value)
        }
    }
    return best
}

/// All valid ways to lay the cards as a meld: one for each possible meaning of the jokers.
/// For example ♦A ♠A + joker: the joker is ♥A or ♣A; 6 7 + joker: the joker is 5 or 8.
/// Ordered from low to high joker value; without jokers there is at most one possibility.
func analyzeAll(_ cards: [Card]) -> [MeldInfo] {
    guard analyze(cards) != nil else { return [] }
    let naturals = cards.filter { !$0.isJoker }
    let jokers = cards.filter { $0.isJoker }
    var options: [MeldInfo] = []

    if naturals.allSatisfy({ $0.rank == naturals[0].rank }) {
        // Set: each joker takes one of the missing suits.
        let rank = naturals[0].rank
        let suits = Set(naturals.compactMap(\.suit))
        let missing = Suit.allCases.filter { !suits.contains($0) }
        let base = naturals
            .sorted { ($0.suit?.rawValue ?? 0) < ($1.suit?.rawValue ?? 0) }
            .map { Slot(card: $0, rank: rank, suit: $0.suit!) }
        let each = rank == 1 ? 11 : meldValue(ofRank: rank)
        for chosen in combinations(of: missing, size: jokers.count) {
            let layout = base + zip(jokers, chosen).map { Slot(card: $0, rank: rank, suit: $1) }
            options.append(MeldInfo(type: .set, layout: layout, value: each * cards.count))
        }
    } else if let suit = naturals[0].suit {
        // Run: every window of consecutive ranks that contains all real cards.
        let hasAce = naturals.contains { $0.rank == 1 }
        let n = cards.count
        for aceHigh in (hasAce ? [false, true] : [false]) {
            let ranks = naturals.map { $0.rank == 1 && aceHigh ? 14 : $0.rank }
            guard Set(ranks).count == ranks.count else { continue }
            var low = 1, high = 14
            if hasAce { if aceHigh { low = 2 } else { high = 13 } }
            let lo = ranks.min()!, hi = ranks.max()!
            guard hi - lo + 1 <= n else { continue }
            var byRank: [Int: Card] = [:]
            for (i, card) in naturals.enumerated() { byRank[ranks[i]] = card }
            for start in max(low, hi - n + 1)...lo where start + n - 1 <= high {
                var jokerQueue = jokers[...]
                var layout: [Slot] = []
                var value = 0
                for r in start..<(start + n) {
                    guard let card = byRank[r] ?? jokerQueue.popFirst() else { break }
                    layout.append(Slot(card: card, rank: r, suit: suit))
                    value += meldValue(ofRank: r)
                }
                if layout.count == n { options.append(MeldInfo(type: .run, layout: layout, value: value)) }
            }
        }
    }

    // Duplicate possibilities (same cards for the jokers) only once.
    var seen: Set<[JokerMeaning]> = []
    return options
        .filter { seen.insert($0.jokerMeanings).inserted }
        .sorted { $0.jokerMeanings.lexicographicallyPrecedes($1.jokerMeanings) }
}

/// The card that a joker represents in a meld.
struct JokerMeaning: Hashable, Comparable {
    let rank: Int
    let suit: Suit

    static func < (a: JokerMeaning, b: JokerMeaning) -> Bool {
        (a.rank, a.suit.rawValue) < (b.rank, b.suit.rawValue)
    }

    var name: String { rankLabel(rank) + suit.symbol }
}

extension MeldInfo {
    /// Which cards the jokers represent, sorted.
    var jokerMeanings: [JokerMeaning] {
        layout.filter(\.card.isJoker).map { JokerMeaning(rank: $0.rank, suit: $0.suit) }.sorted()
    }
}

/// Analyzes the cards again (for example after laying off) and lets the jokers that were already in the
/// meld represent the same card as in `previous` as much as possible.
func analyze(_ cards: [Card], keeping previous: MeldInfo) -> MeldInfo? {
    let kept = keptOptions(analyzeAll(cards), previous: previous)
    return kept.max { $0.value < $1.value } ?? analyze(cards)
}

/// The possibilities in which every joker from `previous` still represents the same card.
/// Jokers are interchangeable: `analyzeAll` spreads them arbitrarily over the open positions, so here
/// every old joker gets its own position back and the new jokers fill the rest.
func keptOptions(_ options: [MeldInfo], previous: MeldInfo) -> [MeldInfo] {
    let old = previous.layout.filter(\.card.isJoker)
    return options.compactMap { option in
        var jokers = option.layout.filter(\.card.isJoker).map(\.card)
        var placed: [JokerMeaning: Card] = [:]
        for was in old {
            guard let i = jokers.firstIndex(of: was.card) else { continue }
            let meaning = JokerMeaning(rank: was.rank, suit: was.suit)
            guard option.jokerMeanings.contains(meaning) else { return nil }
            placed[meaning] = jokers.remove(at: i)
        }
        var rest = jokers[...]
        let layout = option.layout.map { slot in
            guard slot.card.isJoker else { return slot }
            let card = placed[JokerMeaning(rank: slot.rank, suit: slot.suit)] ?? rest.popFirst() ?? slot.card
            return Slot(card: card, rank: slot.rank, suit: slot.suit)
        }
        return MeldInfo(type: option.type, layout: layout, value: option.value)
    }
}

private func combinations<T>(of items: [T], size: Int) -> [[T]] {
    if size == 0 { return [[]] }
    guard items.count >= size else { return [] }
    let head = items[0], tail = Array(items.dropFirst())
    return combinations(of: tail, size: size - 1).map { [head] + $0 } + combinations(of: tail, size: size)
}
