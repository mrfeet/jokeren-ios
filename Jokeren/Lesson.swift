import Foundation
import Observation

// The lessons: a fixed round in which a balloon explains every step. The rules are those of `Game`; a lesson only
// deals fixed cards, decides which tap is next and fixes what Anna discards. Texts are in `LessonTexts.swift`.

/// The lessons, in order. The first three are together one round, for people who do not know Jokeren;
/// `app` is two turns for people who only want to get to know the app.
enum LessonID: String, CaseIterable, Identifiable {
    case first, second, third, app

    var id: String { rawValue }

    /// The lesson that continues the round.
    var next: LessonID? {
        switch self {
        case .first: return .second
        case .second: return .third
        case .third, .app: return nil
        }
    }
}

/// Something you can do on the table.
enum TableAction: Equatable {
    case draw(fromDiscard: Bool)
    case toggle(Card)
    case layMeld, goDown, takeBack, discard, putDiscardBack, undoSwap
    case sort(bySuit: Bool)
    case tapMeld(id: Int, joker: Bool)
}

/// Decides during a lesson which actions are allowed. `Game` asks it before every action of yours.
@MainActor
protocol GameGuide: AnyObject {
    func allows(_ action: TableAction) -> Bool
    /// Called after every action of yours and when your turn starts.
    func tableChanged()
    /// The card an opponent discards now; nil = the opponent chooses.
    func opponentDiscard(from hand: [Card]) -> Card?
    /// What Voice assistance reads aloud, and a number that goes up with every new text.
    var spokenText: String { get }
    var textCount: Int { get }
}

/// A part of the table that a balloon can point to.
enum LessonSpot: Hashable {
    case stock, discard, staged, opponents, menu, sort
    case hand(Int)
    case meld(Int)
    case joker(Int)
    case button(TurnHint.Button)
}

/// One balloon: what the player has to do to continue.
struct LessonStep: Equatable {
    enum Action: Equatable {
        /// Only something to read, with a button to continue.
        case read
        /// Anna plays her turn.
        case watch
        case sortByRank
        case draw(fromDiscard: Bool)
        case select, layMeld, goDown, layOff, swapJoker, discard
        /// The end of the lesson.
        case finish
    }
    /// What a text without an action is about.
    enum Subject: Equatable {
        case hand, staged, menu
        /// The meld on the table with this card.
        case meld(String)
    }

    let action: Action
    /// The cards from the hand that have to be selected, for example "4H 5H 6H".
    var cards = ""
    var subject: Subject?

    static let read = LessonStep(action: .read)
    static let watch = LessonStep(action: .watch)
    static let finish = LessonStep(action: .finish)
    static func read(_ subject: Subject) -> LessonStep { .init(action: .read, subject: subject) }
    static func draw(fromDiscard: Bool = false) -> LessonStep { .init(action: .draw(fromDiscard: fromDiscard)) }
    static func on(_ action: Action, _ cards: String) -> LessonStep { .init(action: action, cards: cards) }
}

/// The fixed cards at the start of a lesson, and its steps. Cards are written as in "4H 10D QC *":
/// rank and suit (Spades, Hearts, Diamonds, Clubs), and `*` for a joker.
struct LessonPlan {
    var hand: String
    var anna: String
    var discard: String
    /// The top of the draw pile, in the order in which the cards are drawn.
    var stock = ""
    /// The melds on the table, with the player who laid them (0 = you).
    var melds: [(owner: Int, cards: String)] = []
    var annaStarts = false
    /// What Anna discards, turn by turn.
    var annaDiscards: [String] = []
    var steps: [LessonStep]
}

