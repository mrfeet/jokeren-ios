import Foundation
import Observation

struct Player: Identifiable, Codable {
    let id: Int
    /// Name in the current language ("Jij" / "You" for player 0), so that a language switch is visible immediately.
    /// Online, an opponent has their own name.
    var name: String { displayName ?? L.playerNames[id] }
    var isHuman: Bool
    /// How strong this player plays if it is a computer player.
    var difficulty: Difficulty = .standard
    var hand: [Card] = []
    var opened = false
    var score = 0
    /// Online: the name of another player (nil for yourself and offline).
    var displayName: String?
    /// Online: whether the player is connected or the computer plays for them (nil offline).
    var onlineStatus: SeatStatus?
}

enum Phase: String, Codable { case draw, play, roundOver }

/// A joker that was swapped from the table for a real card this turn.
struct JokerSwap: Equatable, Codable {
    let meldID: Int
    let jokerID: Int
    let cardID: Int
}

/// A joker that can represent several cards: the player chooses which one.
struct JokerChoice: Identifiable {
    enum Target: Equatable {
        /// A new meld from the hand.
        case newMeld
        /// Laying off on the meld on the table with this id.
        case addTo(meldID: Int)
    }
    let id = UUID()
    let target: Target
    /// The selected cards from the hand.
    let cardIDs: [Int]
    /// The possible melds, one for each meaning of the joker(s).
    let options: [MeldInfo]
}

struct RoundResult: Identifiable, Codable {
    struct Row: Identifiable, Codable {
        let id: Int
        let name: String
        let points: Int
        let total: Int
    }
    var id = UUID()
    let winnerName: String?
    let humanWon: Bool
    let rows: [Row]
    let gameOver: Bool
    let champions: [String]
    /// The player (you) is the only one with the fewest penalty points.
    let humanSoleChampion: Bool
    /// The game is over and you have the fewest penalty points, possibly together with others.
    var humanWonGame: Bool {
        gameOver && rows.contains { $0.id == 0 && $0.total == rows.map(\.total).min() }
    }
    /// Index of the winner of the round.
    var winner: Int?
    /// The round stopped because nobody could go out any more. Nil for any other ending and in older games.
    var stuck: Bool?
}

@MainActor
@Observable
final class Game {
    static var names: [String] { L.playerNames }

    /// Fixed identifier of this game in the overview (and in the file name it is saved under).
    let id: UUID
    /// When the game started.
    var createdAt = Date()
    /// When something last happened (for the order in the overview).
    var updatedAt = Date()
    /// The game is over: the final score has been reached. A finished game cannot be played further.
    var finished = false

    var players: [Player] = []
    var stock: [Card] = []
    var discard: [Card] = []
    var melds: [Meld] = []
    /// Melds you stage before going down.
    var staged: [[Card]] = []
    /// How each staged meld lies (which card each joker represents), in the same order as `staged`.
    var stagedInfo: [MeldInfo] = []
    /// An open question about which card the joker represents.
    var jokerChoice: JokerChoice?
    /// You want to discard while enough is staged to go down: ask whether you would rather go down first.
    var askOpenFirst = false
    var selected: Set<Int> = []
    var current = 0
    var phase: Phase = .draw
    /// The card you took from the discard pile and must use this turn.
    var tookID: Int?
    var newID: Int?
    /// The text above your hand. Voice assistance reads it aloud, including any texts added later.
    var message = "" { didSet { messageCount += 1 } }
    /// How many messages there have been, so a repeated message is noticed too. Not saved.
    private(set) var messageCount = 0
    var warning = false
    /// The whole history of the game, newest first.
    var log: [String] = []
    var round = 0
    var minOpen = 30
    /// 0 means: a single round.
    var endScore = 100
    /// Game rule "Take joker into hand": you may keep a swapped joker.
    /// If the rule is off, the joker must be back on the table at the end of the turn.
    var jokerToHand = true
    /// Game rule "Use joker only for chosen suit": you can swap a joker in a set only for the card
    /// it represents. If the rule is off, any suit that is still missing from the set is allowed.
    var exactSetSwap = false
    /// Game rule "Take single discard freely": as long as there is one card on the discard pile and nobody has drawn
    /// from the draw pile this round, you may take that card without using it.
    var freeSingleDiscard = false
    /// Game rule "Add to and swap with others from next turn": in the turn in which you go down you may not lay off on
    /// the melds of other players or swap their jokers yet. Your own melds are allowed.
    var layOffNextTurn = true
    /// Game option "Hints": only the melds that the selected cards fit light up, and after a while without
    /// a move the table shows what you can do (`turnHint`). If it is off, all melds light up.
    var hints = true
    /// Whether anyone has already drawn a card from the (face-down) draw pile this round.
    var stockDrawn = false
    /// How many players still get their first turn of this round after the current turn. Until that is 0 nobody may
    /// win the round. The last player may already win in their own first turn.
    var firstTurnsToCome = 0
    /// The player whose turn it is went down in this turn (for the rule `layOffNextTurn`).
    var openedThisTurn = false
    /// The jokers that were swapped this turn.
    var swaps: [JokerSwap] = []
    var roundResult: RoundResult?
    var started = false
    /// The history as data, newest first. The host keeps the latest part, to send to the other players; at an online
    /// table it is everything this device has seen, with yourself as player 0.
    @ObservationIgnored var events: [GameEvent] = []
    /// Online: carries out your moves at the host. Nil offline.
    @ObservationIgnored weak var remote: GameRemote?
    /// The lesson this game belongs to: it decides which action is next. Nil in every other game.
    @ObservationIgnored weak var guide: GameGuide?
    /// Where your achievements are counted. Nil in a replay and at the host's own copy of an online game.
    @ObservationIgnored var achievements: AchievementTracker?
    @ObservationIgnored var achievementNotes = AchievementNotes()
    /// Online: moves of yours that count for the achievements, until the host has carried them out.
    @ObservationIgnored private var unconfirmed: [GameMove] = []

