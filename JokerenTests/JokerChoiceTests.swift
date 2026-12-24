import Foundation
import Testing
@testable import Jokeren

@Suite("Kiezen wat de joker voorstelt")
struct JokerChoiceAnalyzeTests {
    @Test func setWithTwoMissingSuitsHasTwoOptions() {
        let options = analyzeAll(cards("AD AS *"))
        #expect(options.map(\.jokerMeanings) == [[JokerMeaning(rank: 1, suit: .hearts)],
                                                 [JokerMeaning(rank: 1, suit: .clubs)]])
    }

    @Test func setWithOneMissingSuitHasOneOption() {
        #expect(analyzeAll(cards("AD AS AH *")).count == 1)
    }

    @Test func setWithTwoJokersHasOneOption() {
        #expect(analyzeAll(cards("AD AS * *")).count == 1)
    }

    @Test func runCanExtendBothWays() {
        let options = analyzeAll(cards("6H 7H *"))
        #expect(options.map { $0.jokerMeanings.map(\.rank) } == [[5], [8]])
        #expect(options.map(\.value) == [18, 21])
    }

    @Test func gapInRunHasOneOption() {
        let options = analyzeAll(cards("6H 8H *"))
        #expect(options.count == 1)
        #expect(options[0].jokerMeanings.map(\.rank) == [7])
    }

    @Test func jokerNextToQueenAndKing() {
        // Jack or high ace.
        #expect(analyzeAll(cards("VS HS *")).map { $0.jokerMeanings.map(\.rank) } == [[11], [14]])
    }

    @Test func twoJokersInRun() {
        #expect(analyzeAll(cards("6H 7H * *")).map { $0.jokerMeanings.map(\.rank) } == [[4, 5], [5, 8], [8, 9]])
    }

    @Test func noJokerHasOneOption() {
        #expect(analyzeAll(cards("5H 6H 7H")).count == 1)
        #expect(analyzeAll(cards("5H 6S 7H")).isEmpty)
    }

    @Test func defaultAnalysisIsOneOfTheOptions() {
        for spec in ["AD AS *", "6H 7H *", "VS HS *", "6H 7H * *", "2C 3C *", "AC 2C *"] {
            let best = analyze(cards(spec))!
            #expect(analyzeAll(cards(spec)).contains { $0.jokerMeanings == best.jokerMeanings })
        }
    }
}

@MainActor
@Suite("Jokerdialoog in het spel")
struct JokerChoiceGameTests {
    @Test func ambiguousSetAsksAndUsesChoice() throws {
        let game = makeGame(hands: [cards("AD AS * 2C")], opened: [true], phase: .play)
        game.select("AD AS *")
        game.humanMeld()
        let choice = try #require(game.jokerChoice)
        #expect(choice.options.count == 2)
        #expect(game.melds.isEmpty)
        let clubs = try #require(choice.options.first { $0.jokerMeanings.first?.suit == .clubs })
        game.resolveJokerChoice(choice, with: clubs)
        #expect(game.jokerChoice == nil)
        #expect(game.melds.count == 1)
        #expect(game.melds[0].info.jokerMeanings == [JokerMeaning(rank: 1, suit: .clubs)])
        #expect(game.players[0].hand.count == 1)
    }

    @Test func gapNeedsNoDialog() {
        let game = makeGame(hands: [cards("6H 8H * 2C")], opened: [true], phase: .play)
        game.select("6H 8H *")
        game.humanMeld()
        #expect(game.jokerChoice == nil)
        #expect(game.melds.count == 1)
    }

    @Test func choiceIsKeptWhileStaged() throws {
        let game = makeGame(hands: [cards("6H 7H * 2C")], phase: .play)
        game.select("6H 7H *")
        game.humanMeld()
        let choice = try #require(game.jokerChoice)
        game.resolveJokerChoice(choice, with: choice.options[0]) // joker = 5
        #expect(game.stagedTotal == 18)
        game.minOpen = 18
        game.humanOpen()
        #expect(game.melds[0].info.layout.map(\.rank) == [5, 6, 7])
    }

    @Test func ruleOnChosenSuitDecidesSwap() throws {
        let game = makeGame(hands: [cards("AD AS * AH AC 2C")], opened: [true], phase: .play)
        game.exactSetSwap = true
        game.select("AD AS *")
        game.humanMeld()
        let choice = try #require(game.jokerChoice)
        let hearts = try #require(choice.options.first { $0.jokerMeanings.first?.suit == .hearts })
        game.resolveJokerChoice(choice, with: hearts)
        let slot = try #require(game.melds[0].info.layout.first { $0.card.isJoker })
        #expect(!game.canSwap(game.melds[0], slot, with: game.players[0].hand.first { $0.suit == .clubs }!))
        #expect(game.canSwap(game.melds[0], slot, with: game.players[0].hand.first { $0.suit == .hearts }!))
    }

    @Test func ruleOffAnyMissingSuitMaySwap() throws {
        let game = makeGame(hands: [cards("AD AS * AH AC 2C")], opened: [true], phase: .play)
        #expect(!game.exactSetSwap)
        game.select("AD AS *")
        game.humanMeld()
        let choice = try #require(game.jokerChoice)
        let hearts = try #require(choice.options.first { $0.jokerMeanings.first?.suit == .hearts })
        game.resolveJokerChoice(choice, with: hearts)
        let slot = try #require(game.melds[0].info.layout.first { $0.card.isJoker })
        #expect(game.canSwap(game.melds[0], slot, with: game.players[0].hand.first { $0.suit == .clubs }!))
        #expect(game.canSwap(game.melds[0], slot, with: game.players[0].hand.first { $0.suit == .hearts }!))
    }

