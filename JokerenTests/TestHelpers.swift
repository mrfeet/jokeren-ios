@testable import Jokeren

/// Creates cards from a short notation, for example `"5H 6H 7H * AS"`.
/// Rank: A, 2–10, B (jack), V (queen), H (king). Suit: S ♠, H ♥, D ♦, C ♣. `*` is a joker.
/// Every card gets its own id starting at `base`, so that two equal cards (two decks) differ.
func cards(_ spec: String, from base: Int = 0) -> [Card] {
    spec.split(separator: " ").enumerated().map { offset, token in
        let id = base + offset
        if token == "*" { return Card(id: id, suit: nil, rank: 0) }
        let suitChar = token.last!
        let rankText = token.dropLast()
        let suit: Suit
        switch suitChar {
        case "S": suit = .spades
        case "H": suit = .hearts
        case "D": suit = .diamonds
        case "C": suit = .clubs
        default: fatalError("Onbekende kleur in \(token)")
        }
        let rank: Int
        switch rankText {
        case "A": rank = 1
        case "B": rank = 11
        case "V": rank = 12
        case "H": rank = 13
        default:
            guard let n = Int(rankText), (2...10).contains(n) else { fatalError("Onbekende rang in \(token)") }
            rank = n
        }
        return Card(id: id, suit: suit, rank: rank)
    }
}

/// A meld on the table.
func meld(_ spec: String, id: Int = 0, owner: Int = 1, from base: Int = 500) -> Meld {
    let cs = cards(spec, from: base)
    guard let info = analyze(cs) else { fatalError("Ongeldige combinatie in test: \(spec)") }
    return Meld(id: id, ownerID: owner, cards: cs, info: info)
}

/// A game in a known state, without dealing and without starting a computer turn.
/// Player 0 is always the human and it is their turn.
@MainActor
func makeGame(
    hands: [[Card]],
    stock: [Card] = [],
    discard: [Card] = [],
    melds: [Meld] = [],
    opened: [Bool] = [],
    phase: Phase = .draw,
    minOpen: Int = 30,
    endScore: Int = 100
) -> Game {
    Language.current = .dutch
    let game = Game()
    game.players = hands.enumerated().map { index, hand in
        var player = Player(id: index, isHuman: index == 0)
        player.hand = hand
        player.opened = index < opened.count ? opened[index] : false
        return player
    }
    game.stock = stock
    game.discard = discard
    game.melds = melds
    game.started = true
    game.current = 0
    game.phase = phase
    game.minOpen = minOpen
    game.endScore = endScore
    game.aiPauseScale = 0
    return game
}

extension Game {
    /// Selects cards in the hand of player 0 by name, for example `"5H 6H"`.
    func select(_ names: String) {
        selected = []
        for name in names.split(separator: " ") {
            let wanted = cards(String(name))[0]
            guard let card = players[0].hand.first(where: {
                $0.isJoker ? wanted.isJoker : ($0.suit == wanted.suit && $0.rank == wanted.rank)
            }) else { fatalError("\(name) zit niet in de hand") }
            selected.insert(card.id)
        }
    }

    /// All cards in the game, wherever they are.
    var allCards: [Card] {
        players.flatMap(\.hand) + stock + discard + melds.flatMap(\.cards) + staged.flatMap { $0 }
    }
}
