import Foundation

/// Een plek waar kaarten liggen, gezien vanaf de stoel van speler 0.
enum CardPlace: Hashable {
    case stock, discard
    /// Jouw hand.
    case hand
    /// Klaargelegd om uit te komen.
    case staged
    /// Een combinatie op tafel.
    case meld(Int)
    /// De gesloten hand van een tegenstander.
    case seat(Int)
}

/// Eén kaart die van plek verandert.
struct CardMove: Equatable {
    /// De kaart; nil als jij niet mag weten welke het is.
    let card: Card?
    let from: CardPlace
    let to: CardPlace

    /// De kaart vertrekt gesloten: van de gedekte stapel of uit de hand van een tegenstander.
    var startsFaceDown: Bool {
        guard card != nil else { return true }
        if case .seat = from { return true }
        return from == .stock
    }
    /// De kaart komt gesloten aan.
    var endsFaceDown: Bool { card == nil }

    /// Een zet van jou.
    var isMine: Bool { [from, to].contains { $0 == .hand || $0 == .staged } }
}

/// Wat jij op tafel ziet liggen. De animaties volgen uit het verschil tussen twee van deze toestanden, dus de
/// spelregels en bewaarde spellen weten niets van animaties, en online werkt het hetzelfde als offline.
/// Van tegenstanders staat hier alleen het aantal kaarten, zodat een gepakte kaart niet kan uitlekken.
struct TableCards: Equatable {
    struct Laid: Equatable {
        let id: Int
        /// Van links naar rechts, zoals ze op tafel liggen.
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
    /// Het aantal kaarten per speler; jijzelf op plek 0.
    var counts: [Int]

    /// Elke kaart die jij ziet, met zijn plek.
    private var visible: [(card: Card, place: CardPlace)] {
        hand.map { ($0, .hand) } + staged.map { ($0, .staged) }
            + melds.flatMap { meld in meld.cards.map { ($0, .meld(meld.id)) } }
            + discard.map { ($0, .discard) }
    }

    /// Welke kaarten bewogen om van `old` naar deze toestand te komen. Leeg bij een ander spel of een andere ronde.
    func moves(since old: TableCards) -> [CardMove] {
        guard old != self, old.game == game, old.round == round, old.counts.count == counts.count else { return [] }
        let before = Dictionary(old.visible.map { ($0.card.id, $0.place) }, uniquingKeysWith: { a, _ in a })
        let after = Set(visible.map(\.card.id))
        let oldTop = old.discard.last?.id
        let stockChanged = old.stock != stock || old.discard.map(\.id) != discard.map(\.id)
        let seats = counts.indices.dropFirst()
        /// Kaarten die een tegenstander erbij kreeg zonder dat er een zichtbare kaart naar hem toe ging.
        var drawn = zip(counts, old.counts).map { $0 - $1 }
        var moves: [CardMove] = []

        for (card, place) in visible {
            if var from = before[card.id] {
                guard from != place else { continue }
                // Onder de bovenste aflegkaart vandaan kan alleen via opnieuw schudden.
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
                // Online zijn je kaarten na uitkomen al uit je hand voordat de gastheer ze op tafel legt.
                moves.append(CardMove(card: card, from: .hand, to: place))
            }
        }

        // Zichtbare kaarten die verdwenen: een tegenstander nam ze op hand.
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

        // Eerst pakken, dan de tafel, dan afleggen. Alleen de bestemming telt, zodat de kaarten van een combinatie
        // bij elkaar blijven, van links naar rechts.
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

    /// Het uitdelen van deze ronde, kaart voor kaart langs de spelers en als laatste de eerste aflegkaart.
    /// Nil als er al gespeeld is: dan valt er niets meer uit te delen.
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
        /// De kaarten zoals ze liggen, van links naar rechts; `cards` staat in de volgorde waarin ze gekozen zijn.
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
