import SwiftUI

// The game option "Hints": what lights up on the table, and what wiggles when you have done nothing for a while.

/// What you can do now, as the parts of the table that wiggle.
struct TurnHint: Equatable {
    enum Button { case layMeld, goDown, discard, putDiscardBack, undoSwap }

    /// The draw pile and the discard pile: you still have to draw.
    var piles = false
    /// Cards in your hand that you can lay together, or one card that you can lay off or swap.
    var cards: Set<Int> = []
    /// The melds on the table where those cards can go.
    var melds: Set<Int> = []
    var button: Button?

    /// How long you have to do nothing before the hint comes.
    static let delay = Duration.seconds(20)
    /// The time between two wiggles.
    static let interval = Duration.seconds(3)
}

extension Game {
    /// Whether this meld gets a gold border for the selected cards. Without hints that is every meld.
    func lightsUp(_ meld: Meld) -> Bool {
        hints ? selectionFits(meld) : canPlay && me.opened && !selected.isEmpty
    }

    /// The jokers in this meld with a purple border. Without hints that is every joker, for one selected card.
    func litJokers(in meld: Meld) -> Set<Int> {
        guard !hints else { return swappableJokers(in: meld) }
        guard canPlay, me.opened, selected.count == 1 else { return [] }
        return Set(meld.cards.filter(\.isJoker).map(\.id))
    }

    /// The next thing you can do in your turn; nil without hints or when it is not your turn.
    var turnHint: TurnHint? {
        guard hints, isMyTurn else { return nil }
        if phase == .draw { return TurnHint(piles: true) }
        // The selected cards are already a meld: only the button is left.
        if selectionInfo != nil, layingProblem(0, selected) == nil { return TurnHint(button: .layMeld) }
        return me.opened ? hintAfterGoingDown : hintBeforeGoingDown
    }

    /// A card in your hand that has to go to the table this turn: the taken discard or a swapped joker.
    private var cardToPlace: Card? {
        if tookCardPending, let card = me.hand.first(where: { $0.id == tookID }) { return card }
        guard swappedJokerPending else { return nil }
        return me.hand.first { card in swaps.contains { $0.jokerID == card.id } }
    }

    /// Your hand with `card` in front, so that the search prefers it over an equal card from the other deck.
    private func hand(startingWith card: Card?) -> [Card] {
        guard let card else { return me.hand }
        return [card] + me.hand.filter { $0.id != card.id }
    }

    private var hintBeforeGoingDown: TurnHint {
        if stagedTotal >= minOpen { return TurnHint(button: .goDown) }
        let must = cardToPlace
        let found = leavingDiscard(bestMelds(in: hand(startingWith: must)), of: me.hand, using: must, keep: cardsToKeep)
        if stagedTotal + found.reduce(0, { $0 + $1.value }) >= minOpen,
           layingProblem(0, Set(found.flatMap(\.cards).map(\.id))) == nil {
            let withMust = must.flatMap { must in found.first { $0.cards.contains(must) } }
            // The taken card can also be laid off or swapped after going down.
            if must == nil || withMust != nil || !targets(for: must!).isEmpty, let meld = withMust ?? found.first {
                return TurnHint(cards: Set(meld.cards.map(\.id)))
            }
        }
        return TurnHint(button: tookCardPending ? .putDiscardBack : .discard)
    }

    private var hintAfterGoingDown: TurnHint {
        // You win the round by discarding your last card.
        if me.hand.count == 1, cardToPlace == nil { return TurnHint(button: .discard) }
        // Cards you have already selected, with the places where they fit.
        let fitting = melds.filter { selectionFits($0) || !swappableJokers(in: $0).isEmpty }
        if !fitting.isEmpty { return TurnHint(cards: selected, melds: Set(fitting.map(\.id))) }

        if let must = cardToPlace {
            let options = candidates(in: hand(startingWith: must)).filter { $0.cards.contains(must) }
                .flatMap { leavingDiscard([$0], of: me.hand, using: must, keep: cardsToKeep) }
            if let best = options.max(by: { $0.score < $1.score }) { return TurnHint(cards: Set(best.cards.map(\.id))) }
            let places = targets(for: must)
            if !places.isEmpty { return TurnHint(cards: [must.id], melds: places) }
            return TurnHint(button: tookCardPending ? .putDiscardBack : .undoSwap)
        }

        if let meld = leavingDiscard(findMelds(in: me.hand), of: me.hand, keep: cardsToKeep).first {
            return TurnHint(cards: Set(meld.cards.map(\.id)))
        }
        // Like the computer: keep a joker, until you have too few cards left for a new meld and a discard.
        for card in me.hand where !card.isJoker || me.hand.count <= 3 {
            let places = targets(for: card)
            if !places.isEmpty { return TurnHint(cards: [card.id], melds: places) }
        }
        return TurnHint(button: .discard)
    }

    /// The melds on the table where you can lay off this card or swap it for a joker. Before going down: where you can
    /// do that right after it, in the same turn.
    private func targets(for card: Card) -> Set<Int> {
        Set(melds.filter { meld in
            guard me.opened ? mayChange(0, meld) : !layOffNextTurn else { return false }
            if layingProblem(0, [card.id]) == nil, analyze(meld.cards + [card]) != nil { return true }
            // If the joker has to go back to the table, swapping may lead nowhere: do not suggest it.
            return jokerToHand && meld.info.layout.contains { canSwap(meld, $0, with: card) }
        }.map(\.id))
    }
}

// MARK: - Wiggling

/// Turns a view back and forth a few times each time `progress` goes up by one; at a whole number it is at rest.
/// With Reduce Motion the view dims briefly instead.
struct Wiggle: ViewModifier, Animatable {
    var progress: Double
    let degrees: Double
    let still: Bool

    /// How many times the view swings back and forth, and how long that takes in seconds.
    /// The sound follows the swings: after a change here, also change `Sound/make_wiggle.py`.
    static let swings = 5.0
    static let duration = 1.3

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        // `progress` is already animated. Without nil here SwiftUI animates the angle once more on its way
        // to every new value, which flattens the swings to almost nothing.
        content.animation(nil) {
            $0.rotationEffect(.degrees(still ? 0 : degrees * sin(progress * 2 * Self.swings * .pi)))
                .opacity(still ? 1 - 0.5 * pow(sin(progress * .pi), 2) : 1)
        }
    }
}

private struct WiggleOnHint: ViewModifier {
    let count: Int
    let degrees: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // Only the wiggle itself: other changes of the view keep their own animation, and stopping is immediate.
        content.animation(count > 0 ? .linear(duration: Wiggle.duration) : nil) {
            $0.modifier(Wiggle(progress: Double(count), degrees: degrees, still: reduceMotion))
        }
    }
}

extension View {
    /// Wiggles each time `count` goes up; 0 = at rest.
    func wiggle(_ count: Int, degrees: Double = 4) -> some View {
        modifier(WiggleOnHint(count: count, degrees: degrees))
    }

    /// A button below your hand that a hint can point to (and scroll to).
    func hintedButton(_ button: TurnHint.Button, _ count: Int) -> some View {
        wiggle(count, degrees: 3).lessonSpot(.button(button)).id(button)
    }
}
