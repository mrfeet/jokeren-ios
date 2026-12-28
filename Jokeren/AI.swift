import Foundation

/// A possible meld in a hand, for the computer players.
struct Candidate {
    let cards: [Card]
    let value: Int
    let jokers: Int

    var score: Int { value - jokers * 12 + cards.count }
}

/// All sets and runs that can be made from this hand (with at most one joker).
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

    // Runs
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

/// Always picks the best meld from the remaining cards.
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

/// The melds may not take the whole hand: `keep` cards must be left (see `Game.cardsToKeep`). If they take too many,
/// this frees cards one by one: from a longer meld if possible, otherwise the cheapest meld stays in the hand.
/// The meld with `card` (a taken discard that must be used) keeps that card.
func leavingDiscard(_ melds: [Candidate], of hand: [Card], using card: Card? = nil, keep: Int = 1) -> [Candidate] {
    var melds = melds
    while !melds.isEmpty, melds.reduce(0, { $0 + $1.cards.count }) > hand.count - keep {
        var best: (loss: Int, index: Int, meld: Candidate)?
        for (i, meld) in melds.enumerated() where meld.cards.count > 3 {
            for out in meld.cards where out != card {
                let rest = meld.cards.filter { $0 != out }
                guard let info = analyze(rest) else { continue }
                let loss = meld.value - info.value
                if let best, best.loss <= loss { continue }
                best = (loss, i, Candidate(cards: rest, value: info.value, jokers: rest.filter(\.isJoker).count))
            }
        }
        if let best {
            melds[best.index] = best.meld
            continue
        }
        let spare = melds.indices.filter { i in !melds[i].cards.contains { $0 == card } }
        guard let drop = spare.min(by: { melds[$0].value < melds[$1].value }) else { return [] }
        melds.remove(at: drop)
    }
    return melds
}

// MARK: - Difficulty

/// How strong the computer opponents play.
enum Difficulty: Int, CaseIterable, Identifiable, Codable {
    /// Never takes from the discard pile, discards a random card, does not swap jokers
    /// and lays off at most one card per turn.
    case easy
    /// The regular computer: greedily looks for the best meld and discards sensibly.
    case normal
    /// When going down, searches for the best division of the whole hand into melds,
    /// and throws away expensive cards first when an opponent is almost out.
    case hard

    static let settingKey = "difficulty"
    static let standard = Difficulty.normal

    var id: Int { rawValue }
}

/// Predictable random number generator (SplitMix64), so that a game with the same seed
/// plays out exactly the same. This makes the tests between difficulty levels repeatable.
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

    /// A number from 0 up to but not including `count`. `count` must be greater than 0.
    mutating func index(below count: Int) -> Int { Int(next() % UInt64(count)) }

    /// Shuffles with Fisher-Yates. Deliberately not `shuffled(using:)`: how Swift does that may differ
    /// between versions, and then a saved code would deal different cards.
    mutating func shuffled<T>(_ items: [T]) -> [T] {
        var result = items
        for i in result.indices.dropFirst().reversed() { result.swapAt(i, index(below: i + 1)) }
        return result
    }
}

/// For the hard computer: all melds that can be made from the hand, including shorter
/// parts of a run and sets of three out of a set of four, so that a card can stay free
/// for another meld.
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

/// Searches for the division of the hand into melds with the highest total score
/// (instead of greedily picking the best single meld each time).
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
    // Greedy is sometimes better if the search was cut short.
    let greedy = findMelds(in: hand)
    return greedy.reduce(0) { $0 + $1.score } > found.reduce(0) { $0 + $1.score } ? greedy : found
}

