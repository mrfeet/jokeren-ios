import Testing
@testable import Jokeren

@Suite("Combinaties zoeken voor de computer")
struct AITests {
    @Test func findsSetAndRun() {
        let found = findMelds(in: cards("9S 9H 9D 4C 5C 6C 2D"))
        #expect(found.count == 2)
        #expect(found.reduce(0) { $0 + $1.value } == 27 + 15)
    }

    @Test func meldsNeverShareCards() {
        let hand = cards("7S 7H 7D 7C 8S 9S 6S 8H 9H")
        let ids = findMelds(in: hand).flatMap { $0.cards.map(\.id) }
        #expect(ids.count == Set(ids).count)
    }

    @Test func everyFoundMeldIsValid() {
        let hand = makeDeck().prefix(20)
        for candidate in findMelds(in: Array(hand)) {
            #expect(analyze(candidate.cards) != nil)
        }
    }

    @Test func nothingInUnrelatedHand() {
        #expect(findMelds(in: cards("2S 7H BD 4C")).isEmpty)
        #expect(findMelds(in: []).isEmpty)
    }

    @Test func usesJokerToCompleteRun() {
        let found = findMelds(in: cards("5H 7H * 2C"))
        #expect(found.count == 1)
        #expect(found[0].jokers == 1)
    }

    @Test func prefersNaturalMeldsOverJokers() {
        // With the joker a set of 8s is possible, without the joker a run of 4-5-6.
        let found = findMelds(in: cards("4D 5D 6D 8S 8H *"))
        let first = found[0]
        #expect(first.jokers == 0)
    }

    @Test func findsAceHighRun() {
        let found = findMelds(in: cards("VS HS AS 3D"))
        #expect(found.count == 1)
        #expect(found[0].value == 31)
    }
}
