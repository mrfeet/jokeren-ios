/// The order of the cards in your hand: by suit or by rank, with black and red taking turns where possible.
/// Aces are high and jokers come last.
extension [Card] {
    func sortedBySuit() -> [Card] {
        let bySuit = Dictionary(grouping: filter { !$0.isJoker }) { $0.suit! }
        let suits = bySuit.keys.sorted { $0.rawValue < $1.rawValue }
        // With three suits, the one that is alone in its color goes in the middle.
        let order = alternating(black: suits.filter { !$0.isRed }, red: suits.filter(\.isRed), redFirst: false)
        return order.flatMap { bySuit[$0]!.sorted { ($0.sortValue, $0.id) < ($1.sortValue, $1.id) } } + filter(\.isJoker)
    }

    /// Only cards of the same rank can trade places, so two cards of one color can still end up side by side.
    func sortedByRank() -> [Card] {
        let byRank = Dictionary(grouping: filter { !$0.isJoker }, by: \.sortValue)
        let ranks = byRank.sorted { $0.key < $1.key }.map { _, cards in
            let sorted = cards.sorted { ($0.suit!.rawValue, $0.id) < ($1.suit!.rawValue, $1.id) }
            return (black: sorted.filter { !$0.suit!.isRed }, red: sorted.filter { $0.suit!.isRed })
        }
        // A rank with as many black as red cards can start with either color. It follows the card before it;
        // at the start of the hand it looks ahead to the first rank that has no choice.
        var redFirst = ranks.first { $0.black.count != $0.red.count }.map { $0.red.count > $0.black.count } ?? false
        var result: [Card] = []
        for rank in ranks {
            result += alternating(black: rank.black, red: rank.red, redFirst: redFirst)
            redFirst = !result.last!.suit!.isRed
        }
        return result + filter(\.isJoker)
    }
}

private extension Card {
    /// The rank, with the ace high.
    var sortValue: Int { rank == 1 ? 14 : rank }
}

/// Black and red in turn. The color with the most items goes first; `redFirst` decides if there are equally many.
private func alternating<Item>(black: [Item], red: [Item], redFirst: Bool) -> [Item] {
    let startRed = black.count == red.count ? redFirst : red.count > black.count
    let (first, second) = startRed ? (red, black) : (black, red)
    return first.indices.flatMap { i in i < second.count ? [first[i], second[i]] : [first[i]] }
}