    @ObservationIgnored private var dealer = 0
    @ObservationIgnored private var meldCounter = 0
    @ObservationIgnored private var aiTask: Task<Void, Never>?
    /// The code to replay this round with; `nil` in a round from an older version of the app and online.
    private(set) var roundCode: RoundCode?
    /// The codes of the rounds played so far, up to and including the current one. A game from an older
    /// version of the app only knows the codes from the round in which it was loaded.
    private(set) var roundCodes: [RoundCode] = []
    /// `roundCodes` with the number of each round, newest first like `log`.
    var codesByRound: [(round: Int, code: RoundCode)] {
        roundCodes.reversed().enumerated().map { (round - $0.offset, $0.element) }
    }
    /// From where this game can be replayed: its first round, or in a game from an older version of the app
    /// the first round of which all moves were kept. Nil online.
    private(set) var replayStart: ReplayStart?
    /// Your moves since `replayStart`, oldest first. The moves of the computer follow from the code.
    @ObservationIgnored private(set) var moves: [PlayedMove] = []
    /// Online this is off. All hands and all later rounds follow from a code, and the seed is so short
    /// (30 bits) that a player could find it from just their own cards by trying everything.
    @ObservationIgnored var usesRoundCode = true
    /// The seed for the next round. Tests set a fixed seed, so that a game is repeatable.
    @ObservationIgnored var nextSeed = RoundCode.randomSeed()
    /// Randomness for shuffling. Starts again from `roundCode` every round.
    @ObservationIgnored private var cardRng = SeededGenerator(seed: UInt64.random(in: .min ... .max))
    /// Randomness in the choices of the easy computer, separate from shuffling.
    @ObservationIgnored private var computerRng = SeededGenerator(seed: UInt64.random(in: .min ... .max))
    /// Multiplier for the computer's thinking pauses. 0 = no pause (for tests).
    @ObservationIgnored var aiPauseScale: Double = 1
    /// Called when the game is in a quiet state that can be saved:
    /// at the start of every turn, after every action of yours and at the end of a round.
    /// The game is never saved in the middle of a computer turn, so that after loading
    /// that turn simply starts over.
    @ObservationIgnored var onSave: ((Game) -> Void)?
    /// Called at every step of a computer turn, so that online players see it too.
    @ObservationIgnored var onStep: (() -> Void)?
    /// While the table is on screen, the computer uses this to wait until the cards of the previous move
    /// have landed and Voice assistance has finished speaking.
    @ObservationIgnored var waitForAnimations: (@MainActor () async -> Void)?
    /// Cards were just dealt and the table has not shown it yet. Not saved: a resumed game does not deal again.
    @ObservationIgnored var freshDeal = false

    init(id: UUID = UUID()) {
        self.id = id
    }

    // MARK: - Derived values

    var me: Player { players[0] }
    var isMyTurn: Bool { started && current == 0 && phase != .roundOver }
    var canPlay: Bool { isMyTurn && phase == .play }
    var selectedCards: [Card] { players.isEmpty ? [] : players[0].hand.filter { selected.contains($0.id) } }
    var selectionInfo: MeldInfo? { selectedCards.count >= 3 ? analyze(selectedCards) : nil }
    var stagedTotal: Int { stagedInfo.reduce(0) { $0 + $1.value } }
    /// Player 0 holds a swapped joker that (without the rule "Take joker into hand") must still go back to the table.
    var swappedJokerPending: Bool { !pendingSwaps(0).isEmpty }
    /// The single discard is free: whoever takes it (or took it this turn) does not have to use it.
    /// As long as nobody draws from the draw pile, exactly one card comes back after each discard that is taken. So the
    /// number of cards only has to be right when taking; during that turn the discard pile is empty.
    var discardIsFree: Bool { freeSingleDiscard && !stockDrawn && discard.count <= 1 }
    /// Player 0 must still use the taken discard this turn.
    var tookCardPending: Bool { tookCardPending(0) }
    private func tookCardPending(_ pi: Int) -> Bool { !discardIsFree && holdsTakenCard(pi) }
    /// Player 0 has not put the taken discard on the table yet and can put it back.
    var canPutDiscardBack: Bool { holdsTakenCard(0) }
    private func holdsTakenCard(_ pi: Int) -> Bool {
        guard let t = tookID else { return false }
        return players[pi].hand.contains { $0.id == t } || (pi == 0 && staged.contains { $0.contains { $0.id == t } })
    }

    // MARK: - Game flow

    /// `humans` are the seats played by people: offline only you (seat 0).
    /// With a `code` the game starts with the round of that code; the number of players then comes from the code.
    /// With a `start` a game is replayed from there; `code` is then the code of that round.
    func newGame(opponents: Int, minOpen: Int, endScore: Int, difficulty: Difficulty = .standard,
                 jokerToHand: Bool = true, exactSetSwap: Bool = false, freeSingleDiscard: Bool = false,
                 layOffNextTurn: Bool = true, hints: Bool = true,
                 humans: Set<Int> = [0],
                 code: RoundCode? = nil,
                 start: ReplayStart? = nil) {
        aiTask?.cancel()
        let opponents = code.map { $0.players - 1 } ?? opponents
        players = (0...opponents).map { Player(id: $0, isHuman: humans.contains($0), difficulty: difficulty) }
        for (i, score) in zip(players.indices, start?.scores ?? []) { players[i].score = score }
        if let start { meldCounter = start.firstMeld }
        self.minOpen = minOpen
        self.endScore = endScore
        self.jokerToHand = jokerToHand
        self.exactSetSwap = exactSetSwap
        self.freeSingleDiscard = freeSingleDiscard
        self.layOffNextTurn = layOffNextTurn
        self.hints = hints
        nextSeed = code?.seed ?? RoundCode.randomSeed()
        // `newRound` moves the dealer one seat on, and the player after the dealer starts.
        let starter = code?.starter ?? Int.random(in: 0...opponents)
        dealer = (starter - 2 + 2 * players.count) % players.count
        round = (start?.round ?? 1) - 1
        roundCodes = []
        replayStart = nil
        moves = []
        achievementNotes = AchievementNotes()
        log = []
        events = []
        finished = false
        createdAt = Date()
        started = true
        newRound()
    }

    func newRound() {
        if let remote {
            roundResult = nil
            remote.send(.ready)
            return
        }
        aiTask?.cancel()
        round += 1
        dealer = (dealer + 1) % players.count
        current = (dealer + 1) % players.count
        if usesRoundCode {
            let code = RoundCode(seed: nextSeed, players: players.count, starter: current)
            roundCode = code
            roundCodes.append(code)
            nextSeed = code.nextSeed
            cardRng = code.cardGenerator
            computerRng = code.computerGenerator
            if replayStart == nil {
                replayStart = ReplayStart(round: round, code: code.text, scores: players.map(\.score),
                                          firstMeld: meldCounter)
            }
        } else {
            roundCode = nil
            roundCodes = []
            cardRng = SeededGenerator(seed: UInt64.random(in: .min ... .max))
            computerRng = SeededGenerator(seed: UInt64.random(in: .min ... .max))
        }
        var deck = makeDeck(using: &cardRng)
        melds = []
        staged = []
        stagedInfo = []
        jokerChoice = nil
        askOpenFirst = false
        tookID = nil
        newID = nil
        swaps = []
        selected = []
        roundResult = nil
        for i in players.indices {
            players[i].hand = Array(deck.prefix(13))
            deck.removeFirst(13)
            players[i].opened = false
        }
        discard = [deck.removeLast()]
        stockDrawn = false
        firstTurnsToCome = players.count - 1
        stock = deck
        sortHand(bySuit: true)
        freshDeal = true
        addLog(GameEvent(.roundStarts, current, round: round))
        startTurn()
    }