    @Test func exactSetSwapOptionIsOffByDefault() throws {
        let defaults = try #require(UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)"))
        #expect(!GameSetup.load(defaults).exactSetSwap)
        defaults.set(true, forKey: OptionKey.exactSetSwap)
        #expect(GameSetup.load(defaults).exactSetSwap)
        #expect(Strings(language: .dutch).optionsSummary(GameSetup(exactSetSwap: true))
                == "Uitkomen vanaf 30 · 100 strafpunten · joker op hand · joker alleen gekozen kleur")
    }

    @Test func jokerKeepsMeaningWhenAddingCards() throws {
        let game = makeGame(hands: [cards("6H 7H * 8H 2C")], opened: [true], phase: .play)
        game.select("6H 7H *")
        game.humanMeld()
        let choice = try #require(game.jokerChoice)
        game.resolveJokerChoice(choice, with: choice.options[0]) // joker = 5
        game.select("8H")
        game.tapMeld(game.melds[0].id, slot: nil)
        #expect(game.melds[0].info.layout.map(\.rank) == [5, 6, 7, 8])
    }

    @Test func addingAmbiguousJokerAsks() throws {
        let table = meld("5H 6H 7H", id: 3)
        let game = makeGame(hands: [cards("* 2C")], melds: [table], opened: [true], phase: .play)
        game.select("*")
        game.tapMeld(3, slot: nil)
        let choice = try #require(game.jokerChoice)
        #expect(choice.options.map { $0.jokerMeanings.map(\.rank) } == [[4], [8]])
        game.resolveJokerChoice(choice, with: choice.options[0])
        #expect(game.melds[0].info.layout.map(\.rank) == [4, 5, 6, 7])
    }

    @Test func addingJokerToThreeFourFiveAsksTwoOrSix() throws {
        let game = makeGame(hands: [cards("* 2C")], melds: [meld("3H 4H 5H", id: 3)], opened: [true], phase: .play)
        game.select("*")
        game.tapMeld(3, slot: nil)
        let choice = try #require(game.jokerChoice)
        #expect(choice.options.map { $0.jokerMeanings.map(\.rank) } == [[2], [6]])
        #expect(game.melds[0].cards.count == 3)
        #expect(game.players[0].hand.count == 2)
        game.resolveJokerChoice(choice, with: choice.options[1])
        #expect(game.melds[0].info.layout.map(\.rank) == [3, 4, 5, 6])
        #expect(game.players[0].hand.count == 1)
    }

    /// If there is already a joker in the run, it keeps its value and you only choose for the new one.
    @Test(arguments: [0, 1])
    func addingJokerToRunWithJokerAsks(pick: Int) throws {
        // Joker on the table = 5.
        let table = meld("3H 4H *", id: 3)
        let oldJoker = try #require(table.cards.first { $0.isJoker })
        let game = makeGame(hands: [cards("* 2C")], melds: [table], opened: [true], phase: .play)
        game.select("*")
        game.tapMeld(3, slot: nil)
        let choice = try #require(game.jokerChoice)
        #expect(choice.options.map { $0.jokerMeanings.map(\.rank) } == [[2, 5], [5, 6]])
        game.resolveJokerChoice(choice, with: choice.options[pick])
        let layout = game.melds[0].info.layout
        #expect(layout.map(\.rank) == [[2, 3, 4, 5], [3, 4, 5, 6]][pick])
        #expect(layout.first { $0.card.id == oldJoker.id }?.rank == 5)
        #expect(Set(layout.map(\.card.id)).count == 4)
    }

    @Test func addingJokerToSetWithJokerNeedsNoDialog() throws {
        let game = makeGame(hands: [cards("* 2C")], melds: [meld("AD AS *", id: 3)], opened: [true], phase: .play)
        let before = try #require(game.melds[0].info.layout.first { $0.card.isJoker })
        game.select("*")
        game.tapMeld(3, slot: nil)
        #expect(game.jokerChoice == nil)
        #expect(game.melds[0].cards.count == 4)
        #expect(game.melds[0].info.layout.contains(before))
    }

    /// The real 5 takes the joker's position: the joker moves to 2 or 6.
    @Test func addingRealCardOfJokerAsksWhereJokerGoes() throws {
        let game = makeGame(hands: [cards("5H 2C")], melds: [meld("3H 4H *", id: 3)], opened: [true], phase: .play)
        game.select("5H")
        game.tapMeld(3, slot: nil)
        let choice = try #require(game.jokerChoice)
        #expect(choice.options.map { $0.jokerMeanings.map(\.rank) } == [[2], [6]])
        game.resolveJokerChoice(choice, with: choice.options[0])
        #expect(game.melds[0].info.layout.map(\.rank) == [2, 3, 4, 5])
    }

    @Test func cancelLeavesEverything() throws {
        let game = makeGame(hands: [cards("AD AS * 2C")], opened: [true], phase: .play)
        game.select("AD AS *")
        game.humanMeld()
        game.jokerChoice = nil
        #expect(game.melds.isEmpty)
        #expect(game.players[0].hand.count == 4)
    }
}
