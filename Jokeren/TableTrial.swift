#if DEBUG
import SwiftUI

/// Trial for telling the piles and the table apart. Pick a style with the launch argument `-tableTrial <n>`.
/// To be removed once a style has been chosen.
enum TableTrial: Int {
    /// The look without any change.
    case current = 0
    /// The piles in a wooden area, the melds in an area of their own titled "Tafel".
    case areas = 1
    /// Only a dividing line and more space.
    case divider = 3

    static var style: TableTrial { TableTrial(rawValue: UserDefaults.standard.integer(forKey: "tableTrial")) ?? .current }

    /// The width of a narrower iPhone to imitate (`-trialWidth 375`), nil for the full screen.
    static var width: CGFloat? {
        let width = UserDefaults.standard.double(forKey: "trialWidth")
        return width > 0 ? width : nil
    }

    /// The example game, if asked for with `-trialGame YES`. It is not in the store, so it is never saved.
    @MainActor static let game: Game? = UserDefaults.standard.bool(forKey: "trialGame") ? makeGame() : nil

    @MainActor private static func makeGame() -> Game {
        var id = 0
        func cards(_ spec: String) -> [Card] {
            spec.split(separator: " ").map { token in
                defer { id += 1 }
                guard token != "*" else { return Card(id: id, suit: nil, rank: 0) }
                let suits: [Character: Suit] = ["S": .spades, "H": .hearts, "D": .diamonds, "C": .clubs]
                return Card(id: id, suit: suits[token.last!], rank: Int(token.dropLast())!)
            }
        }
        let game = Game()
        let hands = ["3S 4S 9H 12H 6D 13D 2C 8C", "1S 5D 7D 9C 10C 11H", "2H 2D 4C 10S 12D 13S 6H"]
        game.players = hands.enumerated().map { index, hand in
            var player = Player(id: index, isHuman: index == 0)
            player.hand = cards(hand)
            player.opened = true
            player.score = [24, 41, 17][index]
            return player
        }
        let melds = [(0, "7S 7H 7C"), (1, "10H 11H 12H"), (2, "4D 5D 6D"), (0, "13S 13H 13C"), (1, "3C 4C * 6C"),
                     (2, "9S 9D 9C")]
        game.melds = melds.enumerated().map { index, meld in
            let cards = cards(meld.1)
            return Meld(id: index, ownerID: meld.0, cards: cards, info: analyze(cards)!)
        }
        game.discard = cards("5S 11D 8H")
        game.stock = cards(Array(repeating: "2S", count: 47).joined(separator: " "))
        game.started = true
        game.round = 3
        game.current = 0
        game.phase = .play
        game.hints = false
        game.refreshMessage()
        return game
    }
}

extension View {
    /// The wooden area below the piles.
    func woodenArea() -> some View {
        padding(.horizontal, 4)
            .padding(.vertical, 8)
            .background(LinearGradient(colors: [Color(red: 0.50, green: 0.32, blue: 0.18), Color(red: 0.36, green: 0.21, blue: 0.11)],
                                       startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.70, green: 0.49, blue: 0.29), lineWidth: 1))
    }
}
#endif