    private func startTurn() {
        phase = .draw
        tookID = nil
        swaps = []
        openedThisTurn = false
        if isStuck { endRoundStuck(); return }
        let player = players[current]
        if player.isHuman {
            aiTask = nil
            say(drawMessage)
            save()
            guide?.tableChanged()
        } else {
            save()
            // In a lesson the opponent waits until the balloon about that turn is there.
            guard guide == nil else { aiTask = nil; return }
            let index = current
            aiTask = Task { await self.aiTurn(index) }
        }
    }

    /// Saves the game (through `onSave`) if it is in a quiet state.
    private func save() {
        updatedAt = Date()
        onSave?(self)
    }

    /// The game stands still until you do something: it is your turn or the round is over.
    /// Only then is the current state safe to save.
    var isStable: Bool { !started || current == 0 || phase == .roundOver }

    /// Saves the game if that is safe, for example when the app goes to the background.
    func saveIfStable() {
        guard isStable else { return }
        onSave?(self)
    }

    /// Stops a running computer turn (when the game disappears from the overview).
    func stop() {
        aiTask?.cancel()
        aiTask = nil
    }

    /// After loading: if it is the computer's turn, it starts its turn (again).
    func resume() {
        guard started, !finished, phase != .roundOver, aiTask == nil,
              players.indices.contains(current) else { return }
        // A game from an older version may already be stuck.
        if phase == .draw, isStuck { endRoundStuck(); return }
        guard !players[current].isHuman else { return }
        let index = current
        aiTask = Task { await self.aiTurn(index) }
    }

    private func nextTurn() {
        current = (current + 1) % players.count
        firstTurnsToCome = max(0, firstTurnsToCome - 1)
        startTurn()
    }

    private func drawFromStock() -> Card? {
        stockDrawn = true
        if stock.isEmpty {
            guard let top = discard.popLast() else { return nil }
            stock = cardRng.shuffled(discard)
            discard = [top]
            if !stock.isEmpty { addLog(GameEvent(.reshuffled)) }
        }
        return stock.popLast()
    }

    func addLog(_ event: GameEvent) {
        log.insert(event.text(you: 0) { players[$0].name }, at: 0)
        events.insert(event, at: 0)
        if events.count > 80 { events.removeLast() }
    }

    /// The message at the start of a turn.
    private var drawMessage: String {
        if discardIsFree, !discard.isEmpty { return L.drawFreeDiscard }
        return players[current].opened ? L.drawEitherPile : L.drawToOpen(minOpen)
    }

    private func say(_ text: String, warn: Bool = false) {
        message = text
        warning = warn
    }

    @discardableResult
    private func placeMeld(_ pi: Int, _ cards: [Card], as chosen: MeldInfo? = nil) -> Bool {
        guard let info = chosen ?? analyze(cards) else { return false }
        let ids = Set(cards.map(\.id))
        players[pi].hand.removeAll { ids.contains($0.id) }
        melds.append(Meld(id: meldCounter, ownerID: pi, cards: cards, info: info))
        meldCounter += 1
        return true
    }

    private func addTo(_ pi: Int, meld mi: Int, _ cards: [Card], as chosen: MeldInfo? = nil) {
        melds[mi].cards += cards
        if let info = chosen ?? analyze(melds[mi].cards, keeping: melds[mi].info) { melds[mi].info = info }
        let ids = Set(cards.map(\.id))
        players[pi].hand.removeAll { ids.contains($0.id) }
    }

    func canSwap(_ meld: Meld, _ slot: Slot, with card: Card) -> Bool {
        guard !card.isJoker, slot.card.isJoker else { return false }
        if meld.info.type == .set {
            guard card.rank == slot.rank, !exactSetSwap || card.suit == slot.suit,
                  !meld.cards.contains(where: { !$0.isJoker && $0.suit == card.suit }) else { return false }
        } else {
            guard card.suit == slot.suit, card.rank == (slot.rank == 14 ? 1 : slot.rank) else { return false }
        }
        return analyze(meld.cards.map { $0.id == slot.card.id ? card : $0 }) != nil
    }

    private func swapJoker(_ pi: Int, meld mi: Int, _ slot: Slot, with card: Card) {
        melds[mi].cards = melds[mi].cards.map { $0.id == slot.card.id ? card : $0 }
        // The real card takes exactly the joker's position; the other jokers stay what they were.
        let layout = melds[mi].info.layout.map { $0.card.id == slot.card.id ? Slot(card: card, rank: $0.rank, suit: $0.suit) : $0 }
        melds[mi].info = MeldInfo(type: melds[mi].info.type, layout: layout, value: melds[mi].info.value)
        players[pi].hand.removeAll { $0.id == card.id }
        players[pi].hand.append(slot.card)
        swaps.append(JokerSwap(meldID: melds[mi].id, jokerID: slot.card.id, cardID: card.id))
    }

    /// Swapped jokers that are still in the hand of player `pi` while they must go back to the table.
    private func pendingSwaps(_ pi: Int) -> [JokerSwap] {
        guard !jokerToHand, players.indices.contains(pi) else { return [] }
        return swaps.filter { swap in players[pi].hand.contains { $0.id == swap.jokerID } }
    }

    /// Undoes a swap: the joker goes back into the meld, the real card back into the hand.
    private func reverseSwap(_ pi: Int, _ swap: JokerSwap) {
        guard let mi = melds.firstIndex(where: { $0.id == swap.meldID }),
              let card = melds[mi].cards.first(where: { $0.id == swap.cardID }),
              let joker = players[pi].hand.first(where: { $0.id == swap.jokerID }) else { return }
        let restored = melds[mi].cards.map { $0.id == card.id ? joker : $0 }
        let old = melds[mi].info
        let layout = old.layout.map { $0.card.id == card.id ? Slot(card: joker, rank: $0.rank, suit: $0.suit) : $0 }
        melds[mi].cards = restored
        melds[mi].info = MeldInfo(type: old.type, layout: layout, value: old.value)
        players[pi].hand.removeAll { $0.id == joker.id }
        players[pi].hand.append(card)
        swaps.removeAll { $0 == swap }
    }

    /// How many cards you must keep when laying cards on the table. You only go out by discarding your last card,
    /// so one card must be left for that. Until everyone has had a turn nobody may go out: then one more must be left.
    var cardsToKeep: Int { firstTurnsToCome == 0 ? 1 : 2 }

    /// Why player `pi` may not lay these cards from their hand on the table; nil if they may.
    /// A taken discard that still has to be used is not a card you can keep.
    ///
    /// Checking this when laying is enough: before discarding there are always `cardsToKeep` cards in the hand.
    func layingProblem(_ pi: Int, _ ids: Set<Int>) -> MoveError? {
        let rest = players[pi].hand.filter { !ids.contains($0.id) }
        let mustUse = tookCardPending(pi) ? tookID : nil
        if rest.filter({ $0.id != mustUse }).count >= cardsToKeep { return nil }
        if rest.count >= cardsToKeep { return .mustUseTakenCard }
        return firstTurnsToCome == 0 ? .mustKeepCard : .waitForFirstTurns
    }

