import Foundation
import Testing
@testable import Jokeren

@Suite("Spelopties")
struct GameOptionsTests {
    @Test func defaultsWhenNothingStored() throws {
        let defaults = try #require(UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)"))
        #expect(GameSetup.load(defaults) == GameSetup(opponents: 2, minOpen: 30, endScore: 100, difficulty: .normal))
    }

    @Test func loadsStoredOptions() throws {
        let defaults = try #require(UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)"))
        defaults.set(3, forKey: OptionKey.opponents)
        defaults.set(51, forKey: OptionKey.minOpen)
        defaults.set(0, forKey: OptionKey.endScore)
        defaults.set(Difficulty.hard.rawValue, forKey: OptionKey.difficulty)
        #expect(GameSetup.load(defaults) == GameSetup(opponents: 3, minOpen: 51, endScore: 0, difficulty: .hard))
    }

    @Test func unknownDifficultyFallsBackToStandard() throws {
        let defaults = try #require(UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)"))
        defaults.set(99, forKey: OptionKey.difficulty)
        #expect(GameSetup.load(defaults).difficulty == .standard)
    }

    @Test func keysStayTheSameAsBefore() {
        // Opgeslagen keuzes van eerdere versies moeten blijven werken.
        #expect([OptionKey.opponents, OptionKey.minOpen, OptionKey.endScore, OptionKey.difficulty,
                 OptionKey.displaySize, OptionKey.cardBack]
                == ["opponents", "minOpen", "endScore", "difficulty", "displaySize", "cardBack"])
    }

    @Test func summary() {
        let setup = GameSetup(opponents: 1, minOpen: 40, endScore: 0, difficulty: .easy)
        #expect(Strings(language: .dutch).optionsSummary(setup)
                == "1 tegenstander · Makkelijk · uitkomen vanaf 40 · 1 ronde")
        #expect(Strings(language: .english).optionsSummary(GameSetup())
                == "2 opponents · Normal · go down from 30 · 100 penalty points")
    }
}
