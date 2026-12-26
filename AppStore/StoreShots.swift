import SwiftUI

// The scenes in the App Store screenshots. Not part of the app: `capture.sh` copies this file into a temporary
// copy of the project, builds that as a release and starts it with `-shot <scene>`.
// The screens are the real ones; only the cards on the table are chosen.

/// Which scene to show.
enum StoreShot: String {
    case table, goDown, fits, joker, online, setup, rules, win, art

    static var asked: StoreShot? { UserDefaults.standard.string(forKey: "shot").flatMap(Self.init) }
}

struct StoreShotView: View {
    let shot: StoreShot
    @State private var game: Game
    @State private var online: OnlineSession?
    @State private var sheet = false

    init(shot: StoreShot) {
        self.shot = shot
        // Large cards are easier to see in the small pictures of the store.
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        UserDefaults.standard.set((isPad ? DisplaySize.extraLarge : .normal).rawValue, forKey: DisplaySize.settingKey)
        if shot == .setup {
            let name = Language.current == .dutch ? "Bij oma" : "At Grandma's"
            let set = SavedRuleSet(name: name, minOpen: 40, endScore: 200, jokerToHand: true, exactSetSwap: false,
                                   freeSingleDiscard: true, hints: true)
            UserDefaults.standard.set(SavedRuleSet.encodeList([set]), forKey: OptionKey.savedRuleSets)
        }
        _game = State(initialValue: StoreGames.game(shot))
        _online = State(initialValue: shot == .online ? OnlineSession() : nil)
    }

    var body: some View {
        switch shot {
        case .art:
            Color.black.task { StoreArt.write() }
        case .setup, .rules:
            // On the iPhone these fill the screen, on the iPad they lie over the table, as in the app.
            ContentView(game: game)
                .sheet(isPresented: $sheet) {
                    if shot == .setup { StoreRuleSet() } else { RulesView(minOpen: 30) }
                }
                .task { sheet = true }
        default:
            ContentView(game: game, online: online)
                // The fireworks are then one still picture of the finale.
                .environment(\._accessibilityReduceMotion, true)
        }
    }
}

/// The screen New game with Rules opened.
private struct StoreRuleSet: View {
    @State private var path = [0]

    var body: some View {
        NavigationStack(path: $path) {
            Color.clear.navigationTitle(L.newGame).navigationDestination(for: Int.self) { _ in
                Form { GameOptionsForm() }.navigationTitle(L.ruleSet)
            }
        }
    }
}

@MainActor
enum StoreGames {
    /// Deals from two decks and four jokers, so that no card is on the table twice.
    private struct Deck {
        var cards = Dictionary(uniqueKeysWithValues: makeDeck().map { ($0.id, $0) })

        /// "10H 5S *" and so on: rank and suit, or * for a joker.
        mutating func take(_ text: String) -> [Card] {
            text.split(separator: " ").map { word in
                let suits: [Character: Suit] = ["S": .spades, "H": .hearts, "D": .diamonds, "C": .clubs]
                let suit = suits[word.last!]
                let rank = suit == nil ? 0 : Int(word.dropLast())!
                let card = cards.values.filter { $0.suit == suit && $0.rank == rank }.min { $0.id < $1.id }!
                cards[card.id] = nil
                return card
            }
        }

        mutating func take(_ count: Int) -> [Card] {
            let some = cards.values.sorted { $0.id < $1.id }.shuffled().prefix(count)
            for card in some { cards[card.id] = nil }
            return Array(some)
        }
    }