    /// Whether player `pi`, whose turn it is, may lay off on this meld or swap its jokers now (see `layOffNextTurn`).
    /// Says nothing about whether they are down or whether a card fits.
    func mayChange(_ pi: Int, _ meld: Meld) -> Bool {
        !layOffNextTurn || !openedThisTurn || meld.ownerID == pi
    }

    /// Ends the round if the player has discarded their last card.
    private func checkOut(_ pi: Int) -> Bool {
        guard players[pi].hand.isEmpty else { return false }
        endRound(winner: pi)
        return true
    }

    /// Both piles are empty: the round stops without a winner.
    private func endRoundNoCards() {
        addLog(GameEvent(.outOfCards))
        endRound(winner: nil)
    }

    /// Nobody can ever go out any more (to be judged between two turns).
    ///
    /// At the end of a turn a hand is never larger than at the start: drawing and discarding cancel each other out
    /// and swapping a joker is one for one. So if everyone has at most two cards left, a player has at most three
    /// during their turn. A new meld takes three and one card must be left to discard, so the only way left to go
    /// out is by laying off cards.
    /// That ends when no card that can still get into a hand fits on the table. Laying off two cards at once
    /// does not help: if a pair fits, then one of the two also fits on its own.
    var isStuck: Bool {
        guard players.count > 1, players.allSatisfy({ $0.hand.count <= 2 }) else { return false }
        var reachable = players.flatMap(\.hand) + stock + discard
        // A joker on the table only becomes available by swapping it. Swapping never makes another swap or a
        // new place to lay off possible, so looking once is enough.
        for meld in melds {
            for slot in meld.info.layout where slot.card.isJoker && reachable.contains(where: { canSwap(meld, slot, with: $0) }) {
                reachable.append(slot.card)
            }
        }
        return !melds.contains { meld in reachable.contains { analyze(meld.cards + [$0]) != nil } }
    }

    /// Nobody can go out any more: the round stops without a winner and the cards everyone still has count as penalty points.
    private func endRoundStuck() {
        say("")
        addLog(GameEvent(.stuck))
        endRound(winner: nil, stuck: true)
    }

    private func endRound(winner: Int?, stuck: Bool = false) {
        phase = .roundOver
        selected = []
        var rows: [RoundResult.Row] = []
        for i in players.indices {
            let points = i == winner ? 0 : players[i].hand.reduce(0) { $0 + $1.penalty }
            players[i].score += points
            rows.append(.init(id: i, name: players[i].name, points: points, total: players[i].score))
        }
        if let winner {
            addLog(GameEvent(.wentOutAndWon, winner, round: round))
        }
        let over = endScore == 0 || players.contains { $0.score >= endScore }
        finished = over
        let lowest = players.map(\.score).min() ?? 0
        roundResult = RoundResult(
            winnerName: winner.map { players[$0].name },
            humanWon: winner == 0,
            rows: rows,
            gameOver: over,
            champions: over ? players.filter { $0.score == lowest }.map(\.name) : [],
            humanSoleChampion: over && players.filter { $0.score == lowest }.map(\.id) == [0],
            winner: winner,
            stuck: stuck ? true : nil
        )
        if let roundResult { noteResult(roundResult) }
        save()
    }

    // MARK: - Moves, for every seat

    /// A checked move: everything needed to carry it out.
    private enum Plan {
        case draw(fromDiscard: Bool)
        case undoTake(Card)
        case open([(cards: [Card], info: MeldInfo)])
        case meld([Card], MeldInfo)
        case layOff(Int, [Card], MeldInfo)
        case swap(Int, Slot, Card)
        case undoSwaps([JokerSwap])
        case discard(Card)
    }

    /// Carries out a move of seat `pi` (the host of an online game). A move that is not allowed throws a
    /// `MoveError` and changes nothing.
    func perform(_ move: GameMove, by pi: Int) throws {
        carryOut(try check(move, by: pi), by: pi)
        // After discarding a new turn begins, which already saves by itself; so does a round that has ended.
        if case .discard = move { return }
        if phase != .roundOver { save() }
    }

    /// Checks a move of seat `pi` against the game rules, without changing anything.
    private func check(_ move: GameMove, by pi: Int) throws -> Plan {
        guard started, phase != .roundOver else { throw MoveError.roundOver }
        guard players.indices.contains(pi), pi == current else { throw MoveError.notYourTurn }
        if case .draw(let fromDiscard) = move {
            guard phase == .draw else { throw MoveError.alreadyDrew }
            if fromDiscard, discard.isEmpty { throw MoveError.discardEmpty }
            return .draw(fromDiscard: fromDiscard)
        }
        guard phase == .play else { throw MoveError.drawFirst }

        func inHand(_ ids: [Int]) throws -> [Card] {
            guard Set(ids).count == ids.count else { throw MoveError.unknownCard }
            return try ids.map { id in
                guard let card = players[pi].hand.first(where: { $0.id == id }) else { throw MoveError.unknownCard }
                return card
            }
        }
        func newMeld(_ plan: MeldPlan) throws -> (cards: [Card], info: MeldInfo) {
            let cards = try inHand(plan.cards)
            guard let info = chooseOption(analyzeAll(cards), jokers: plan.jokers) else { throw MoveError.invalidMeld }
            return (cards, info)
        }
        func meldIndex(_ id: Int) throws -> Int {
            guard players[pi].opened else { throw MoveError.mustOpenFirst }
            guard let mi = melds.firstIndex(where: { $0.id == id }) else { throw MoveError.unknownMeld }
            return mi
        }

        switch move {
        case .draw, .ready:
            throw MoveError.notRoundOver
        case .undoTake:
            guard let card = players[pi].hand.first(where: { $0.id == tookID }) else { throw MoveError.nothingToUndo }
            return .undoTake(card)
        case .open(let plans):
            guard !players[pi].opened else { throw MoveError.alreadyOpened }
            _ = try inHand(plans.flatMap(\.cards)) // every card at most once
            let new = try plans.map(newMeld)
            guard !new.isEmpty, new.reduce(0, { $0 + $1.info.value }) >= minOpen else { throw MoveError.needPointsToOpen }
            if let problem = layingProblem(pi, Set(plans.flatMap(\.cards))) { throw problem }
            return .open(new)
        case .meld(let plan):
            guard players[pi].opened else { throw MoveError.mustOpenFirst }
            let new = try newMeld(plan)
            if let problem = layingProblem(pi, Set(plan.cards)) { throw problem }
            return .meld(new.cards, new.info)
        case .layOff(let id, let plan):
            let mi = try meldIndex(id)
            let cards = try inHand(plan.cards)
            guard !cards.isEmpty else { throw MoveError.selectCardsFirst }
            let all = analyzeAll(melds[mi].cards + cards)
            let kept = keptOptions(all, previous: melds[mi].info)
            guard let info = chooseOption(kept.isEmpty ? all : kept, jokers: plan.jokers) else { throw MoveError.doesNotFit }
            guard mayChange(pi, melds[mi]) else { throw MoveError.waitToLayOff }
            if let problem = layingProblem(pi, Set(plan.cards)) { throw problem }
            return .layOff(mi, cards, info)
        case .swap(let id, let jokerID, let cardID):
            let mi = try meldIndex(id)
            let card = try inHand([cardID])[0]
            guard let slot = melds[mi].info.layout.first(where: { $0.card.id == jokerID }),
                  canSwap(melds[mi], slot, with: card) else { throw MoveError.cannotSwap }
            guard mayChange(pi, melds[mi]) else { throw MoveError.waitToSwap }
            return .swap(mi, slot, card)
        case .undoSwaps:
            let pending = pendingSwaps(pi)
            guard !pending.isEmpty else { throw MoveError.nothingToUndo }
            return .undoSwaps(pending)
        case .discard(let id):
            let card = try inHand([id])[0]
            if tookCardPending(pi) { throw MoveError.mustUseTakenCard }
            // You do not immediately discard a freely taken discard, unless you have nothing else left.
            let held = players[pi].hand.count + (pi == 0 ? staged.reduce(0) { $0 + $1.count } : 0)
            if id == tookID, held > 1 { throw MoveError.mustDiscardOther }
            if !pendingSwaps(pi).isEmpty { throw MoveError.mustPlaceSwappedJoker }
            return .discard(card)
        }
    }

