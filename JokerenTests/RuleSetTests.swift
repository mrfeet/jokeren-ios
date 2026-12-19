import Foundation
import Testing
@testable import Jokeren

@Suite("Opgeslagen regelsets")
struct RuleSetTests {
    @Test func savesCurrentRulesAndAppliesThemAgain() throws {
        let defaults = try #require(UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)"))
        defaults.set(51, forKey: OptionKey.minOpen)
        defaults.set(0, forKey: OptionKey.endScore)
        defaults.set(false, forKey: OptionKey.jokerToHand)
        defaults.set(true, forKey: OptionKey.exactSetSwap)
        let saved = SavedRuleSet(name: "Thuis", defaults: defaults)
        #expect(saved == SavedRuleSet(name: "Thuis", minOpen: 51, endScore: 0, jokerToHand: false, exactSetSwap: true))

        // Andere regels instellen en de set weer toepassen.
        SavedRuleSet(name: "Standaard").apply(to: defaults)
        #expect(GameSetup.load(defaults).minOpen == 30)
        saved.apply(to: defaults)
        let setup = GameSetup.load(defaults)
        #expect(setup.minOpen == 51 && setup.endScore == 0 && !setup.jokerToHand && setup.exactSetSwap)
    }

    @Test func sameNameReplacesAndListStaysSorted() {
        var sets: [SavedRuleSet] = []
        sets = SavedRuleSet.adding(SavedRuleSet(name: "Zomer", minOpen: 40), to: sets)
        sets = SavedRuleSet.adding(SavedRuleSet(name: "Club"), to: sets)
        sets = SavedRuleSet.adding(SavedRuleSet(name: "zomer", minOpen: 51), to: sets)
        #expect(sets.map(\.name) == ["Club", "zomer"])
        #expect(sets[1].minOpen == 51)
    }

    @Test func roundTripsAsJSONAndIgnoresBadData() {
        let sets = [SavedRuleSet(name: "A", minOpen: 40, endScore: 200, jokerToHand: false, exactSetSwap: true)]
        #expect(SavedRuleSet.decodeList(SavedRuleSet.encodeList(sets)) == sets)
        #expect(SavedRuleSet.decodeList(Data()) == [])
        #expect(SavedRuleSet.decodeList(Data("rommel".utf8)) == [])
    }

    @Test func olderSetGetsDefaultsForNewerRules() {
        let json = Data(#"[{"name":"Oud","minOpen":40,"endScore":200}]"#.utf8)
        #expect(SavedRuleSet.decodeList(json) == [SavedRuleSet(name: "Oud", minOpen: 40, endScore: 200)])
    }

    @Test func sameRulesIgnoresName() {
        #expect(SavedRuleSet(name: "A", minOpen: 40).sameRules(as: SavedRuleSet(name: "B", minOpen: 40)))
        #expect(!SavedRuleSet(name: "A").sameRules(as: SavedRuleSet(name: "A", exactSetSwap: true)))
    }
}
