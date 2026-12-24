import SwiftUI

/// Naam van het coördinatenstelsel van de speeltafel.
private let tableSpace = "table"

extension EnvironmentValues {
    /// De animaties van de speeltafel; nil buiten de tafel.
    @Entry var cardAnimator: CardAnimator?
}

/// Meldt waar deze plek op het scherm staat, en verbergt een kaart die er nog naartoe onderweg is.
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
    /// Deze view is een plek waar kaarten van en naar vliegen (`place` nil = doet niet mee).
    func cardSpot(_ place: CardPlace?, card: Card? = nil) -> some View {
        modifier(CardSpot(place: place, card: card?.id))
    }

    /// Dit is het zichtbare deel van de tafel met combinaties.
    func cardTableArea(_ animator: CardAnimator) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named(tableSpace)) } action: { animator.tableArea = $0 }
    }

    /// De speeltafel, met daarboven de kaarten die onderweg zijn.
    func cardFlights(_ animator: CardAnimator) -> some View {
        overlay { CardFlightLayer(animator: animator) }
            .environment(\.cardAnimator, animator)
            .coordinateSpace(.named(tableSpace))
    }
}

/// De kaarten die onderweg zijn, boven alles op tafel (ook boven de delen die kunnen scrollen).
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
                            // Een kaart die nog op de gedekte stapel ligt, hoef je niet te zien.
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
    /// Vaste tekengrootte; de kaart wordt geschaald, zodat de tekst niet elk beeld opnieuw gezet hoeft te worden.
    private let width: CGFloat = 66

    var body: some View {
        // Een kaart die open aankomt, draait halverwege om.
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