extension LessonID {
    var plan: LessonPlan {
        switch self {
        case .first:
            return LessonPlan(
                hand: "4H 5H 8H KH 3S 5S 7S AD 2D 7D 10D 7C 9C",
                anna: "10C * 3D 8S AS KD JH 9S 6D 5C 4S 2C 8D",
                discard: "KS", stock: "6H QC QH 3H 6C JC",
                steps: [.read, .read(.hand), .draw(),
                        .on(.select, "4H 5H 6H"), .on(.layMeld, "4H 5H 6H"), .read(.staged),
                        .on(.select, "7S 7C 7D"), .on(.layMeld, "7S 7C 7D"), LessonStep(action: .goDown),
                        .on(.select, "KH"), .on(.discard, "KH"), .finish])
        case .second:
            return LessonPlan(
                hand: "8H 3S 5S AD 2D 10D 9C",
                anna: "10C * 3D 8S AS KD JH 9S 6D 5C 4S 2C 8D",
                discard: "KS KH", stock: "QC QH 3H 6C JC",
                melds: [(0, "4H 5H 6H"), (0, "7S 7D 7C")],
                annaStarts: true, annaDiscards: ["8S", "3D"],
                steps: [.watch, .read(.meld("QC")), .draw(),
                        .on(.select, "9C"), .on(.layOff, "9C"), .on(.discard, "QH"),
                        .watch, .read(.meld("3H")), .draw(fromDiscard: true),
                        .on(.select, "AD 2D 3D"), .on(.layMeld, "AD 2D 3D"), .on(.discard, "10D"), .finish])
        case .third:
            return LessonPlan(
                hand: "8H 3S 5S",
                anna: "AS KD JH 9S 6D 5C 4S 2C 8D",
                discard: "KS KH 8S QH 10D", stock: "6C JC",
                melds: [(0, "3H 4H 5H 6H"), (0, "7S 7D 7C"), (1, "9C 10C * QC"), (0, "AD 2D 3D")],
                annaStarts: true, annaDiscards: ["9S"],
                steps: [.watch, .draw(), .on(.select, "JC"), .on(.swapJoker, "JC"),
                        .on(.select, "* 3S 5S"), .on(.layMeld, "* 3S 5S"), .on(.discard, "8H"),
                        .read, .finish])
        case .app:
            return LessonPlan(
                hand: "5C 5D 8H 9H * 10D QD 7S 9S KS 2H AC JC",
                anna: "AS 2C 4H 4C 6S 7D 8C 10S QH 3S",
                discard: "6C 5S", stock: "KC 6D", melds: [(1, "JD * KD")], annaDiscards: ["KC"],
                steps: [LessonStep(action: .sortByRank), .draw(fromDiscard: true),
                        .on(.layMeld, "5S 5C 5D"), .on(.layMeld, "8H 9H *"), LessonStep(action: .goDown),
                        .on(.discard, "KS"), .watch, .draw(),
                        .on(.layOff, "10D"), .on(.swapJoker, "QD"), .on(.layMeld, "* 7S 9S"),
                        .read(.menu), .finish])
        }
    }
}

/// A running lesson: its own game, and the step you are at.
@MainActor
@Observable
final class Lesson: GameGuide {
    let id: LessonID
    let game: Game
    let steps: [LessonStep]
    private(set) var index = 0
    /// You tapped something else than the balloon asks: what to do instead.
    private(set) var nudge: String?
    private(set) var textCount = 1

    /// The ids of the cards this step is about.
    private var wanted: Set<Int> = []
    @ObservationIgnored private var annaDiscards: [String]
    @ObservationIgnored private var started = false
    @ObservationIgnored private var sorted = false
    @ObservationIgnored private var askedJoker = false

    var step: LessonStep { steps[index] }

    init(_ id: LessonID) {
        self.id = id
        let plan = id.plan
        steps = plan.steps
        annaDiscards = plan.annaDiscards
        game = Self.deal(plan)
        game.guide = self
        wanted = Set(cards(step.cards).map(\.id))
    }

    /// Lets Anna play if the lesson starts with her turn. Only once the table is on screen, so you can see it.
    func start() {
        guard !started else { return }
        started = true
        if step.action == .watch { game.resume() }
    }

    func stop() { game.stop() }

    /// The button in the balloon.
    func next() {
        guard step.action == .read else { return }
        advance()
    }

    private func advance() {
        guard index + 1 < steps.count else { return }
        index += 1
        nudge = nil
        textCount += 1
        sorted = false
        askedJoker = false
        wanted = Set(cards(step.cards).map(\.id))
        if step.action == .watch { game.resume() }
    }

    // MARK: Texts

    /// The text in the balloon.
    var text: String {
        game.jokerChoice != nil ? L.lessonJokerChoice : L.lessonTexts(id)[index]
    }

    var spokenText: String { nudge ?? text }

    // MARK: Where the balloon points

    var spots: Set<LessonSpot> {
        let missing = wanted.subtracting(game.selected)
        if !missing.isEmpty { return Set(missing.map(LessonSpot.hand)) }
        switch step.action {
        case .read, .finish:
            switch step.subject {
            case .hand: return Set(game.me.hand.map { .hand($0.id) })
            case .staged: return [.staged]
            case .menu: return [.menu]
            case .meld(let name): return Set([meld(with: name)].compactMap { $0 }.map { .meld($0.id) })
            case nil: return []
            }
        case .watch: return [.opponents]
        case .sortByRank: return [.sort]
        case .draw(let fromDiscard): return [fromDiscard ? .discard : .stock]
        case .select: return []
        case .layMeld: return [.button(.layMeld)]
        case .goDown: return [.button(.goDown)]
        case .discard: return [.button(.discard)]
        case .layOff: return Set(game.melds.filter(game.selectionFits).map { .meld($0.id) })
        case .swapJoker: return Set(game.melds.flatMap(game.swappableJokers).map(LessonSpot.joker))
        }
    }