    static func game(_ shot: StoreShot) -> Game {
        switch shot {
        case .goDown:
            let g = table(hand: "3C 5D 6D 7D 8D 9S 10H 11S 12S 12H 12D 13C 2H", draws: "4S",
                          melds: [(1, "9S 9H 9D"), (2, "3H 4H 5H 6H"), (1, "10D 11D 12D"), (1, "1S 2S 3S")],
                          opponents: [4, 9], scores: [12, 31, 8], round: 2, discard: "6C 11D 7S", opened: false)
            stage(g, [("5D 6D 7D 8D")])
            stage(g, [("12S 12H 12D")])
            return g
        case .fits:
            let g = table(hand: "8H 2C 3S 9C 11D 13D", draws: "6S",
                          melds: [(0, "4H 5H 6H 7H"), (1, "9S 9H 9D"), (2, "10C 11C * 13C"), (0, "1S 1H 1D"),
                                  (1, "3D 4D 5D"), (2, "6S 6D 6C"), (1, "11S 12S 13S")],
                          opponents: [4, 6], scores: [24, 40, 17], round: 3, discard: "4D 7C 2S 12H", opened: true)
            select(g, "8H")
            return g
        case .joker:
            let g = table(hand: "12C 3D 4D 7S 8S 13S", draws: "2D",
                          melds: [(2, "10C 11C * 13C"), (0, "5S 5H 5D"), (1, "6H 7H 8H 9H"), (0, "1C 2C 3C 4C"),
                                  (1, "8S 8D 8C"), (2, "9S 10S 11S")],
                          opponents: [6, 6], scores: [24, 40, 17], round: 4, discard: "9D 10H 6C", opened: true)
            select(g, "12C")
            return g
        case .online:
            let g = table(hand: "3H 4H 5H 9S 10D 12S 13H", draws: "6H",
                          melds: [(2, "7S 8S 9S 10S"), (1, "13S 13D 13C"), (0, "2D 3D 4D"), (3, "8C 8D 8H"),
                                  (1, "5C 6C 7C 8C"), (0, "11S 11D 11C"), (2, "1H 1D 1C")],
                          opponents: [6, 6, 10], scores: [18, 22, 9, 35], round: 3, discard: "12D 5C 11H", opened: true)
            let names = Language.current == .dutch ? ["Sanne", "Joris", "Emma"] : ["Emily", "Jack", "Olivia"]
            for (i, name) in names.enumerated() {
                g.players[i + 1].displayName = name
                g.players[i + 1].onlineStatus = .human
            }
            for i in g.melds.indices where g.melds[i].ownerID > 0 { g.melds[i].ownerName = names[g.melds[i].ownerID - 1] }
            for word in ["3H", "4H", "5H", "6H"] { select(g, word) }
            return g
        case .win:
            let g = table(hand: "3H", draws: nil,
                          melds: [(0, "4H 5H 6H 7H"), (1, "9S 9H 9D"), (2, "10C 11C * 13C"), (0, "2S 2D 2C"),
                                  (1, "5D 6D 7D"), (2, "1S 2S 3S"), (0, "10S 10H 10D"), (0, "11S 11H 11D")],
                          opponents: [4, 6], scores: [41, 104, 77], round: 6, discard: "4D 7C 8S", opened: true)
            g.players[0].hand = []
            g.phase = .roundOver
            g.finished = true
            g.message = ""
            g.roundResult = RoundResult(
                winnerName: L.you, humanWon: true,
                rows: [.init(id: 0, name: L.you, points: 0, total: 41),
                       .init(id: 1, name: L.playerNames[1], points: 32, total: 104),
                       .init(id: 2, name: L.playerNames[2], points: 18, total: 77)],
                gameOver: true, champions: [L.you], humanSoleChampion: true, winner: 0, stuck: nil)
            return g
        default:
            return table(hand: "3S 4S 8H 11D 12H *", draws: nil,
                         melds: [(0, "5C 6C 7C 8C"), (1, "13S 13H 13D"), (2, "3D 4D 5D 6D"), (1, "9H 10H 11H"),
                                 (0, "10S 10H 10C"), (2, "1S 1H 1D 1C"), (1, "2C 3C 4C")],
                         opponents: [4, 5], scores: [16, 29, 21], round: 2, discard: "2H 6S 5S", opened: true)
        }
    }

    /// A game with you to move. With `draws` you have just drawn that card from the draw pile.
    private static func table(hand: String, draws: String?, melds: [(owner: Int, cards: String)], opponents: [Int],
                              scores: [Int], round: Int, discard: String, opened: Bool) -> Game {
        var deck = Deck()
        let g = Game()
        g.players = scores.enumerated().map { Player(id: $0.offset, isHuman: $0.offset == 0, score: $0.element) }
        g.melds = melds.enumerated().map { index, meld in
            let cards = deck.take(meld.cards)
            g.players[meld.owner].opened = true
            return Meld(id: index, ownerID: meld.owner, cards: cards, info: analyze(cards)!)
        }
        g.players[0].opened = opened
        g.players[0].hand = deck.take(hand)
        g.discard = deck.take(discard)
        let next = draws.map { deck.take($0) } ?? []
        for (i, count) in opponents.enumerated() { g.players[i + 1].hand = deck.take(count) }
        g.stock = deck.take(34 + round) + next
        g.round = round
        g.stockDrawn = true
        g.started = true
        g.current = 0
        g.phase = .draw
        g.refreshMessage()
        if draws != nil { g.humanDraw(fromDiscard: false) }
        g.sortHand(bySuit: true)
        return g
    }

    private static func select(_ g: Game, _ word: String) {
        var fresh = Deck()
        let wanted = fresh.take(word)[0]
        g.toggle(g.players[0].hand.first { $0.suit == wanted.suit && $0.rank == wanted.rank }!)
    }

    private static func stage(_ g: Game, _ melds: [String]) {
        for meld in melds {
            for word in meld.split(separator: " ") { select(g, String(word)) }
            g.humanMeld()
        }
    }
}

/// Writes loose cards as large transparent PNG files to Documents, for the header and the search results image.
@MainActor
enum StoreArt {
    static func write() {
        let folder = URL.documentsDirectory
        let cards: [(String, Card)] = [
            ("7H", Card(id: 0, suit: .hearts, rank: 7)), ("8H", Card(id: 1, suit: .hearts, rank: 8)),
            ("9H", Card(id: 2, suit: .hearts, rank: 9)), ("10H", Card(id: 3, suit: .hearts, rank: 10)),
            ("AS", Card(id: 4, suit: .spades, rank: 1)), ("AH", Card(id: 5, suit: .hearts, rank: 1)),
            ("AD", Card(id: 6, suit: .diamonds, rank: 1)), ("AC", Card(id: 7, suit: .clubs, rank: 1)),
            ("joker", Card(id: 8, suit: nil, rank: 0)),
        ]
        for (name, card) in cards { save(CardView(card: card, width: 240), folder.appending(path: "card-\(name).png")) }
        for style in CardBackStyle.allCases {
            save(CardBack(width: 240, style: style), folder.appending(path: "back-\(style.rawValue).png"))
        }
        try? Data().write(to: folder.appending(path: "done"))
    }

    private static func save(_ view: some View, _ url: URL) {
        let renderer = ImageRenderer(content: view.padding(6))
        renderer.scale = 5
        try? renderer.uiImage?.pngData()?.write(to: url)
    }
}
