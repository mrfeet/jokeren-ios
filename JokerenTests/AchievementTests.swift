import Foundation
import Testing
@testable import Jokeren

@MainActor
@Suite("Achievements")
struct AchievementTests {
    let defaults = UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)")!
    let tracker: AchievementTracker

    init() {
        Language.current = .dutch
        tracker = AchievementTracker(defaults: defaults)
    }

    private func game(_ hands: [String], discard: String = "", melds: [Meld] = [], opened: [Bool] = [],
                      phase: Phase = .play, minOpen: Int = 30, endScore: Int = 100, round: Int = 1) -> Game {
        let game = makeGame(hands: hands.enumerated().map { cards($1, from: $0 * 50) }, stock: cards("4S 7D 9C", from: 200),
                            discard: cards(discard, from: 300), melds: melds, opened: opened, phase: phase,
                            minOpen: minOpen, endScore: endScore)
        game.round = round
        game.achievements = tracker
        return game
    }

    private func lay(_ names: String, _ game: Game) {
        game.select(names)
        game.humanMeld()
        if let choice = game.jokerChoice { game.resolveJokerChoice(choice, with: choice.options.max { $0.value < $1.value }!) }
    }

    // MARK: Moves

    @Test func goingDownWithoutJoker() {
        let game = game(["10H BH VH 2C 3C", "5H"])
        lay("10H BH VH", game)
        #expect(tracker.earned.isEmpty, "klaarleggen is nog niet uitkomen")
        game.humanOpen()
        #expect(tracker.earned == [.wentDown, .withoutJoker])
    }

    @Test func goingDownWithJoker() {
        let game = game(["10H BH * 2C 3C", "5H"])
        lay("10H BH *", game)
        game.humanOpen()
        #expect(tracker.earned == [.wentDown])
    }

    @Test func tooFewPointsIsNotGoingDown() {
        let game = game(["2H 3H 4H 2C 3C", "5H"])
        lay("2H 3H 4H", game)
        game.humanOpen()
        #expect(tracker.earned.isEmpty)
    }

    @Test func longRunNeedsSevenCards() {
        let six = game(["2H 3H 4H 5H 6H 7H 2C", "5H"], opened: [true, true])
        lay("2H 3H 4H 5H 6H 7H", six)
        #expect(!tracker.isEarned(.longRun))
        let seven = game(["2H 3H 4H 5H 6H 7H 8H 2C", "5H"], opened: [true, true])
        lay("2H 3H 4H 5H 6H 7H 8H", seven)
        #expect(tracker.isEarned(.longRun))
    }

    @Test func longRunWhileGoingDown() {
        let game = game(["2H 3H 4H 5H 6H 7H 8H 2C", "5H"])
        lay("2H 3H 4H 5H 6H 7H 8H", game)
        game.humanOpen()
        #expect(tracker.isEarned(.longRun))
    }

    @Test func swappingAJoker() throws {
        let game = game(["7H 2C", "5H"], melds: [meld("5H 6H *")], opened: [true, true])
        let slot = try #require(game.melds[0].info.layout.first { $0.card.isJoker })
        game.select("2C")
        game.tapMeld(0, slot: slot)
        #expect(tracker.earned.isEmpty)
        let fitting = Card(id: 0, suit: slot.suit, rank: slot.rank == 14 ? 1 : slot.rank)
        game.players[0].hand = [fitting] + cards("2C 3D", from: 1)
        game.selected = [0]
        game.tapMeld(0, slot: slot)
        #expect(tracker.earned == [.jokerThief])
    }

    // MARK: Results

    @Test func allAtOnce() {
        let game = game(["10H BH VH 2C", "5H 6H"])
        lay("10H BH VH", game)
        game.humanOpen()
        game.select("2C")
        game.humanDiscard()
        #expect(game.phase == .roundOver)
        #expect(tracker.isEarned(.allAtOnce))
        #expect(tracker.count(.regular) == 1)
        #expect(!tracker.isEarned(.firstWin), "alleen de ronde is gewonnen")
    }

    @Test func goingOutLaterIsNotAllAtOnce() {
        let game = game(["2C", "5H 6H"], opened: [true, false], phase: .draw)
        game.achievementNotes.openedThisTurn = true // from the previous turn
        game.players[0].hand = cards("4D 4H")
        game.melds = [meld("4C 4S 4D"), meld("5D 6D 7D", id: 1, from: 520)]
        game.humanDraw(fromDiscard: false)
        #expect(!game.achievementNotes.openedThisTurn)
    }

    @Test func threeRoundsInARow() {
        func winRound(_ game: Game, _ round: Int) {
            game.round = round
            game.phase = .play
            game.current = 0
            game.players[0].hand = cards("2C")
            game.select("2C")
            game.humanDiscard()
        }
        let game = game(["2C", "5H"], opened: [true, true])
        winRound(game, 1)
        winRound(game, 2)
        #expect(!tracker.isEarned(.threeInARow))
        winRound(game, 4) // missed a round
        #expect(!tracker.isEarned(.threeInARow))
        // The row survives saving the game.
        let loaded = Game(snapshot: game.snapshot)
        loaded.achievements = tracker
        winRound(loaded, 5)
        winRound(loaded, 6)
        #expect(tracker.isEarned(.threeInARow))
    }

    @Test func winningAGame() {
        let game = game(["2C", "5H"], opened: [true, true], minOpen: 51, round: 3)
        game.players[1].score = 98
        game.select("2C")
        game.humanDiscard()
        #expect(tracker.earned == [.firstWin, .highStakes, .cleanSlate])
        #expect(tracker.count(.champion) == 1)
    }

    @Test func penaltyPointsOrOneRoundIsNoCleanSlate() {
        let game = game(["2C", "5H"], opened: [true, true], round: 3)
        game.players[0].score = 4
        game.players[1].score = 98
        game.select("2C")
        game.humanDiscard()
        let single = self.game(["2C", "5H"], opened: [true, true], endScore: 0)
        single.select("2C")
        single.humanDiscard()
        #expect(tracker.earned == [.firstWin])
        #expect(tracker.count(.champion) == 2)
    }

    // MARK: Consolation prizes

    /// Anna goes out in her turn; you hold these cards.
    private func loseRound(_ hand: String, opened: Bool = false, endScore: Int = 100, round: Int = 1) async {
        let game = game([hand, "4C"], melds: [meld("5D 6D 7D"), meld("9S 10S BS", id: 1, from: 520)],
                        opened: [opened, true], phase: .draw, endScore: endScore, round: round)
        game.current = 1
        game.stock = cards("8D", from: 200)
        await game.aiTurn(1)
        #expect(game.roundResult?.winner == 1)
    }

    @Test func losingWithAFullHand() async {
        await loseRound("2C 2D 3H 3S 4H 4S 5C 6C 7H 8S 9H 10C 2S")
        #expect(tracker.earned == [.fullHand])
    }

    @Test func losingAfterGoingDown() async {
        await loseRound("2C 2D", opened: true)
        #expect(tracker.earned.isEmpty)
    }

    static let hundred = "* * HH HD VH VC 10C 2S 3S 4H 5C 6C 7H"

    @Test func hundredPointsInTheFirstRound() async {
        await loseRound(Self.hundred)
        #expect(tracker.earned == [.fullHand, .falseStart])
    }

    @Test(arguments: [(200, 1), (0, 1), (100, 2)])
    func noFalseStart(endScore: Int, round: Int) async {
        await loseRound(Self.hundred, endScore: endScore, round: round)
        #expect(tracker.earned == [.fullHand])
    }

    // MARK: Keeping and sending

    @Test func progressIsSentAndKept() {
        var sent: [[Achievement: Double]] = []
        tracker.add(.regular)
        tracker.add(.wentDown)
        tracker.signedIn(as: "A", known: [:]) { sent.append($0) }
        #expect(sent == [[.regular: 1, .wentDown: 100]], "wat zonder inloggen is verdiend, volgt alsnog")
        tracker.add(.champion)
        tracker.add(.wentDown)
        #expect(sent.count == 2 && sent.last == [.champion: 2], "niet nog eens wat al verdiend is")
        tracker.signedOut()
        tracker.add(.champion)
        #expect(sent.count == 2)
        #expect(AchievementTracker(defaults: defaults).count(.champion) == 2)
    }

    @Test func furthestProgressCounts() {
        var sent: [[Achievement: Double]] = []
        for _ in 0..<3 { tracker.add(.regular) }
        tracker.add(.champion)
        tracker.signedIn(as: "A", known: [.regular: 29, .champion: 2, .firstWin: 100]) { sent.append($0) }
        #expect(tracker.count(.regular) == 29)
        #expect(tracker.isEarned(.firstWin))
        #expect(sent.isEmpty)
    }

    @Test func anotherPlayerStartsAfresh() {
        tracker.add(.firstWin)
        tracker.signedIn(as: "A", known: [:]) { _ in }
        var sent: [[Achievement: Double]] = []
        tracker.signedIn(as: "B", known: [.regular: 5]) { sent.append($0) }
        #expect(tracker.earned.isEmpty && sent.isEmpty)
        #expect(tracker.count(.regular) == 5)
    }

    @Test func goalIsReachedOnce() {
        for _ in 0..<120 { tracker.add(.regular) }
        #expect(tracker.count(.regular) == 100)
        #expect(tracker.isEarned(.regular))
    }

    /// The texts and pictures for App Store Connect belong to exactly these achievements.
    @Test func listForAppStoreConnectIsComplete() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("GameCenter")
        struct Item: Decodable {
            struct Text: Decodable { let title, before, after: String }
            let id: String
            let points: Int
            let nl, en: Text
        }
        let items = try JSONDecoder().decode([Item].self, from: Data(contentsOf: folder.appendingPathComponent("achievements.json")))
        #expect(items.map(\.id) == Achievement.allCases.map(\.rawValue))
        #expect(items.allSatisfy { (1...100).contains($0.points) })
        #expect(items.reduce(0) { $0 + $1.points } <= 1000)
        for item in items {
            let image = folder.appendingPathComponent("images/\(item.id).jpg")
            #expect(FileManager.default.fileExists(atPath: image.path), "plaatje van \(item.id)")
        }
    }
}
