import CoreGraphics
import Foundation
import Testing
@testable import Jokeren

@Suite("Kaartanimaties: de instelling")
struct CardAnimationSettingTests {
    @Test func slowIsTheDefault() {
        #expect(CardAnimation.standard == .slow)
        #expect(CardAnimation.from(nil) == .slow)
        #expect(CardAnimation.from("bestaat-niet") == .slow)
        for speed in CardAnimation.allCases { #expect(CardAnimation.from(speed.rawValue) == speed) }
        #expect(OptionKey.cardAnimation == "cardAnimation")
    }

    @Test func times() {
        #expect(CardAnimation.none.duration == 0)
        #expect(CardAnimation.none.dealDelay == 0)
        #expect(CardAnimation.none.rest == 0)
        #expect(CardAnimation.slow.duration == 0.9)
        #expect(CardAnimation.fast.duration == 0.3)
    }

    /// Uitdelen aan twee, drie of vier spelers (13 kaarten elk en één aflegkaart) blijft binnen de grens.
    @Test(arguments: [2, 3, 4], [CardAnimation.slow, .fast])
    func dealingStaysShort(players: Int, speed: CardAnimation) {
        let count = players * 13 + 1
        let stagger = speed.dealStagger(count: count)
        #expect(stagger > 0)
        #expect(Double(count - 1) * stagger + speed.duration <= speed.dealLimit + 0.001)
        #expect(CardAnimation.slow.dealLimit <= 4)
    }

    @Test func reduceMotionTurnsItOff() {
        for speed in CardAnimation.allCases {
            #expect(speed.effective(reduceMotion: true) == .none)
            #expect(speed.effective(reduceMotion: false) == speed)
        }
    }

    @Test func namesInBothLanguages() {
        let dutch = Strings(language: .dutch), english = Strings(language: .english)
        #expect(dutch.cardAnimations == "Kaartanimaties")
        #expect(english.cardAnimations == "Card animations")
        #expect(CardAnimation.allCases.map(dutch.cardAnimationName) == ["Geen", "Langzaam", "Snel"])
        #expect(CardAnimation.allCases.map(english.cardAnimationName) == ["None", "Slow", "Fast"])
    }

    /// De Instellingen-app gebruikt dezelfde sleutel, waarden, standaard en namen als de app.
    @Test(arguments: [Language.dutch, .english])
    func settingsBundleMatches(language: Language) throws {
        let bundle = try #require(Bundle.main.url(forResource: "Settings", withExtension: "bundle"))
        let root = try #require(NSDictionary(contentsOf: bundle.appending(path: "Root.plist")))
        let items = try #require(root["PreferenceSpecifiers"] as? [[String: Any]])
        let item = try #require(items.first { $0["Key"] as? String == CardAnimation.settingKey })
        #expect(item["DefaultValue"] as? String == CardAnimation.standard.rawValue)
        #expect(item["Values"] as? [String] == CardAnimation.allCases.map(\.rawValue))

        let code = language == .dutch ? "nl" : "en"
        let texts = try #require(NSDictionary(contentsOf: bundle.appending(path: "\(code).lproj/Root.strings")) as? [String: String])
        let titles = try #require(item["Titles"] as? [String])
        let strings = Strings(language: language)
        #expect(titles.map { texts[$0] } == CardAnimation.allCases.map(strings.cardAnimationName))
        #expect(texts[try #require(item["Title"] as? String)] == strings.cardAnimations)
        #expect(texts["CardAnimationsFooter"] == strings.cardAnimationsFooter)
    }
}

@Suite("Kaartanimaties: welke kaarten bewegen")
@MainActor
struct CardMovesTests {
    private func moves(_ game: Game, _ action: () -> Void) -> [CardMove] {
        let before = game.tableCards
        action()
        return game.tableCards.moves(since: before)
    }