    private func meld(with name: String) -> Meld? {
        guard let spec = CardSpec.list(name).first else { return nil }
        return game.melds.first { $0.cards.contains(where: spec.matches) }
    }

    /// The cards in your hand with these names. The fixed hands never have two cards with the same name.
    private func cards(_ names: String) -> [Card] {
        CardSpec.list(names).compactMap { spec in game.me.hand.first(where: spec.matches) }
    }

    // MARK: What you may do

    func allows(_ action: TableAction) -> Bool {
        let allowed = isExpected(action)
        if allowed {
            nudge = nil
            if case .sort(bySuit: false) = action { sorted = true }
        } else {
            nudge = L.lessonNudge(self)
            textCount += 1
        }
        return allowed
    }

    private func isExpected(_ action: TableAction) -> Bool {
        let ready = !wanted.isEmpty && game.selected == wanted
        switch action {
        case .toggle(let card): return wanted.contains(card.id) || game.selected.contains(card.id)
        case .sort(let bySuit): return step.action != .sortByRank || !bySuit
        case .draw(let fromDiscard): return step.action == .draw(fromDiscard: fromDiscard)
        case .layMeld: return step.action == .layMeld && ready
        case .goDown: return step.action == .goDown
        case .discard: return step.action == .discard && ready
        case .tapMeld(let id, let joker):
            guard ready, let meld = game.melds.first(where: { $0.id == id }) else { return false }
            if step.action == .swapJoker { return joker && !game.swappableJokers(in: meld).isEmpty }
            return step.action == .layOff && game.selectionFits(meld)
        case .takeBack, .putDiscardBack, .undoSwap: return false
        }
    }

    /// The cards you still have to tap, in the order of the balloon.
    var missingCards: [Card] { cards(step.cards).filter { !game.selected.contains($0.id) } }

    func tableChanged() {
        if game.jokerChoice != nil, !askedJoker {
            askedJoker = true
            textCount += 1
        }
        if isDone { advance() }
    }

    private var isDone: Bool {
        switch step.action {
        case .read, .finish: return false
        case .watch: return game.current == 0 && game.phase == .draw
        case .sortByRank: return sorted
        case .draw: return game.phase == .play
        case .select: return game.selected == wanted
        case .layMeld, .layOff, .swapJoker: return wanted.isDisjoint(with: game.me.hand.map(\.id))
        case .goDown: return game.me.opened
        case .discard: return game.current != 0 || game.phase == .roundOver
        }
    }

    func opponentDiscard(from hand: [Card]) -> Card? {
        guard !annaDiscards.isEmpty, let spec = CardSpec.list(annaDiscards.removeFirst()).first else { return nil }
        return hand.first(where: spec.matches)
    }

    // MARK: The fixed cards

    private static func deal(_ plan: LessonPlan) -> Game {
        var deck = makeDeck().sorted { $0.id < $1.id }
        func take(_ names: String) -> [Card] {
            CardSpec.list(names).compactMap { spec in
                deck.firstIndex(where: spec.matches).map { deck.remove(at: $0) }
            }
        }
        // Always the standard rules, whatever is chosen for a new game.
        let game = Game()
        game.players = [Player(id: 0, isHuman: true), Player(id: 1, isHuman: false, difficulty: .easy)]
        game.players[0].hand = take(plan.hand).sortedBySuit()
        game.players[1].hand = take(plan.anna)
        for (i, laid) in plan.melds.enumerated() {
            let cards = take(laid.cards)
            guard let info = analyze(cards) else { continue }
            // Well above the ids that the game itself gives to new melds.
            game.melds.append(Meld(id: 1000 + i, ownerID: laid.owner, cards: cards, info: info))
            game.players[laid.owner].opened = true
        }
        game.discard = take(plan.discard)
        let top = take(plan.stock)
        game.stock = deck + top.reversed()
        game.stockDrawn = true
        game.round = 1
        game.current = plan.annaStarts ? 1 : 0
        game.phase = .draw
        game.started = true
        game.refreshMessage()
        return game
    }
}

/// A card by name, for example "10D" or "*".
private struct CardSpec {
    let suit: Suit?
    let rank: Int

    func matches(_ card: Card) -> Bool { card.suit == suit && card.rank == rank }

    static func list(_ names: String) -> [CardSpec] { names.split(separator: " ").compactMap { CardSpec(String($0)) } }

    init?(_ name: String) {
        if name == "*" {
            suit = nil
            rank = 0
            return
        }
        guard let last = name.last, let suit = ["S": Suit.spades, "H": .hearts, "D": .diamonds, "C": .clubs][last],
              let rank = ["A": 1, "J": 11, "Q": 12, "K": 13][name.dropLast()] ?? Int(name.dropLast()) else { return nil }
        self.suit = suit
        self.rank = rank
    }
}
