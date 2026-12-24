import CoreGraphics
import Foundation
import Observation

/// Een kaart die onderweg is.
struct CardFlight: Identifiable {
    let id: Int
    let move: CardMove
    /// Waar de kaart lag toen de zet gebeurde.
    let origin: CGRect
    let start: Date
    let duration: Double
    var end: Date { start.addingTimeInterval(duration) }

    /// Van 0 (vertrek) tot 1 (aankomst), met een rustig begin en einde.
    func progress(at date: Date) -> Double {
        guard duration > 0 else { return 1 }
        let t = min(max(date.timeIntervalSince(start) / duration, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// Laat kaarten over de speeltafel vliegen. Volgt het spel alleen: een zet is al gedaan voordat zijn kaart vertrekt.
/// Een kaart die nog onderweg is, blijft op zijn bestemming verborgen.
@MainActor
@Observable
final class CardAnimator {
    private(set) var flights: [CardFlight] = []
    /// De combinatie waar net kaarten naartoe gaan, zodat de tafel ernaartoe kan schuiven.
    private(set) var focus: Focus?
    struct Focus: Equatable { let meld: Int, flight: Int }

    struct Spot: Hashable {
        let place: CardPlace
        var card: Int?
    }
    /// Waar alles nu op het scherm staat. Niet geobserveerd: `CardFlightLayer` leest dit elk beeld opnieuw.
    @ObservationIgnored private var frames: [Spot: CGRect] = [:]
    /// De laatste plek van je eigen kaarten, in je hand of klaargelegd.
    @ObservationIgnored private var mine: [Int: CGRect] = [:]
    /// Het zichtbare deel van de tafel; een combinatie kan daarbuiten gescrold zijn.
    @ObservationIgnored var tableArea: CGRect?

    @ObservationIgnored private var last: TableCards?
    @ObservationIgnored private var nextID = 0
    @ObservationIgnored private var busyUntil = Date.distantPast
    @ObservationIgnored private var cleanup: Task<Void, Never>?
    @ObservationIgnored private weak var game: Game?

    // MARK: Het spel volgen

    /// Begint met het volgen van `game`. Een ronde die net begonnen is, wordt uitgedeeld; een hervat spel niet.
    func attach(_ game: Game, speed: CardAnimation) {
        detach()
        self.game = game
        game.waitForAnimations = { [weak self] in await self?.idle() }
        update(speed)
    }

    /// De tafel is van het scherm: niemand hoeft nog op een animatie te wachten.
    func detach() {
        game?.waitForAnimations = nil
        game = nil
        last = nil
        cancel()
    }

    /// Alles ligt meteen op zijn plek.
    func cancel() {
        cleanup?.cancel()
        cleanup = nil
        if !flights.isEmpty { flights = [] }
        busyUntil = .distantPast
    }

    /// De tafel veranderde: laat de kaarten vliegen die bewogen.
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
            // Jij hoeft nergens op te wachten: wat nog moest vertrekken, ligt meteen op zijn plek.
            flights.removeAll { $0.start > now }
        } else if let end = flights.map(\.end).max(), end > now {
            // Online kan een zet binnenkomen terwijl de vorige nog beweegt: die sluit achteraan.
            start = end
            // Loopt de tafel daardoor achter, dan gaat het sneller.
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
                // De kaart was nog onderweg: ga verder vanaf waar hij nu is.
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

    /// Haalt kaarten weg die zijn aangekomen; op hun bestemming worden ze dan zichtbaar.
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

    /// Wacht tot alle kaarten liggen. Komt altijd terug: ook als de tafel ondertussen van het scherm gaat.
    func idle() async {
        while busyUntil > Date() {
            do { try await Task.sleep(for: .seconds(max(0.01, busyUntil.timeIntervalSinceNow))) } catch { return }
        }
    }

    // MARK: Wat de tafel laat zien

    /// De kaart is nog onderweg naar deze plek.
    func isArriving(_ card: Int, at place: CardPlace) -> Bool {
        flights.contains { $0.move.to == place && $0.move.card?.id == card }
    }

    /// Hoeveel kaarten er nog onderweg zijn naar de hand van een tegenstander.
    func arriving(atSeat seat: Int) -> Int { flights.filter { $0.move.to == .seat(seat) }.count }

    // MARK: Plekken op het scherm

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

    /// Een combinatie buiten het zichtbare deel van de tafel: vlieg naar de rand ervan.
    private func visible(_ rect: CGRect, at place: CardPlace) -> CGRect {
        guard case .meld = place, let area = tableArea, area.width > rect.width, area.height > rect.height else { return rect }
        return CGRect(x: min(max(rect.minX, area.minX), area.maxX - rect.width),
                      y: min(max(rect.minY, area.minY), area.maxY - rect.height),
                      width: rect.width, height: rect.height)
    }

    /// Waar de kaart op dit moment is.
    func frame(of flight: CardFlight, at date: Date) -> CGRect {
        let from = flight.origin
        guard let to = spot(flight.move.to, flight.move.card).map({ visible($0, at: flight.move.to) }) else { return from }
        let p = flight.progress(at: date)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * p }
        return CGRect(x: mix(from.minX, to.minX), y: mix(from.minY, to.minY),
                      width: mix(from.width, to.width), height: mix(from.height, to.height))
    }
}