    @Test func drawingFromBothPiles() {
        let game = makeGame(hands: [cards("2S 3H"), cards("4S 5H", from: 20)],
                            stock: cards("9D", from: 40), discard: cards("7C 8C", from: 50))
        #expect(moves(game) { game.humanDraw(fromDiscard: false) }
                == [CardMove(card: cards("9D", from: 40)[0], from: .stock, to: .hand)])

        let other = makeGame(hands: [cards("2S 3H"), cards("4S 5H", from: 20)],
                             stock: cards("9D", from: 40), discard: cards("7C 8C", from: 50))
        let taken = CardMove(card: cards("7C 8C", from: 50)[1], from: .discard, to: .hand)
        #expect(moves(other) { other.humanDraw(fromDiscard: true) } == [taken])
        #expect(!taken.startsFaceDown)
        // En weer terug.
        #expect(moves(other) { other.undoTake() } == [CardMove(card: taken.card, from: .hand, to: .discard)])
    }

    @Test func sortingAndSelectingMoveNothing() {
        let game = makeGame(hands: [cards("9S 3H 5C"), cards("4S", from: 20)])
        #expect(moves(game) { game.sortHand(bySuit: false); game.select("3H") }.isEmpty)
    }

    @Test func reshuffledCardComesFromTheStock() {
        let game = makeGame(hands: [cards("2S 3H"), cards("4S 5H", from: 20)], discard: cards("7C 8C", from: 50))
        #expect(moves(game) { game.humanDraw(fromDiscard: false) }
                == [CardMove(card: cards("7C", from: 50)[0], from: .stock, to: .hand)])
    }

    @Test func stagingTakingBackAndGoingDown() {
        let game = makeGame(hands: [cards("10S 10H 10D 2C 3D"), cards("4S 5H", from: 20)], phase: .play)
        let laid = moves(game) { game.select("10S 10H 10D"); game.humanMeld() }
        #expect(laid.count == 3 && laid.allSatisfy { $0.from == .hand && $0.to == .staged })
        let back = moves(game) { game.unstage() }
        #expect(back.count == 3 && back.allSatisfy { $0.from == .staged && $0.to == .hand })
        game.select("10S 10H 10D")
        game.humanMeld()
        let down = moves(game) { game.humanOpen() }
        #expect(down.count == 3 && down.allSatisfy { $0.from == .staged && $0.to == .meld(game.melds[0].id) })
    }

    @Test func layingOffAndSwappingAJoker() {
        let table = meld("5H * 7H", id: 4)
        let game = makeGame(hands: [cards("6H 8H 2C 3D"), cards("4S 5H", from: 20)], melds: [table],
                            opened: [true, true], phase: .play)
        game.select("8H")
        let off = moves(game) { game.tapMeld(4, slot: nil) }
        #expect(off == [CardMove(card: cards("6H 8H")[1], from: .hand, to: .meld(4))])

        game.select("6H")
        let slot = game.melds[0].info.layout.first { $0.card.isJoker }
        let swap = moves(game) { game.tapMeld(4, slot: slot) }
        #expect(swap.count == 2)
        #expect(swap.contains(CardMove(card: cards("6H")[0], from: .hand, to: .meld(4))))
        #expect(swap.contains(CardMove(card: slot?.card, from: .meld(4), to: .hand)))
    }

    // MARK: Op volgorde: kaarten vertrekken zoals de combinatie ligt, van links naar rechts

    private func selected(_ game: Game, _ ids: [Int]) -> [Card] {
        ids.compactMap { id in game.me.hand.first { $0.id == id } }
    }

    /// De hand staat in de volgorde 1-3-2, dus de kaarten worden ook zo gekozen.
    @Test(arguments: ["5H 7H 6H", "10S 10D 10H", "5H 7H *", "* 7H 6H"])
    func newMeldLeavesInTableOrder(hand: String) {
        let game = makeGame(hands: [cards(hand + " 2C 3D"), cards("4S 5H", from: 20)], opened: [true, false], phase: .play)
        game.selected = [0, 1, 2]
        let laid = moves(game) {
            game.humanMeld()
            // Kan de joker meer kaarten zijn, dan kies je de eerste mogelijkheid.
            if let choice = game.jokerChoice { game.resolveJokerChoice(choice, with: choice.options[0]) }
        }
        #expect(laid.count == 3)
        #expect(laid.map(\.card) == game.melds[0].info.layout.map(\.card))
    }

    @Test func stagingAndGoingDownKeepTableOrder() {
        let game = makeGame(hands: [cards("5H 7H * 10S 10D 10H 2C"), cards("4S 5H", from: 20)], phase: .play)
        game.selected = [0, 1, 2]
        let run = moves(game) { game.humanMeld() }
        #expect(run.map(\.card?.id) == [0, 2, 1]) // de joker ligt in het midden
        #expect(run.map(\.card) == game.stagedInfo[0].layout.map(\.card))
        game.selected = [3, 4, 5]
        let set = moves(game) { game.humanMeld() }
        #expect(set.map(\.card) == game.stagedInfo[1].layout.map(\.card))

        let down = moves(game) { game.humanOpen() }
        #expect(down.count == 6 && down.allSatisfy { $0.from == .staged })
        #expect(down.map(\.card) == game.melds.flatMap { $0.info.layout.map(\.card) })
        // De ene combinatie na de andere.
        #expect(down.map(\.to) == game.melds.flatMap { Array(repeating: CardPlace.meld($0.id), count: 3) })
    }

    @Test func layingOffSeveralCardsKeepsTableOrder() {
        let game = makeGame(hands: [cards("9H 8H 3H 4H 2C"), cards("4S 5H", from: 20)], melds: [meld("5H 6H 7H", id: 4)],
                            opened: [true, true], phase: .play)
        game.selected = [0, 1, 2, 3]
        let off = moves(game) { game.tapMeld(4, slot: nil) }
        #expect(off.map(\.card?.id) == [2, 3, 1, 0])
    }

    @Test func opponentGoesDownInTableOrder() throws {
        let game = makeGame(hands: [cards("2S 3H"), cards("5H 7H 6H 10S 10D * 4C", from: 20)], opened: [false, false], phase: .play)
        game.current = 1
        let hand = game.players[1].hand
        let plans = try [Array(hand[0..<3]), Array(hand[3..<6])].map { MeldPlan($0, as: try #require(analyze($0))) }
        var error: Error?
        let down = moves(game) { do { try game.perform(.open(plans), by: 1) } catch let e { error = e } }
        #expect(error == nil)
        #expect(down.count == 6 && down.allSatisfy { $0.from == .seat(1) })
        #expect(down.map(\.card) == game.melds.flatMap { $0.info.layout.map(\.card) })
    }

    /// Een kaart die rechtstreeks van de aflegstapel op tafel komt, gaat niet voor zijn beurt.
    @Test func cardFromTheDiscardWaitsItsTurn() {
        let game = makeGame(hands: [cards("2S 3H"), cards("5H 6H 4C", from: 20)], discard: cards("7H", from: 50))
        game.current = 1
        let laid = moves(game) {
            let run = [game.players[1].hand[0], game.players[1].hand[1], game.discard.removeLast()]
            game.players[1].hand.removeFirst(2)
            game.melds.append(Meld(id: 9, ownerID: 1, cards: run, info: analyze(run)!))
        }
        #expect(laid.map(\.card?.id) == [20, 21, 50])
    }

    /// Een kaart die een tegenstander van de gedekte stapel pakt, blijft geheim.
    @Test func opponentDrawIsSecret() {
        let game = makeGame(hands: [cards("2S 3H"), cards("4S 5H", from: 20)], stock: cards("9D 8D", from: 40),
                            discard: cards("7C", from: 50))
        game.current = 1
        let drawn = moves(game) { game.players[1].hand.append(game.stock.removeLast()) }
        #expect(drawn == [CardMove(card: nil, from: .stock, to: .seat(1))])
        #expect(drawn[0].startsFaceDown && drawn[0].endsFaceDown)
    }

    @Test func opponentTakesTheDiscardOpenly() {
        let game = makeGame(hands: [cards("2S 3H"), cards("4S 5H", from: 20)], discard: cards("7C 8C", from: 50))
        game.current = 1
        let taken = moves(game) { game.players[1].hand.append(game.discard.removeLast()) }
        #expect(taken == [CardMove(card: cards("7C 8C", from: 50)[1], from: .discard, to: .seat(1))])
        #expect(!taken[0].startsFaceDown && !taken[0].endsFaceDown)
    }

    /// Ruilt een tegenstander een joker, dan pakt hij geen kaart van de stapel.
    @Test func opponentSwapsAJokerAndDiscards() throws {
        let game = makeGame(hands: [cards("2S 3H"), cards("6H 9C 4C", from: 20)], stock: cards("9D", from: 40),
                            discard: cards("7C", from: 50), melds: [meld("5H * 7H", id: 4)],
                            opened: [true, true], phase: .play)
        game.current = 1
        let joker = try #require(game.melds[0].info.layout.first { $0.card.isJoker }?.card)
        let swap = moves(game) { try? game.perform(.swap(meld: 4, joker: joker.id, card: 20), by: 1) }
        #expect(swap.count == 2)
        #expect(swap.contains(CardMove(card: cards("6H", from: 20)[0], from: .seat(1), to: .meld(4))))
        #expect(swap.contains(CardMove(card: joker, from: .meld(4), to: .seat(1))))

        let discarded = moves(game) { try? game.perform(.discard(21), by: 1) }
        #expect(discarded == [CardMove(card: cards("6H 9C", from: 20)[1], from: .seat(1), to: .discard)])
    }

    @Test func dealGoesAroundTheTableAndHidesOtherHands() throws {
        let game = Game()
        game.newGame(opponents: 2, minOpen: 30, endScore: 100, humans: [0, 1, 2])
        #expect(game.freshDeal)
        let deal = try #require(game.tableCards.deal)
        #expect(deal.count == 3 * 13 + 1)
        #expect(deal.filter { $0.to == .hand }.compactMap(\.card) == game.me.hand)
        #expect(deal.filter { $0.to == .seat(1) || $0.to == .seat(2) }.allSatisfy { $0.card == nil })
        #expect(deal.last?.to == .discard)
        // Wie begint, krijgt de eerste kaart.
        #expect(deal[0].to == (game.current == 0 ? .hand : .seat(game.current)))
        // Een hervat spel deelt niet opnieuw uit, en na een zet valt er niets meer uit te delen.
        #expect(!Game(snapshot: game.snapshot).freshDeal)
        try game.perform(.draw(fromDiscard: false), by: game.current)
        #expect(game.tableCards.deal == nil)
    }

    @Test func anotherRoundMovesNothing() {
        let game = makeGame(hands: [cards("2S 3H"), cards("4S", from: 20)])
        #expect(moves(game) { game.round += 1; game.players[0].hand = cards("5S 6S", from: 60) }.isEmpty)
    }
}

@Suite("Kaartanimaties: vliegen en wachten")
@MainActor
struct CardAnimatorTests {
    private let pile = CGRect(x: 0, y: 0, width: 40, height: 60)

    private func table(_ speed: CardAnimation) -> (Game, CardAnimator) {
        let game = makeGame(hands: [cards("2S 3H 4D"), cards("4S 5H", from: 20)], stock: cards("9D 8D 7D", from: 40),
                            discard: cards("7C 8C", from: 50))
        let animator = CardAnimator()
        for place in [CardPlace.stock, .discard, .seat(1)] { animator.setFrame(pile, for: .init(place: place)) }
        for card in game.me.hand { animator.setFrame(pile, for: .init(place: .hand, card: card.id)) }
        animator.attach(game, speed: speed)
        return (game, animator)
    }

    @Test func cardIsHiddenUntilItArrives() async {
        let (game, animator) = table(.fast)
        #expect(animator.flights.isEmpty) // een hervat spel begint zonder beweging
        game.humanDraw(fromDiscard: false)
        animator.update(.fast)
        #expect(animator.flights.count == 1)
        #expect(animator.isArriving(42, at: .hand))
        let start = Date()
        await animator.idle()
        #expect(Date().timeIntervalSince(start) >= 0.25)
        #expect(!animator.isArriving(42, at: .hand))
    }

    @Test func noneMovesAndWaitsForNothing() async {
        let (game, animator) = table(.none)
        game.humanDraw(fromDiscard: false)
        animator.update(.none)
        #expect(animator.flights.isEmpty)
        let start = Date()
        await animator.idle()
        #expect(Date().timeIntervalSince(start) < 0.1)
    }

    @Test func fastTappingContinuesFromWhereTheCardIs() {
        let (game, animator) = table(.slow)
        animator.setFrame(CGRect(x: 100, y: 0, width: 40, height: 60), for: .init(place: .hand, card: 51))
        let now = Date()
        game.humanDraw(fromDiscard: true)
        animator.update(.slow, now: now)
        game.humanDraw(fromDiscard: true) // dubbel tikken doet niets
        animator.update(.slow, now: now)
        #expect(animator.flights.count == 1)
        game.undoTake()
        animator.update(.slow, now: now.addingTimeInterval(0.45))
        #expect(animator.flights.count == 1)
        #expect(abs((animator.flights.first?.origin.minX ?? 0) - 50) < 1)
    }

    /// Wat later in de combinatie ligt, vertrekt later, komt later aan en vliegt erbovenop.
    @Test func meldLandsFromLeftToRight() {
        let game = makeGame(hands: [cards("5H 7H 6H 2C"), cards("4S 5H", from: 20)], opened: [true, false], phase: .play)
        let animator = CardAnimator()
        for card in game.me.hand { animator.setFrame(pile, for: .init(place: .hand, card: card.id)) }
        animator.attach(game, speed: .slow)
        game.selected = [0, 1, 2]
        game.humanMeld()
        animator.update(.slow)
        let flights = animator.flights
        #expect(flights.map(\.move.card?.id) == [0, 2, 1])
        #expect(zip(flights, flights.dropFirst()).allSatisfy { $0.start < $1.start && $0.end < $1.end })
    }

    @Test func opponentMovesQueueUp() {
        let (game, animator) = table(.slow)
        game.current = 1
        animator.update(.slow)
        let now = Date()
        game.players[1].hand.append(game.stock.removeLast())
        animator.update(.slow, now: now)
        game.discard.append(game.players[1].hand.removeFirst())
        animator.update(.slow, now: now.addingTimeInterval(0.2))
        #expect(animator.flights.count == 2)
        #expect(animator.flights[1].start == animator.flights[0].end)
    }

    @Test func leavingTheTableStopsWaiting() async {
        let (game, animator) = table(.slow)
        #expect(game.waitForAnimations != nil)
        game.humanDraw(fromDiscard: false)
        animator.update(.slow)
        animator.detach()
        #expect(game.waitForAnimations == nil)
        #expect(animator.flights.isEmpty)
        let start = Date()
        await animator.idle()
        #expect(Date().timeIntervalSince(start) < 0.1)
    }

    /// De computer wacht met zijn volgende stap tot de vorige kaart ligt.
    @Test func computerWaitsForTheAnimation() async {
        let game = makeGame(hands: [cards("2S 3H 4D"), cards("4S 5H 9C", from: 20)], stock: cards("9D 8D 7D", from: 40),
                            discard: cards("7C", from: 50))
        game.current = 1
        game.aiPauseScale = 0.001
        var waits = 0
        game.waitForAnimations = { waits += 1 }
        await game.aiTurn(1)
        #expect(waits == 3)
        #expect(game.isMyTurn)
    }
}
