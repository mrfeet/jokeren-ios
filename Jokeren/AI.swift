import Foundation

/// Een mogelijke combinatie in een hand, voor de computerspelers.
struct Candidate {
    let cards: [Card]
    let value: Int
    let jokers: Int

    var score: Int { value - jokers * 12 + cards.count }
}

/// Alle sets en rijen die in deze hand te maken zijn (met hooguit één joker).
func candidates(in hand: [Card]) -> [Candidate] {
    var out: [Candidate] = []
    let naturals = hand.filter { !$0.isJoker }
    let joker = hand.first { $0.isJoker }

    func add(_ cards: [Card]) {
        guard Set(cards.map(\.id)).count == cards.count, let info = analyze(cards) else { return }
        out.append(Candidate(cards: cards, value: info.value, jokers: cards.filter(\.isJoker).count))
    }

    // Sets
    for rank in 1...13 {
        var seen = Set<Suit>()
        var group: [Card] = []
        for card in naturals where card.rank == rank {
            if let suit = card.suit, !seen.contains(suit) {
                seen.insert(suit)
                group.append(card)
            }
        }
        if group.count >= 3 { add(Array(group.prefix(4))) }
        if group.count == 2, let joker { add(group + [joker]) }
    }

    // Rijen
    for suit in Suit.allCases {
        var byRank: [Int: Card] = [:]
        for card in naturals where card.suit == suit && byRank[card.rank] == nil {
            byRank[card.rank] = card
        }
        if let ace = byRank[1] { byRank[14] = ace }

        var segments: [(start: Int, cards: [Card])] = []
        var current: [Card] = []
        for r in 1...15 {
            if let card = byRank[r] {
                current.append(card)
            } else {
                if !current.isEmpty { segments.append((r - current.count, current)) }
                current = []
            }
        }
        for (i, seg) in segments.enumerated() {
            if seg.cards.count >= 3 { add(Array(seg.cards.prefix(13))) }
            guard let joker else { continue }
            if seg.cards.count == 2 { add(seg.cards + [joker]) }
            if i + 1 < segments.count {
                let next = segments[i + 1]
                if next.start == seg.start + seg.cards.count + 1 {
                    add(Array((seg.cards + [joker] + next.cards).prefix(13)))
                }
            }
        }
    }
    return out
}

/// Kiest steeds de beste combinatie uit de resterende kaarten.
func findMelds(in hand: [Card]) -> [Candidate] {
    var rest = hand
    var result: [Candidate] = []
    while let pick = candidates(in: rest).max(by: { $0.score < $1.score }) {
        result.append(pick)
        let ids = Set(pick.cards.map(\.id))
        rest.removeAll { ids.contains($0.id) }
    }
    return result
}

// MARK: - Moeilijkheidsgraad

/// Hoe sterk de computertegenstanders spelen.
enum Difficulty: Int, CaseIterable, Identifiable, Codable {
    /// Pakt nooit van de aflegstapel, legt een willekeurige kaart af, ruilt geen jokers
    /// en legt per beurt hooguit één kaart aan.
    case easy
    /// De gewone computer: zoekt gretig de beste combinatie en legt slim af.
    case normal
    /// Zoekt bij het uitkomen de beste verdeling van de hele hand in combinaties
    /// en gooit eerst dure kaarten weg als een tegenstander bijna uit is.
    case hard

    static let settingKey = "difficulty"
    static let standard = Difficulty.normal

    var id: Int { rawValue }
}

/// Voorspelbare toevalsgenerator (SplitMix64), zodat een spel met dezelfde seed
/// precies hetzelfde verloopt. Dat maakt de tests tussen moeilijkheidsgraden herhaalbaar.
struct SeededGenerator: RandomNumberGenerator, Codable, Equatable {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Een getal van 0 tot `count`. `count` moet groter dan 0 zijn.
    mutating func index(below count: Int) -> Int { Int(next() % UInt64(count)) }

    /// Schudt met Fisher-Yates. Bewust niet `shuffled(using:)`: hoe Swift dat doet kan per versie
    /// verschillen, en dan zou een bewaarde code andere kaarten geven.
    mutating func shuffled<T>(_ items: [T]) -> [T] {
        var result = items
        for i in result.indices.dropFirst().reversed() { result.swapAt(i, index(below: i + 1)) }
        return result
    }
}

/// Voor de moeilijke computer: alle combinaties die in de hand te maken zijn, ook kortere
/// stukken van een rij en sets van drie uit een set van vier, zodat een kaart vrij kan blijven
/// voor een andere combinatie.
func allCandidates(in hand: [Card]) -> [Candidate] {
    var out: [Candidate] = []
    var seen = Set<[Int]>()
    func add(_ cards: [Card]) {
        let key = cards.map(\.id).sorted()
        guard !seen.contains(key), let info = analyze(cards) else { return }
        seen.insert(key)
        out.append(Candidate(cards: cards, value: info.value, jokers: cards.filter(\.isJoker).count))
    }
    for c in candidates(in: hand) {
        add(c.cards)
        if c.cards.count == 4, analyze(c.cards)?.type == .set {
            for skip in c.cards.indices { add(c.cards.enumerated().filter { $0.offset != skip }.map(\.element)) }
        }
        if c.cards.count > 3, analyze(c.cards)?.type == .run {
            let n = c.cards.count
            for len in 3..<n {
                for start in 0...(n - len) { add(Array(c.cards[start..<start + len])) }
            }
        }
    }
    return out
}

/// Zoekt de verdeling van de hand in combinaties met de hoogste totale score
/// (in plaats van steeds gretig de beste losse combinatie te kiezen).
func bestMelds(in hand: [Card]) -> [Candidate] {
    var memo: [[Int]: (score: Int, picks: [Candidate])] = [:]
    var budget = 20_000

    func search(_ rest: [Card]) -> (score: Int, picks: [Candidate]) {
        let key = rest.map(\.id).sorted()
        if let hit = memo[key] { return hit }
        var best: (score: Int, picks: [Candidate]) = (0, [])
        budget -= 1
        if budget > 0 {
            for c in allCandidates(in: rest) {
                let ids = Set(c.cards.map(\.id))
                let sub = search(rest.filter { !ids.contains($0.id) })
                let score = c.score + sub.score
                if score > best.score { best = (score, [c] + sub.picks) }
            }
        }
        memo[key] = best
        return best
    }

    let found = search(hand).picks
    // Gretig is soms beter als de zoektocht werd afgekapt.
    let greedy = findMelds(in: hand)
    return greedy.reduce(0) { $0 + $1.score } > found.reduce(0) { $0 + $1.score } ? greedy : found
}

