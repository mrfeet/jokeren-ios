import Testing
@testable import Jokeren

/// Welke combinaties op tafel oplichten bij de gekozen handkaarten.
@MainActor
@Suite(.serialized)
struct HighlightTests {
    private func table(hand: String, opened: Bool = true, phase: Phase = .play) -> Game {
        makeGame(
            hands: [cards(hand)],
            melds: [
                meld("5H 6H 7H", id: 1, from: 500),
                meld("9S 9H 9D", id: 2, from: 510),
                meld("2C * 4C", id: 3, from: 520),
            ],
            opened: [opened],
            phase: phase
        )
    }

    private func fitting(_ game: Game) -> [Int] { game.melds.filter(game.selectionFits).map(\.id) }
    private func swappable(_ game: Game) -> [Int] { game.melds.filter { !game.swappableJokers(in: $0).isEmpty }.map(\.id) }

    @Test func onlyFittingMeldsLightUp() {
        let game = table(hand: "8H 9C 5C HS 3C")
        #expect(fitting(game).isEmpty)
        game.select("8H")
        #expect(fitting(game) == [1])
        #expect(swappable(game).isEmpty)
        game.select("9C")
        #expect(fitting(game) == [2])
        game.select("5C")
        #expect(fitting(game) == [3])
        #expect(swappable(game).isEmpty)
        game.select("HS")
        #expect(fitting(game).isEmpty)
        #expect(swappable(game).isEmpty)
    }

    @Test func jokerLightsUpOnlyForTheCardItStandsFor() {
        let game = table(hand: "3C 3H 8S")
        game.select("3C")
        #expect(swappable(game) == [3])
        game.select("3H")
        #expect(swappable(game).isEmpty)
    }

    @Test func setJokerFollowsTheSuitRule() throws {
        let set = meld("9S 9H *", id: 1)
        let game = makeGame(hands: [cards("9D 9C 8S")], melds: [set], opened: [true], phase: .play)
        let joker = try #require(set.info.layout.first { $0.card.isJoker })
        let chosen = joker.suit == .diamonds ? "9D" : "9C"
        let other = joker.suit == .diamonds ? "9C" : "9D"
        game.select(other)
        #expect(swappable(game) == [1])
        game.exactSetSwap = true
        #expect(swappable(game).isEmpty)
        game.select(chosen)
        #expect(swappable(game) == [1])
    }

    @Test func severalCardsMustFitTogether() {
        let game = table(hand: "8H 9H 9C 2S")
        game.select("8H 9H")
        #expect(fitting(game) == [1])
        game.select("9H")
        #expect(fitting(game).isEmpty)
        game.select("8H 9C")
        #expect(fitting(game).isEmpty)
    }

    @Test func nothingLightsUpWhenYouMayNotLayOff() {
        for game in [table(hand: "8H 2S 3C", opened: false), table(hand: "8H 2S 3C", phase: .draw)] {
            game.select("8H")
            #expect(fitting(game).isEmpty)
            game.select("3C")
            #expect(swappable(game).isEmpty)
        }
    }
}
