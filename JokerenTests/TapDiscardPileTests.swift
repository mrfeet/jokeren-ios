import Testing
@testable import Jokeren

/// A tap on the discard pile draws from it, or discards the selected card.
@MainActor
@Suite(.serialized)
struct TapDiscardPileTests {
    private final class Host: GameRemote {
        var moves: [GameMove] = []
        func send(_ move: GameMove) { moves.append(move) }
    }

    private func playing(_ hand: String) -> Game {
        makeGame(hands: [cards(hand), cards("AS", from: 90)], discard: cards("4D", from: 300), phase: .play)
    }

    @Test func discardsTheSelectedCard() {
        let game = playing("9C 5D")
        game.select("9C")
        game.tapDiscardPile()
        #expect(game.discard.map(\.id) == [300, 0])
        #expect(game.me.hand.map(\.id) == [1])
        #expect(game.current == 1)
    }

    @Test func worksOnAnEmptyPile() {
        let game = playing("9C 5D")
        game.discard = []
        game.select("9C")
        game.tapDiscardPile()
        #expect(game.discard.map(\.id) == [0])
    }

    @Test func drawsWhenYouStillHaveToDraw() {
        let game = makeGame(hands: [cards("9C 5D"), cards("AS", from: 90)], discard: cards("4D", from: 300))
        game.select("9C")
        game.tapDiscardPile()
        #expect(game.me.hand.count == 3)
        #expect(game.phase == .play)
        // A double tap does not discard the card that was selected before drawing.
        game.tapDiscardPile()
        #expect(game.me.hand.count == 3)
        #expect(game.discard.isEmpty)
        #expect(!game.warning)
    }

    @Test func nothingHappensWithoutASelectedCard() {
        let game = playing("9C 5D")
        game.tapDiscardPile()
        #expect(game.me.hand.count == 2)
        #expect(!game.warning)
    }

    @Test func severalCardsGiveAWarning() {
        let game = playing("9C 5D 2H")
        game.select("9C 5D")
        game.tapDiscardPile()
        #expect(game.me.hand.count == 3)
        #expect(game.message == L.selectOneToDiscard)
    }

    @Test func notOutsideYourTurn() {
        let game = playing("9C 5D")
        game.current = 1
        game.select("9C")
        game.tapDiscardPile()
        #expect(game.me.hand.count == 2)
        #expect(game.discard.count == 1)
    }

    @Test func takenCardMustStillBeUsed() {
        let game = makeGame(hands: [cards("9C 5D"), cards("AS", from: 90)], discard: cards("4D", from: 300))
        game.tapDiscardPile()
        game.select("9C")
        game.tapDiscardPile()
        #expect(game.me.hand.count == 3)
        #expect(game.warning)
    }

    @Test func asksToGoDownFirst() {
        let game = playing("BH VH HH 9C 5D")
        game.select("BH VH HH")
        game.humanMeld()
        game.select("9C")
        game.tapDiscardPile()
        #expect(game.askOpenFirst)
        #expect(game.discard.count == 1)
    }

    /// Online the hand only changes once the host answers; the selection must not survive the draw.
    @Test func onlineDoubleTapDoesNotDiscard() {
        let game = makeGame(hands: [cards("9C 5D"), cards("AS", from: 90)], discard: cards("4D", from: 300))
        let host = Host()
        game.remote = host
        game.select("9C")
        game.tapDiscardPile()
        game.phase = .play // the answer of the host
        game.tapDiscardPile()
        #expect(host.moves.count == 1)
    }
}
