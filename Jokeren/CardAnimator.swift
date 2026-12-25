import CoreGraphics
import Foundation
import Observation

/// A card that is on its way.
struct CardFlight: Identifiable {
    let id: Int
    let move: CardMove
    /// Where the card was when the move happened.
    let origin: CGRect
    let start: Date
    let duration: Double
    var end: Date { start.addingTimeInterval(duration) }

    /// From 0 (departure) to 1 (arrival), with a gentle start and end.
    func progress(at date: Date) -> Double {
        guard duration > 0 else { return 1 }
        let t = min(max(date.timeIntervalSince(start) / duration, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// Makes cards fly across the game table. Only follows the game: a move is already done before its card departs.
/// A card that is still on its way stays hidden at its destination.
@MainActor
@Observable
final class CardAnimator {
    private(set) var flights: [CardFlight] = []
    /// The meld that cards are currently heading to, so that the table can scroll to it.
    private(set) var focus: Focus?
    struct Focus: Equatable { let meld: Int, flight: Int }

    struct Spot: Hashable {
        let place: CardPlace
        var card: Int?
    }
    /// Where everything is on screen right now. Not observed: `CardFlightLayer` reads this again every frame.
    @ObservationIgnored private var frames: [Spot: CGRect] = [:]
    /// The last spot of your own cards, in your hand or staged.
    @ObservationIgnored private var mine: [Int: CGRect] = [:]
    /// The visible part of the table; a meld may be scrolled out of it.
    @ObservationIgnored var tableArea: CGRect?

    @ObservationIgnored private var last: TableCards?
    @ObservationIgnored private var nextID = 0
    @ObservationIgnored private var busyUntil = Date.distantPast
    @ObservationIgnored private var cleanup: Task<Void, Never>?
    @ObservationIgnored private weak var game: Game?

    // MARK: Following the game

    /// Starts following `game`. A round that has just begun is dealt; a resumed game is not.
    func attach(_ game: Game, speed: CardAnimation) {
        detach()
        self.game = game
        game.waitForAnimations = { [weak self] in await self?.idle() }
        update(speed)
    }

    /// The table is off screen: nobody has to wait for an animation any more.
    func detach() {
        game?.waitForAnimations = nil
        game = nil
        last = nil
        cancel()
    }

    /// Everything is in place immediately.
    func cancel() {
        cleanup?.cancel()
        cleanup = nil
        if !flights.isEmpty { flights = [] }
        busyUntil = .distantPast
    }

    /// The table changed: let the cards that moved fly.
    func update(_ speed: CardAnimation, now: Date = Date()) {
        guard let game else { return }
        let new = game.tableCards
        let old = last
        last = new
        let freshDeal = game.freshDeal
        game.freshDeal = false
        guard speed != .none else { return cancel() }
        if freshDeal, let deal = new.deal {
            cancel()
            add(deal, start: now.addingTimeInterval(speed.dealDelay), duration: speed.duration,
                stagger: speed.dealStagger(count: deal.count), rest: speed.rest, now: now)
            return
        }
        guard let old, old.game == new.game, old.round == new.round else { return cancel() }
        let moves = new.moves(since: old)
        guard !moves.isEmpty else { return }

        var start = now
        var duration = speed.duration
        if moves.contains(where: \.isMine) {
            // You never have to wait: whatever still had to depart is in place immediately.
            flights.removeAll { $0.start > now }
        } else if let end = flights.map(\.end).max(), end > now {
            // Online, a move can arrive while the previous one is still moving: it joins the back of the queue.
            start = end
            // If that makes the table fall behind, things go faster.
            if end.timeIntervalSince(now) > duration { duration = CardAnimation.fast.duration }
        }
        let stagger = moves.count > 1 ? min(speed.stagger(count: moves.count), duration) : 0
        add(moves, start: start, duration: duration, stagger: stagger, rest: speed.rest, now: now)
    }

    private func add(_ moves: [CardMove], start: Date, duration: Double, stagger: Double, rest: Double, now: Date) {
        var all = flights
        for (i, move) in moves.enumerated() {
            var origin = originFrame(of: move)
            if move.isMine, let card = move.card, let current = all.first(where: { $0.move.card?.id == card.id }) {
                // The card was still on its way: continue from where it is now.
                origin = frame(of: current, at: now)
                all.removeAll { $0.move.card?.id == card.id }
            }
            guard let origin else { continue }
            nextID += 1
            all.append(CardFlight(id: nextID, move: move, origin: origin,
                                  start: start.addingTimeInterval(Double(i) * stagger), duration: duration))
            if case .meld(let id) = move.to { focus = Focus(meld: id, flight: nextID) }
        }
        flights = all
        busyUntil = (all.map(\.end).max() ?? now).addingTimeInterval(rest)
        scheduleCleanup()
    }

    /// Removes cards that have arrived; they then become visible at their destination.
    private func scheduleCleanup() {
        cleanup?.cancel()
        cleanup = Task { [weak self] in
            while let next = self?.flights.map(\.end).min() {
                do { try await Task.sleep(for: .seconds(max(0, next.timeIntervalSinceNow))) } catch { return }
                let now = Date()
                if self?.flights.contains(where: { $0.end <= now }) == true { self?.flights.removeAll { $0.end <= now } }
            }
        }
    }

    /// Waits until all cards are in place. Always returns, even if the table goes off screen in the meantime.
    func idle() async {
        while busyUntil > Date() {
            do { try await Task.sleep(for: .seconds(max(0.01, busyUntil.timeIntervalSinceNow))) } catch { return }
        }
    }

    // MARK: What the table shows

    /// The card is still on its way to this spot.
    func isArriving(_ card: Int, at place: CardPlace) -> Bool {
        flights.contains { $0.move.to == place && $0.move.card?.id == card }
    }

    /// How many cards are still on their way to an opponent's hand.
    func arriving(atSeat seat: Int) -> Int { flights.filter { $0.move.to == .seat(seat) }.count }

    // MARK: Spots on screen

    func setFrame(_ rect: CGRect, for spot: Spot) {
        frames[spot] = rect
        if let card = spot.card, spot.place == .hand || spot.place == .staged { mine[card] = rect }
    }

    private func spot(_ place: CardPlace, _ card: Card?) -> CGRect? {
        switch place {
        case .stock, .discard, .seat: return frames[Spot(place: place)]
        case .hand, .staged, .meld: return card.flatMap { frames[Spot(place: place, card: $0.id)] }
        }
    }

    private func originFrame(of move: CardMove) -> CGRect? {
        if move.from == .hand || move.from == .staged, let card = move.card, let rect = mine[card.id] { return rect }
        return spot(move.from, move.card).map { visible($0, at: move.from) }
    }

    /// A meld outside the visible part of the table: fly to its edge.
    private func visible(_ rect: CGRect, at place: CardPlace) -> CGRect {
        guard case .meld = place, let area = tableArea, area.width > rect.width, area.height > rect.height else { return rect }
        return CGRect(x: min(max(rect.minX, area.minX), area.maxX - rect.width),
                      y: min(max(rect.minY, area.minY), area.maxY - rect.height),
                      width: rect.width, height: rect.height)
    }

    /// Where the card is at this moment.
    func frame(of flight: CardFlight, at date: Date) -> CGRect {
        let from = flight.origin
        guard let to = spot(flight.move.to, flight.move.card).map({ visible($0, at: flight.move.to) }) else { return from }
        let p = flight.progress(at: date)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * p }
        return CGRect(x: mix(from.minX, to.minX), y: mix(from.minY, to.minY),
                      width: mix(from.width, to.width), height: mix(from.height, to.height))
    }
}