    private func carryOut(_ plan: Plan, by pi: Int) {
        switch plan {
        case .draw(let fromDiscard):
            guard let card = fromDiscard ? discard.popLast() : drawFromStock() else { endRoundNoCards(); return }
            if fromDiscard { tookID = card.id }
            addLog(fromDiscard ? GameEvent(.tookFromDiscard, pi, card: card) : GameEvent(.drewFromStock, pi))
            players[pi].hand.append(card)
            newID = card.id
            phase = .play
        case .undoTake(let card):
            players[pi].hand.removeAll { $0.id == card.id }
            discard.append(card)
            tookID = nil
            phase = .draw
            addLog(GameEvent(.putBack, pi))
        case .open(let new):
            for meld in new { placeMeld(pi, meld.cards, as: meld.info) }
            players[pi].opened = true
            openedThisTurn = true
            addLog(GameEvent(.wentDown, pi, total: new.reduce(0) { $0 + $1.info.value }))
        case .meld(let cards, let info):
            placeMeld(pi, cards, as: info)
            addLog(GameEvent(.laidMeld, pi, type: info.type, value: info.value))
        case .layOff(let mi, let cards, let info):
            addTo(pi, meld: mi, cards, as: info)
            addLog(GameEvent(.addedCards, pi, cards: cards))
        case .swap(let mi, let slot, let card):
            swapJoker(pi, meld: mi, slot, with: card)
            addLog(GameEvent(.swappedJoker, pi))
        case .undoSwaps(let pending):
            for swap in pending.reversed() { reverseSwap(pi, swap) }
            addLog(GameEvent(.putJokerBack, pi))
        case .discard(let card):
            players[pi].hand.removeAll { $0.id == card.id }
            discard.append(card)
            addLog(GameEvent(.discarded, pi, card: card))
            if checkOut(pi) { return }
            nextTurn()
        }
    }

    // MARK: - Your actions

    /// After a language switch: sets the message under your name again, in the new language.
    func refreshMessage() {
        guard started, !players.isEmpty else { return }
        guard isMyTurn else { message = ""; warning = false; return }
        if phase == .draw {
            say(drawMessage)
        } else {
            say(players[0].opened ? L.playOrDiscard : L.stageOrDiscard)
        }
    }

    func toggle(_ card: Card) {
        guard started, phase != .roundOver else { return }
        guard guide?.allows(.toggle(card)) ?? true else { return }
        defer { guide?.tableChanged() }
        if selected.contains(card.id) { selected.remove(card.id) } else { selected.insert(card.id) }
    }

    /// Plays a move of yours: here, or online at the host. If the move is not allowed, the reason appears under your name.
    private func play(_ move: GameMove) -> Bool {
        do {
            let checked = try check(move, by: 0)
            if let remote {
                if move.notedCards != nil { unconfirmed.append(move) }
                remote.send(move)
            } else {
                noteMove(move) // first, because the move can end the round
                if replayStart != nil { moves.append(PlayedMove(round: round, check: checksum, move: move)) }
                carryOut(checked, by: 0)
            }
            return true
        } catch {
            warn(error)
            return false
        }
    }

    /// Online: the host sent this hand. Your moves whose cards are gone from it have been carried out.
    func confirmMoves(hand: Set<Int>) {
        let done = unconfirmed.filter { hand.isDisjoint(with: $0.notedCards ?? []) }
        unconfirmed.removeAll(where: done.contains)
        done.forEach(noteMove)
    }

    /// Online: a move was refused or could not be sent, or there is a new round.
    func forgetUnconfirmedMoves() { unconfirmed = [] }

    private func warn(_ error: Error) {
        guard let error = error as? MoveError else { return }
        say(L.moveError(error, minOpen: minOpen), warn: true)
    }

    func humanDraw(fromDiscard: Bool) {
        guard isMyTurn, phase == .draw, !(fromDiscard && discard.isEmpty) else { return }
        guard guide?.allows(.draw(fromDiscard: fromDiscard)) ?? true else { return }
        defer { guide?.tableChanged() }
        guard play(.draw(fromDiscard: fromDiscard)) else { return }
        // Also online, before the host answers: otherwise a double tap on the discard pile draws and then discards.
        selected = []
        guard remote == nil, phase == .play else { return }
        say(tookCardPending ? L.useTakenCard : players[0].opened ? L.playOrDiscard : L.stageOrDiscard)
        save()
    }

    /// A tap on the discard pile: draws from it, or discards the selected card once you have drawn.
    func tapDiscardPile() {
        if phase == .draw {
            humanDraw(fromDiscard: true)
        } else if !selectedCards.isEmpty {
            humanDiscard()
        }
    }

    func humanMeld() {
        guard canPlay else { return }
        guard guide?.allows(.layMeld) ?? true else { return }
        defer { guide?.tableChanged() }
        let cards = selectedCards
        let options = analyzeAll(cards)
        guard let first = options.first else {
            say(L.invalidMeld, warn: true)
            return
        }
        // Also when staging: going down with your whole hand is not possible either.
        if let problem = layingProblem(0, Set(cards.map(\.id))) { return warn(problem) }
        if options.count > 1 {
            jokerChoice = JokerChoice(target: .newMeld, cardIDs: cards.map(\.id), options: options)
            return
        }
        layMeld(cards, as: first)
    }

