import SwiftUI

/// Name of the coordinate space of the game table.
private let tableSpace = "table"

extension EnvironmentValues {
    /// The animations of the game table; nil outside the table.
    @Entry var cardAnimator: CardAnimator?
}

/// Reports where this spot is on screen, and hides a card that is still on its way to it.
private struct CardSpot: ViewModifier {
    let place: CardPlace?
    var card: Int?
    @Environment(\.cardAnimator) private var animator

    func body(content: Content) -> some View {
        if let animator, let place {
            content
                .opacity(card.map { animator.isArriving($0, at: place) } == true ? 0 : 1)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(tableSpace)) } action: {
                    animator.setFrame($0, for: .init(place: place, card: card))
                }
        } else {
            content
        }
    }
}

extension View {
    /// This view is a spot that cards fly to and from (`place` nil = does not take part).
    func cardSpot(_ place: CardPlace?, card: Card? = nil) -> some View {
        modifier(CardSpot(place: place, card: card?.id))
    }

    /// This is the visible part of the table with melds.
    func cardTableArea(_ animator: CardAnimator) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named(tableSpace)) } action: { animator.tableArea = $0 }
    }

    /// The game table, with the cards that are on their way above it.
    func cardFlights(_ animator: CardAnimator) -> some View {
        overlay { CardFlightLayer(animator: animator) }
            .environment(\.cardAnimator, animator)
            .coordinateSpace(.named(tableSpace))
    }
}

/// The cards that are on their way, above everything on the table (including the parts that can scroll).
private struct CardFlightLayer: View {
    let animator: CardAnimator

    var body: some View {
        ZStack {
            Color.clear
            if !animator.flights.isEmpty {
                TimelineView(.animation) { context in
                    ZStack {
                        Color.clear
                        ForEach(animator.flights) { flight in
                            // A card that is still on the draw pile does not need to be visible.
                            if flight.start <= context.date || flight.move.from != .stock {
                                FlyingCard(move: flight.move, progress: flight.progress(at: context.date),
                                           rect: animator.frame(of: flight, at: context.date))
                            }
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FlyingCard: View {
    let move: CardMove
    let progress: Double
    let rect: CGRect
    /// Fixed drawing size; the card is scaled, so that the text does not have to be laid out again every frame.
    private let width: CGFloat = 66

    var body: some View {
        // A card that arrives face up turns over halfway.
        let flips = move.startsFaceDown && !move.endsFaceDown
        let turn = flips ? min(max((progress - 0.3) / 0.4, 0), 1) : 1
        let faceDown = move.endsFaceDown || (flips && turn < 0.5)
        let scale = rect.width / width * (1 + 0.12 * sin(progress * .pi))
        Group {
            if let card = move.card, !faceDown {
                CardView(card: card, width: width)
            } else {
                CardBack(width: width)
            }
        }
        .scaleEffect(x: scale * max(abs(cos(turn * .pi)), 0.03), y: scale)
        .shadow(color: .black.opacity(0.35), radius: 6 * sin(progress * .pi), y: 4 * sin(progress * .pi))
        .position(x: rect.midX, y: rect.midY)
    }
}
