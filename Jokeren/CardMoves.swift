import Foundation

/// A spot where cards lie, seen from the seat of player 0.
enum CardPlace: Hashable {
    case stock, discard
    /// Your hand.
    case hand
    /// Staged for going down.
    case staged
    /// A meld on the table.
    case meld(Int)
    /// The face-down hand of an opponent.
    case seat(Int)
}

/// One card that changes spots.
struct CardMove: Equatable {
    /// The card; nil if you are not allowed to know which one it is.
    let card: Card?
    let from: CardPlace
    let to: CardPlace

    /// The card departs face down: from the draw pile or from an opponent's hand.
    var startsFaceDown: Bool {
        guard card != nil else { return true }
        if case .seat = from { return true }
        return from == .stock
    }
    /// The card arrives face down.
    var endsFaceDown: Bool { card == nil }

    /// A move of yours.
    var isMine: Bool { [from, to].contains { $0 == .hand || $0 == .staged } }
}

/// What you see on the table. The animations follow from the difference between two of these states, so the
/// game rules and saved games know nothing about animations, and online works the same as offline.
/// For opponents this only holds the number of cards, so that a drawn card cannot leak.
struct TableCards: Equatable {
    struct Laid: Equatable {
        let id: Int
        /// From left to right, as they lie on the table.
        let cards: [Card]
    }

    var game: UUID
    var round: Int
    var current: Int
    var hand: [Card]
    var staged: [Card]
    var discard: [Card]
    var stock: Int
    var melds: [Laid]
    /// The number of cards per player; yourself at index 0.
    var counts: [Int]

    /// Every card you can see, with its spot.
    private var visible: [(card: Card, place: CardPlace)] {
        hand.map { ($0, .hand) } + staged.map { ($0, .staged) }
            + melds.flatMap { meld in meld.cards.map { ($0, .meld(meld.id)) } }
            + discard.map { ($0, .discard) }
    }

    /// Which cards moved to get from `old` to this state. Empty for a different game or a different round.
    func moves(since old: TableCards) -> [CardMove] {
        guard old != self, old.game == game, old.round == round, old.counts.count == counts.count else { return [] }
        let before = Dictionary(old.visible.map { ($0.card.id, $0.place) }, uniquingKeysWith: { a, _ in a })
        let after = Set(visible.map(\.card.id))
        let oldTop = old.discard.last?.id
        let stockChanged = old.stock != stock || old.discard.map(\.id) != discard.map(\.id)
        let seats = counts.indices.dropFirst()
        /// Cards that an opponent received without a visible card going to them.
        var drawn = zip(counts, old.counts).map { $0 - $1 }
        var moves: [CardMove] = []

        for (card, place) in visible {
            if var from = before[card.id] {
                guard from != place else { continue }
                // A card can only leave from under the top discard through reshuffling.
                if from == .discard, card.id != oldTop { from = .stock }
                moves.append(CardMove(card: card, from: from, to: place))
            } else if place == .hand || place == .staged {
                if stockChanged { moves.append(CardMove(card: card, from: .stock, to: place)) }
            } else if old.current != 0 || seats.contains(where: { drawn[$0] < 0 }) {
                let seat = old.current != 0 ? old.current : seats.first { drawn[$0] < 0 } ?? old.current
                guard drawn.indices.contains(seat) else { continue }
                drawn[seat] += 1
                moves.append(CardMove(card: card, from: .seat(seat), to: place))
            } else {
                // Online, your cards have already left your hand after going down, before the host puts them on the table.
                moves.append(CardMove(card: card, from: .hand, to: place))
            }
        }

        // Visible cards that disappeared: an opponent took them into their hand.
        let taker = old.current != 0 ? old.current : current
        if taker != 0, drawn.indices.contains(taker) {
            for (card, place) in old.visible where !after.contains(card.id) {
                switch place {
                case .discard where card.id == oldTop: break
                case .meld: break
                default: continue
                }
                drawn[taker] -= 1
                moves.append(CardMove(card: card, from: place, to: .seat(taker)))
            }
        }
        for seat in seats where drawn[seat] > 0 {
            moves += Array(repeating: CardMove(card: nil, from: .stock, to: .seat(seat)), count: drawn[seat])
        }

        // Drawing first, then the table, then discarding. Only the destination counts, so that the cards of a meld
        // stay together, from left to right.
        func order(_ move: CardMove) -> Int {
            switch move.to {
            case .stock, .hand, .seat: return 0
            case .staged, .meld: return 1
            case .discard: return 2
            }
        }
        return moves.enumerated()
            .sorted { (order($0.element), $0.offset) < (order($1.element), $1.offset) }
            .map(\.element)
    }

    /// The deal of this round, card by card around the players, with the first discard last.
    /// Nil if play has already begun: then there is nothing left to deal.
    var deal: [CardMove]? {
        guard let size = counts.first, size > 0, counts.allSatisfy({ $0 == size }), hand.count == size,
              melds.isEmpty, staged.isEmpty, discard.count == 1 else { return nil }
        let order = counts.indices.map { ($0 + current) % counts.count }
        var moves = (0..<size).flatMap { i in
            order.map { seat in
                seat == 0 ? CardMove(card: hand[i], from: .stock, to: .hand)
                    : CardMove(card: nil, from: .stock, to: .seat(seat))
            }
        }
        moves.append(CardMove(card: discard[0], from: .stock, to: .discard))
        return moves
    }
}

extension Game {
    var tableCards: TableCards {
        /// The cards as they lie, from left to right; `cards` is in the order in which they were chosen.
        func inTableOrder(_ cards: [Card], _ info: MeldInfo?) -> [Card] {
            let laid = info?.layout.map(\.card) ?? []
            return laid.count == cards.count && Set(laid) == Set(cards) ? laid : cards
        }
        let mine = (players.first?.hand.count ?? 0) + staged.reduce(0) { $0 + $1.count }
        return TableCards(game: id, round: round, current: current, hand: players.first?.hand ?? [],
                          staged: staged.indices.flatMap { i in
                              inTableOrder(staged[i], stagedInfo.indices.contains(i) ? stagedInfo[i] : nil)
                          }, discard: discard, stock: stock.count,
                          melds: melds.map { .init(id: $0.id, cards: inTableOrder($0.cards, $0.info)) },
                          counts: players.indices.map { $0 == 0 ? mine : players[$0].hand.count })
    }
}