    /// Lays the cards as a meld, with the jokers as in `info`.
    private func layMeld(_ cards: [Card], as info: MeldInfo) {
        if players[0].opened {
            guard play(.meld(MeldPlan(cards, as: info))) else { return }
            selected = []
            say(L.laidDown)
        } else {
            let ids = Set(cards.map(\.id))
            players[0].hand.removeAll { ids.contains($0.id) }
            staged.append(cards)
            stagedInfo.append(info)
            selected = []
            let total = stagedTotal
            say(total >= minOpen ? L.stagedEnough(total) : L.stagedProgress(total, minOpen))
        }
        save()
    }

    func humanOpen() {
        guard canPlay, !players[0].opened else { return }
        guard guide?.allows(.goDown) ?? true else { return }
        defer { guide?.tableChanged() }
        let total = stagedTotal
        guard !staged.isEmpty, total >= minOpen else {
            say(L.needPointsToOpen(minOpen), warn: true)
            return
        }
        let plans = zip(staged, stagedInfo).map { MeldPlan($0, as: $1) }
        let ids = Set(staged.flatMap { $0 }.map(\.id))
        for cards in staged { players[0].hand.append(contentsOf: cards) }
        staged = []
        stagedInfo = []
        say(L.openedMessage(layOffNextTurn: layOffNextTurn))
        guard play(.open(plans)) else { return }
        // Online: take the cards out of your hand already, until the host sends the new state.
        if remote != nil { players[0].hand.removeAll { ids.contains($0.id) } }
        save()
    }

    func unstage() {
        guard guide?.allows(.takeBack) ?? true else { return }
        for cards in staged { players[0].hand.append(contentsOf: cards) }
        staged = []
        stagedInfo = []
        say(L.cardsTakenBack)
    }

    /// Discards the selected card. If enough is staged to go down, a question comes first (`askOpenFirst`);
    /// with `withoutOpening` you have already answered it.
    func humanDiscard(withoutOpening: Bool = false) {
        guard canPlay else { return }
        guard guide?.allows(.discard) ?? true else { return }
        defer { guide?.tableChanged() }
        let cards = selectedCards
        guard cards.count == 1, let card = cards.first else {
            say(L.selectOneToDiscard, warn: true)
            return
        }
        if !withoutOpening, !players[0].opened, !staged.isEmpty, stagedTotal >= minOpen {
            askOpenFirst = true
            return
        }
        do { _ = try check(.discard(card.id), by: 0) } catch { return warn(error) }
        let notOpened = !staged.isEmpty
        if notOpened { unstage() }
        selected = []
        say(notOpened ? L.discardedWithoutOpening : "", warn: notOpened)
        _ = play(.discard(card.id))
    }

    func undoTake() {
        guard canPlay, let t = tookID else { return }
        guard guide?.allows(.putDiscardBack) ?? true else { return }
        if staged.contains(where: { $0.contains { $0.id == t } }) { unstage() }
        guard players[0].hand.contains(where: { $0.id == t }), play(.undoTake) else { return }
        selected = []
        say(L.drawACard)
        save()
    }

    /// Without the rule "Take joker into hand": put the swapped jokers back and take the real cards into your hand again.
    func undoSwaps() {
        guard canPlay, swappedJokerPending, guide?.allows(.undoSwap) ?? true, play(.undoSwaps) else { return }
        selected = []
        say(L.playOrDiscard)
        save()
    }

    /// The selected hand cards can now join this meld on the table together.
    func selectionFits(_ meld: Meld) -> Bool {
        let cards = selectedCards
        guard canPlay, me.opened, mayChange(0, meld), !cards.isEmpty, layingProblem(0, selected) == nil else { return false }
        return analyze(meld.cards + cards) != nil
    }

    /// The jokers in this meld that you can now swap for the selected hand card.
    func swappableJokers(in meld: Meld) -> Set<Int> {
        let cards = selectedCards
        guard canPlay, me.opened, mayChange(0, meld), cards.count == 1 else { return [] }
        return Set(meld.info.layout.filter { canSwap(meld, $0, with: cards[0]) }.map(\.card.id))
    }

    /// Tap on a meld on the table: lay off, or swap a joker if you tap the joker.
    func tapMeld(_ meldID: Int, slot: Slot?) {
        guard canPlay, let mi = melds.firstIndex(where: { $0.id == meldID }) else { return }
        guard guide?.allows(.tapMeld(id: meldID, joker: slot?.card.isJoker == true)) ?? true else { return }
        defer { guide?.tableChanged() }
        guard players[0].opened else {
            say(L.mustOpenFirst(minOpen), warn: true)
            return
        }
        let cards = selectedCards
        guard !cards.isEmpty else {
            say(L.selectCardsFirst, warn: true)
            return
        }
        if let slot, slot.card.isJoker, cards.count == 1, canSwap(melds[mi], slot, with: cards[0]) {
            guard play(.swap(meld: meldID, joker: slot.card.id, card: cards[0].id)) else { return }
            // Not the joker: otherwise your next tap would put it straight back on the table.
            selected = []
            say(jokerToHand ? L.jokerSwapped : L.jokerSwappedMustPlace)
            save()
            return
        }
        let all = analyzeAll(melds[mi].cards + cards)
        guard !all.isEmpty else {
            say(L.doesNotFit, warn: true)
            return
        }
        guard mayChange(0, melds[mi]) else { return warn(MoveError.waitToLayOff) }
        if let problem = layingProblem(0, Set(cards.map(\.id))) { return warn(problem) }
        // Jokers that were already on the table keep their meaning if possible. If not (you lay off the real
        // card that the joker represented), the joker moves over and all possibilities count.
        // If more than one is left, you choose which card the joker represents.
        let kept = keptOptions(all, previous: melds[mi].info)
        let options = kept.isEmpty ? all : kept
        if options.count > 1 {
            jokerChoice = JokerChoice(target: .addTo(meldID: meldID), cardIDs: cards.map(\.id), options: options)
            return
        }
        layOff(cards, onMeld: mi, as: options[0])
    }

    /// Lays off cards on meld `mi` (with the jokers as in `info`).
    private func layOff(_ cards: [Card], onMeld mi: Int, as info: MeldInfo) {
        guard play(.layOff(meld: melds[mi].id, MeldPlan(cards, as: info))) else { return }
        selected = []
        say(L.addedToTable)
        save()
    }

