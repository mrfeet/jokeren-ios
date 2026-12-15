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
