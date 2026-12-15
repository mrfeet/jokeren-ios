import Testing
@testable import Jokeren

@Suite("Kaarten en deck")
struct CardsTests {
    /// Deze tests controleren Nederlandse teksten, ongeacht de taal van de testmachine.
    init() { Language.current = .dutch }

    @Test func deckHas108UniqueCards() {
        let deck = makeDeck()
        #expect(deck.count == 108)
        #expect(Set(deck.map(\.id)).count == 108)
        #expect(deck.filter(\.isJoker).count == 4)
    }

    @Test func deckHasTwoOfEveryCard() {
        let deck = makeDeck()
        for suit in Suit.allCases {
            for rank in 1...13 {
                #expect(deck.filter { $0.suit == suit && $0.rank == rank }.count == 2)
            }
        }
    }

    @Test func penaltyPoints() {
        let hand = cards("* AS HH VD BC 10S 2H")
        #expect(hand.map(\.penalty) == [25, 11, 10, 10, 10, 10, 2])
    }

    @Test func dutchRankLabels() {
        #expect([1, 2, 10, 11, 12, 13, 14].map(rankLabel) == ["A", "2", "10", "B", "V", "H", "A"])
    }

    @Test func cardNames() {
        #expect(cards("VH")[0].name == "V♥")
        #expect(cards("*")[0].name == "een joker")
    }

    @Test func redSuits() {
        #expect(Suit.hearts.isRed && Suit.diamonds.isRed)
        #expect(!Suit.spades.isRed && !Suit.clubs.isRed)
    }
}
