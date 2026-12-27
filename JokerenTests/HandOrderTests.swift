import Testing
@testable import Jokeren

@Suite("Volgorde van de handkaarten")
struct HandOrderTests {
    /// The cards in the notation of `cards`, so an expected order is easy to read.
    private func names(_ hand: [Card]) -> String {
        hand.map { card in
            guard let suit = card.suit else { return "*" }
            let rank = [1: "A", 11: "B", 12: "V", 13: "H"][card.rank] ?? String(card.rank)
            return rank + ["S", "H", "D", "C"][suit.rawValue]
        }.joined(separator: " ")
    }

    private func bySuit(_ hand: String) -> String { names(cards(hand).sortedBySuit()) }
    private func byRank(_ hand: String) -> String { names(cards(hand).sortedByRank()) }

    /// How many times two cards of the same color lie side by side.
    private func clashes(_ hand: [Card]) -> Int {
        zip(hand, hand.dropFirst()).filter { a, b in a.suit!.isRed == b.suit!.isRed }.count
    }

    @Test func suitsTakeTurns() {
        #expect(bySuit("3D * 5C AS 2S 4H 3C") == "2S AS 4H 3C 5C 3D *")
    }

    @Test func threeSuitsPutTheOddOneInTheMiddle() {
        #expect(bySuit("2D 3H 4C") == "3H 4C 2D")
        #expect(bySuit("2D 3H 4S") == "3H 4S 2D")
        #expect(bySuit("2C 3S 4D") == "3S 4D 2C")
    }

    @Test func fewSuits() {
        #expect(bySuit("2H 3C") == "3C 2H")
        #expect(bySuit("2C 3S") == "3S 2C")
        #expect(bySuit("*") == "*")
        #expect(bySuit("") == "")
    }

    @Test func ranksStayInOrderWithJokersLast() {
        #expect(byRank("AS * 2H HS 10D") == "2H 10D HS AS *")
        #expect(byRank("") == "")
    }

    @Test func sameRankTakesTurns() {
        #expect(byRank("7S 7C 7H 7D") == "7S 7H 7C 7D")
        #expect(byRank("7H 7D 7C") == "7H 7C 7D")
        #expect(byRank("7S 7S 7H") == "7S 7H 7S")
    }

    @Test func nextRankFollowsThePreviousOne() {
        #expect(byRank("5S 7S 7H") == "5S 7H 7S")
        #expect(byRank("5H 7S 7H") == "5H 7S 7H")
        // The fives look ahead: the seven has to be preceded by a black card.
        #expect(byRank("5S 5H 7H") == "5H 5S 7H")
    }

    /// Compares with every possible order of equal ranks, for many small hands.
    @Test func noOrderByRankIsBetter() {
        var generator = SeededGenerator(seed: 1)
        for _ in 0..<300 {
            let deck = makeDeck().filter { !$0.isJoker && (2...4).contains($0.rank) }
            let hand = Array(deck.shuffled(using: &generator).prefix(7))
            let sorted = hand.sortedByRank()
            #expect(Set(sorted.map(\.id)) == Set(hand.map(\.id)) && sorted.count == hand.count)
            #expect(sorted.map(\.rank) == hand.map(\.rank).sorted())
            #expect(clashes(sorted) == fewestClashes(hand))
        }
    }

    /// The fewest clashes over all orders in which the ranks go up.
    private func fewestClashes(_ hand: [Card], after last: Card? = nil) -> Int {
        guard let rank = hand.map(\.rank).min() else { return 0 }
        return hand.filter { $0.rank == rank }.map { card in
            (last.map { $0.suit!.isRed == card.suit!.isRed ? 1 : 0 } ?? 0)
                + fewestClashes(hand.filter { $0.id != card.id }, after: card)
        }.min()!
    }
}