    /// The player has chosen which card the joker represents: lay the meld or lay off.
    func resolveJokerChoice(_ choice: JokerChoice, with info: MeldInfo) {
        jokerChoice = nil
        guard canPlay else { return }
        defer { guide?.tableChanged() }
        let hand = players[0].hand
        let cards = choice.cardIDs.compactMap { id in hand.first { $0.id == id } }
        guard cards.count == choice.cardIDs.count else { return }
        switch choice.target {
        case .newMeld:
            layMeld(cards, as: info)
        case .addTo(let meldID):
            guard let mi = melds.firstIndex(where: { $0.id == meldID }),
                  Set(info.layout.map(\.card.id)) == Set((melds[mi].cards + cards).map(\.id)) else { return }
            layOff(cards, onMeld: mi, as: info)
        }
    }

    func sortHand(bySuit: Bool) {
        guard !players.isEmpty else { return }
        guard guide?.allows(.sort(bySuit: bySuit)) ?? true else { return }
        defer { guide?.tableChanged() }
        players[0].hand = bySuit ? players[0].hand.sortedBySuit() : players[0].hand.sortedByRank()
    }

    // MARK: - Computer players

    private func pause(_ ms: Int) async -> Bool {
        onStep?()
        if aiPauseScale > 0 {
            try? await Task.sleep(nanoseconds: UInt64(Double(ms) * aiPauseScale * 1_000_000))
            await waitForAnimations?()
        } else {
            await Task.yield()
        }
        return !Task.isCancelled && phase != .roundOver
    }

    /// A complete turn of computer player `pi`. Internal so that the tests can see it.
    func aiTurn(_ pi: Int) async {
        guard await pause(700) else { return }
        let level = players[pi].difficulty
        // If the computer takes over online in the middle of a turn, an unused taken discard goes back first.
        if phase == .play, tookCardPending(pi), let took = players[pi].hand.first(where: { $0.id == tookID }) {
            carryOut(.undoTake(took), by: pi)
        }

        // 1. Draw
        var mustUse = false
        var takeDiscard = false
        if phase == .draw, level != .easy, let top = discard.last, discardIsFree, freeCardHelps(pi, top) {
            takeDiscard = true // free: it does not have to be used
        } else if phase == .draw, level != .easy, let top = discard.last, !top.isJoker {
            let hand = players[pi].hand + [top]
            let melds = leavingDiscard(findMelds(in: hand), of: hand, using: top, keep: cardsToKeep)
            let uses = melds.contains { $0.cards.contains(top) }
            let total = melds.reduce(0) { $0 + $1.value }
            let canLayOff = players[pi].opened && hand.count > cardsToKeep
                && self.melds.contains { mayChange(pi, $0) && analyze($0.cards + [top]) != nil }
            // With one or two cards left, laying off is the only way to go out.
            mustUse = canLayOff || uses && (players[pi].opened || total >= minOpen)
            takeDiscard = mustUse
        }
        let card: Card
        if phase == .play, let last = players[pi].hand.first(where: { $0.id == tookID }) ?? players[pi].hand.last {
            card = last // a card was already drawn this turn
        } else {
            if takeDiscard, let top = discard.popLast() {
                card = top
                addLog(GameEvent(.tookFromDiscard, pi, card: card))
            } else {
                guard let top = drawFromStock() else { endRoundNoCards(); return }
                card = top
                addLog(GameEvent(.drewFromStock, pi))
            }
            players[pi].hand.append(card)
            phase = .play
        }

        guard await pause(700) else { return }

        // 2. Go down, lay melds, lay off, swap jokers
        if !players[pi].opened {
            // The hard computer searches for the best division of its hand, so that it goes down sooner.
            // A taken discard must be in it; if it is not, the melds it was taken for still are an option.
            let hand = players[pi].hand
            let divisions = level == .hard ? [bestMelds(in: hand), findMelds(in: hand)] : [findMelds(in: hand)]
            for division in divisions {
                let found = leavingDiscard(division, of: hand, using: mustUse ? card : nil, keep: cardsToKeep)
                let total = found.reduce(0) { $0 + $1.value }
                guard total >= minOpen, !mustUse || found.contains(where: { $0.cards.contains(card) }) else { continue }
                for m in found { placeMeld(pi, m.cards) }
                players[pi].opened = true
                openedThisTurn = true
                addLog(GameEvent(.wentDown, pi, total: total))
                break
            }
        } else if mustUse {
            // The taken discard goes first: other cards could take its place, or leave it as the last card.
            let hand = players[pi].hand
            let found = leavingDiscard(findMelds(in: hand), of: hand, using: card, keep: cardsToKeep)
            if let m = found.first(where: { $0.cards.contains(card) }) {
                placeMeld(pi, m.cards)
                addLog(GameEvent(.laidMelds, pi, count: 1))
            } else if let mi = melds.firstIndex(where: { mayChange(pi, $0) && analyze($0.cards + [card]) != nil }) {
                addTo(pi, meld: mi, [card])
                addLog(GameEvent(.addedCards, pi, cards: [card]))
            }
        }
        if players[pi].opened {
            // The easy computer only looks around once and does not swap jokers.
            for _ in 0..<(level == .easy ? 1 : 30) {
                var changed = false

                swapSearch: for mi in melds.indices where level != .easy && mayChange(pi, melds[mi]) {
                    for slot in melds[mi].info.layout where slot.card.isJoker {
                        if let c = players[pi].hand.first(where: { canSwap(melds[mi], slot, with: $0) }) {
                            swapJoker(pi, meld: mi, slot, with: c)
                            addLog(GameEvent(.swappedJoker, pi))
                            changed = true
                            break swapSearch
                        }
                    }
                }

                let found = leavingDiscard(findMelds(in: players[pi].hand), of: players[pi].hand, keep: cardsToKeep)
                if !found.isEmpty {
                    for m in found { placeMeld(pi, m.cards) }
                    addLog(GameEvent(.laidMelds, pi, count: found.count))
                    changed = true
                }

                var laidOff = 0
                for c in players[pi].hand {
                    if level == .easy && laidOff >= 1 { break }
                    if players[pi].hand.count <= cardsToKeep { break }
                    guard players[pi].hand.contains(c) else { continue }
                    // The computer keeps a joker, until it has too few cards left for a new meld and a discard.
                    if c.isJoker && players[pi].hand.count > 3 { continue }
                    if let mi = melds.firstIndex(where: { mayChange(pi, $0) && analyze($0.cards + [c]) != nil }) {
                        addTo(pi, meld: mi, [c])
                        addLog(GameEvent(.addedCards, pi, cards: [c]))
                        laidOff += 1
                        changed = true
                    }
                }

                if !changed || players[pi].hand.count <= cardsToKeep { break }
            }
        }
        // Without the rule "Take joker into hand" a swapped joker must go back to the table;
        // if it fits nowhere, the computer undoes the swap.
        for swap in pendingSwaps(pi) {
            guard let joker = players[pi].hand.first(where: { $0.id == swap.jokerID }) else { continue }
            if players[pi].hand.count > cardsToKeep,
               let mi = melds.firstIndex(where: { mayChange(pi, $0) && analyze($0.cards + [joker]) != nil }) {
                addTo(pi, meld: mi, [joker])
                addLog(GameEvent(.addedCards, pi, cards: [joker]))
            } else {
                reverseSwap(pi, swap)
                addLog(GameEvent(.putJokerBack, pi))
            }
        }

        guard await pause(600) else { return }

        // 3. Discard
        let d = chooseDiscard(pi, avoid: card)
        players[pi].hand.removeAll { $0.id == d.id }
        discard.append(d)
        addLog(GameEvent(.discarded, pi, card: d))
        if checkOut(pi) { return }
        nextTurn()
    }

