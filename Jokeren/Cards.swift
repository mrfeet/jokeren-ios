import Foundation

/// De vier kleuren van een kaartspel.
enum Suit: Int, CaseIterable, Hashable, Codable {
    case spades, hearts, diamonds, clubs

    var symbol: String { ["♠", "♥", "♦", "♣"][rawValue] }
    var isRed: Bool { self == .hearts || self == .diamonds }
}

/// Een speelkaart. Een joker heeft geen kleur (`suit == nil`) en rang 0.
struct Card: Identifiable, Hashable, Codable {
    let id: Int
    let suit: Suit?
    let rank: Int

    var isJoker: Bool { suit == nil }

    /// Strafpunten als de kaart aan het eind van de ronde nog in de hand zit.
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

/// Kaartnaam in de taal van de app: B/V/H in het Nederlands, J/Q/K in het Engels.
func rankLabel(_ rank: Int) -> String { L.rank(rank) }

/// Waarde van een rang in een combinatie. 14 is een hoge aas (11), 1 een lage aas (1).
func meldValue(ofRank rank: Int) -> Int {
    if rank == 14 { return 11 }
    if rank == 1 { return 1 }
    return rank >= 11 ? 10 : rank
}

/// Twee spellen van 52 kaarten plus 4 jokers, geschud.
func makeDeck() -> [Card] {
    var rng = SeededGenerator(seed: UInt64.random(in: .min ... .max))
    return makeDeck(using: &rng)
}

/// Twee spellen van 52 kaarten plus 4 jokers, geschud met de gegeven toevalsgenerator.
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

// MARK: - Combinaties

enum MeldType: String, Codable { case set, run }

/// Een plek in een combinatie: welke kaart ligt er en welke kaart stelt hij voor.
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
    /// Index van de speler die de combinatie legde.
    let ownerID: Int
    /// Naam van die speler in de huidige taal (online: de eigen naam van een andere speler).
    var owner: String { ownerName ?? L.playerNames[ownerID] }
    var cards: [Card]
    var info: MeldInfo
    /// Online: de naam van een andere speler. Nil voor jezelf en offline.
    var ownerName: String?
}

/// Controleert of kaarten een geldige set of rij vormen.
/// Set: 3–4 gelijke rangen in verschillende kleuren. Rij: minstens 3 opeenvolgend in één kleur,
/// aas laag (A-2-3) of hoog (V-H-A). Minstens twee echte kaarten per combinatie.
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

    // Rij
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

/// Alle geldige manieren om de kaarten als combinatie te leggen: één per mogelijke betekenis van de jokers.
/// Bijvoorbeeld ♦A ♠A + joker: de joker is ♥A of ♣A; 6 7 + joker: de joker is 5 of 8.
/// Geordend van lage naar hoge jokerwaarde; zonder jokers is er hoogstens één mogelijkheid.
func analyzeAll(_ cards: [Card]) -> [MeldInfo] {
    guard analyze(cards) != nil else { return [] }
    let naturals = cards.filter { !$0.isJoker }
    let jokers = cards.filter { $0.isJoker }
    var options: [MeldInfo] = []

    if naturals.allSatisfy({ $0.rank == naturals[0].rank }) {
        // Set: de jokers nemen elk een van de ontbrekende kleuren.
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
        // Rij: elk venster van opeenvolgende rangen dat alle echte kaarten bevat.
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

    // Dubbele mogelijkheden (zelfde kaarten voor de jokers) maar één keer.
    var seen: Set<[JokerMeaning]> = []
    return options
        .filter { seen.insert($0.jokerMeanings).inserted }
        .sorted { $0.jokerMeanings.lexicographicallyPrecedes($1.jokerMeanings) }
}

/// De kaart die een joker in een combinatie voorstelt.
struct JokerMeaning: Hashable, Comparable {
    let rank: Int
    let suit: Suit

    static func < (a: JokerMeaning, b: JokerMeaning) -> Bool {
        (a.rank, a.suit.rawValue) < (b.rank, b.suit.rawValue)
    }

    var name: String { rankLabel(rank) + suit.symbol }
}

extension MeldInfo {
    /// Welke kaarten de jokers voorstellen, gesorteerd.
    var jokerMeanings: [JokerMeaning] {
        layout.filter(\.card.isJoker).map { JokerMeaning(rank: $0.rank, suit: $0.suit) }.sorted()
    }
}

/// Analyseert de kaarten opnieuw (bijvoorbeeld na aanleggen) en laat de jokers die al in de
/// combinatie lagen zo veel mogelijk dezelfde kaart voorstellen als in `previous`.
func analyze(_ cards: [Card], keeping previous: MeldInfo) -> MeldInfo? {
    let kept = keptOptions(analyzeAll(cards), previous: previous)
    return kept.max { $0.value < $1.value } ?? analyze(cards)
}

/// De mogelijkheden waarin elke joker uit `previous` nog dezelfde kaart voorstelt.
/// Jokers zijn onderling gelijk: `analyzeAll` verdeelt ze willekeurig over de open plekken, dus hier
/// krijgt elke oude joker zijn eigen plek terug en vullen de nieuwe jokers de rest.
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
