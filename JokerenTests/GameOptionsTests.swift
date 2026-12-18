import Foundation
import Testing
@testable import Jokeren

@Suite("Spelopties")
struct GameOptionsTests {
    @Test func defaultsWhenNothingStored() throws {
        let defaults = try #require(UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)"))
        #expect(GameSetup.load(defaults) == GameSetup(opponents: 2, minOpen: 30, endScore: 100, difficulty: .normal, jokerToHand: true))
    }

    @Test func loadsStoredOptions() throws {
        let defaults = try #require(UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)"))
        defaults.set(3, forKey: OptionKey.opponents)
        defaults.set(51, forKey: OptionKey.minOpen)
        defaults.set(0, forKey: OptionKey.endScore)
        defaults.set(Difficulty.hard.rawValue, forKey: OptionKey.difficulty)
        defaults.set(false, forKey: OptionKey.jokerToHand)
        #expect(GameSetup.load(defaults) == GameSetup(opponents: 3, minOpen: 51, endScore: 0, difficulty: .hard,
                                                      jokerToHand: false))
    }

    @Test func unknownDifficultyFallsBackToStandard() throws {
        let defaults = try #require(UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)"))
        defaults.set(99, forKey: OptionKey.difficulty)
        #expect(GameSetup.load(defaults).difficulty == .standard)
    }

    @Test func keysStayTheSameAsBefore() {
        // Opgeslagen keuzes van eerdere versies moeten blijven werken.
        #expect([OptionKey.opponents, OptionKey.minOpen, OptionKey.endScore, OptionKey.difficulty,
                 OptionKey.displaySize, OptionKey.cardBack, OptionKey.jokerToHand]
                == ["opponents", "minOpen", "endScore", "difficulty", "displaySize", "cardBack", "jokerToHand"])
    }

    @Test func summary() {
        let setup = GameSetup(opponents: 1, minOpen: 40, endScore: 0, difficulty: .easy)
        #expect(Strings(language: .dutch).optionsSummary(setup)
                == "Uitkomen vanaf 40 · 1 ronde · joker op hand")
        #expect(Strings(language: .dutch).optionsSummary(GameSetup(jokerToHand: false))
                == "Uitkomen vanaf 30 · 100 strafpunten · joker terug op tafel")
        #expect(Strings(language: .english).optionsSummary(GameSetup())
                == "Go down from 30 · 100 penalty points · joker into hand")
    }
}