    /// Whether a free discard (one that does not have to be used immediately) improves the computer's hand:
    /// a joker, or a card that adds to the points of the melds in the hand.
    private func freeCardHelps(_ pi: Int, _ card: Card) -> Bool {
        if card.isJoker { return true }
        func value(_ hand: [Card]) -> Int { findMelds(in: hand).reduce(0) { $0 + $1.value } }
        return value(players[pi].hand + [card]) > value(players[pi].hand)
    }

    private func chooseDiscard(_ pi: Int, avoid: Card) -> Card {
        let hand = players[pi].hand
        let options = hand.filter { !$0.isJoker && $0.id != avoid.id }
        let pool = options.isEmpty ? hand : options
        let level = players[pi].difficulty
        if let card = guide?.opponentDiscard(from: hand) { return card }
        if level == .easy { return pool[computerRng.index(below: pool.count)] }
        let opponents = players.indices.filter { $0 != pi }
        let almostOut = opponents.contains { players[$0].hand.count <= 5 }
        var best = pool[0]
        var bestScore = Double.greatestFiniteMagnitude
        for c in pool {
            var use = 0.0
            for o in hand where o.id != c.id && !o.isJoker && !c.isJoker {
                if o.rank == c.rank && o.suit != c.suit { use += 3 }
                if o.suit == c.suit {
                    let d = abs(o.rank - c.rank)
                    if d == 1 { use += 3 } else if d == 2 { use += 1.5 }
                }
            }
            let fitsTable = melds.contains(where: { analyze($0.cards + [c]) != nil })
            if players[pi].opened && fitsTable { use += 5 }
            // The hard computer throws away the expensive cards first when an opponent is almost out.
            let penaltyWeight = level == .hard && almostOut ? 4.0 : 1.0
            let score = use * 10 - Double(c.penalty) * penaltyWeight
            if score < bestScore { bestScore = score; best = c }
        }
        return best
    }
}

// MARK: - Saving and loading

extension Game {
    /// Everything needed to save a game and continue it later.
    /// An open joker choice and your selection are not included: you make those again after loading.
    struct Snapshot: Codable {
        /// Version of the format, in case fields are added later.
        var version = 1
        var id: UUID
        var createdAt: Date
        var updatedAt: Date
        var finished: Bool
        var players: [Player]
        var stock: [Card]
        var discard: [Card]
        var melds: [Meld]
        var staged: [[Card]]
        var stagedInfo: [MeldInfo]
        var current: Int
        var phase: Phase
        var tookID: Int?
        var newID: Int?
        var message: String
        var warning: Bool
        var log: [String]
        var round: Int
        var minOpen: Int
        var endScore: Int
        var jokerToHand: Bool
        var exactSetSwap: Bool
        var swaps: [JokerSwap]
        var roundResult: RoundResult?
        var started: Bool
        var dealer: Int
        var meldCounter: Int
        // These are missing in games from an older version.
        var roundCodes: [RoundCode]?
        var roundCode: RoundCode?
        var cardRng: SeededGenerator?
        var computerRng: SeededGenerator?
        var freeSingleDiscard: Bool?
        var stockDrawn: Bool?
        var firstTurnsToCome: Int?
        var layOffNextTurn: Bool?
        var openedThisTurn: Bool?
        var hints: Bool?
        var replayStart: ReplayStart?
        var moves: [PlayedMove]?
        var achievementNotes: AchievementNotes?
    }

    var snapshot: Snapshot {
        Snapshot(id: id, createdAt: createdAt, updatedAt: updatedAt, finished: finished, players: players,
                 stock: stock, discard: discard, melds: melds, staged: staged, stagedInfo: stagedInfo,
                 current: current, phase: phase, tookID: tookID, newID: newID, message: message,
                 warning: warning, log: log, round: round, minOpen: minOpen, endScore: endScore,
                 jokerToHand: jokerToHand, exactSetSwap: exactSetSwap, swaps: swaps,
                 roundResult: roundResult, started: started, dealer: dealer, meldCounter: meldCounter,
                 roundCodes: roundCodes.isEmpty ? nil : roundCodes,
                 roundCode: roundCode, cardRng: cardRng, computerRng: computerRng,
                 freeSingleDiscard: freeSingleDiscard, stockDrawn: stockDrawn,
                 firstTurnsToCome: firstTurnsToCome, layOffNextTurn: layOffNextTurn,
                 openedThisTurn: openedThisTurn, hints: hints,
                 replayStart: replayStart, moves: moves.isEmpty ? nil : moves,
                 achievementNotes: achievementNotes)
    }

    /// A game as it was saved. Call `resume()` afterwards to let the computer continue.
    convenience init(snapshot s: Snapshot) {
        self.init(id: s.id)
        createdAt = s.createdAt
        updatedAt = s.updatedAt
        finished = s.finished
        players = s.players
        stock = s.stock
        discard = s.discard
        melds = s.melds
        staged = s.staged
        stagedInfo = s.stagedInfo
        current = s.current
        phase = s.phase
        tookID = s.tookID
        newID = s.newID
        message = s.message
        warning = s.warning
        log = s.log
        round = s.round
        minOpen = s.minOpen
        endScore = s.endScore
        jokerToHand = s.jokerToHand
        exactSetSwap = s.exactSetSwap
        swaps = s.swaps
        roundResult = s.roundResult
        started = s.started
        dealer = s.dealer
        meldCounter = s.meldCounter
        roundCodes = s.roundCodes ?? s.roundCode.map { [$0] } ?? []
        roundCode = s.roundCode
        if let code = s.roundCode { nextSeed = code.nextSeed }
        if let rng = s.cardRng { cardRng = rng }
        if let rng = s.computerRng { computerRng = rng }
        freeSingleDiscard = s.freeSingleDiscard ?? false
        stockDrawn = s.stockDrawn ?? false
        firstTurnsToCome = s.firstTurnsToCome ?? 0
        // A game that began without this rule is finished without it.
        layOffNextTurn = s.layOffNextTurn ?? false
        openedThisTurn = s.openedThisTurn ?? false
        hints = s.hints ?? true
        replayStart = s.replayStart
        moves = s.moves ?? []
        achievementNotes = s.achievementNotes ?? AchievementNotes()
    }
}
