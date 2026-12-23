import Foundation
import Testing
@testable import Jokeren

/// Deze tests veranderen `Language.current` niet, zodat ze veilig naast de andere tests draaien.
@Suite("Taal en vertaling")
struct LocalizationTests {
    let dutch = Strings(language: .dutch)
    let english = Strings(language: .english)

    @Test(arguments: ["nl", "nl-NL", "nl-BE", "NL-nl", "nl_NL"])
    func dutchDeviceGetsDutch(code: String) {
        #expect(Language.fromPreferredLanguages([code, "en-US"]) == .dutch)
    }

    @Test(arguments: [["en-US"], ["de-DE", "nl-NL"], ["fr"], ["nds"], ["en-NL"], []])
    func otherDevicesGetEnglish(codes: [String]) {
        #expect(Language.fromPreferredLanguages(codes) == .english)
    }

    @Test func settingOverridesDeviceLanguage() throws {
        let defaults = try #require(UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)"))
        // Nog niet ingesteld: volgt het toestel.
        #expect(Language.fromSettings(defaults, preferredLanguages: ["nl-NL"]) == .dutch)
        #expect(Language.fromSettings(defaults, preferredLanguages: ["de-DE"]) == .english)

        defaults.set("en", forKey: Language.settingKey)
        #expect(Language.fromSettings(defaults, preferredLanguages: ["nl-NL"]) == .english)

        defaults.set("nl", forKey: Language.settingKey)
        #expect(Language.fromSettings(defaults, preferredLanguages: ["en-US"]) == .dutch)

        defaults.set("auto", forKey: Language.settingKey)
        #expect(Language.fromSettings(defaults, preferredLanguages: ["en-US"]) == .english)
        #expect(Language.fromSettings(defaults, preferredLanguages: ["nl-BE"]) == .dutch)
    }

    @Test func settingKeyMatchesSettingsBundle() {
        // Settings.bundle/Root.plist gebruikt dezelfde sleutel en de waarden auto, nl en en.
        #expect(Language.settingKey == "language")
    }

    @Test func faceCardLetters() {
        #expect([11, 12, 13, 1, 14, 7].map(dutch.rank) == ["B", "V", "H", "A", "A", "7"])
        #expect([11, 12, 13, 1, 14, 7].map(english.rank) == ["J", "Q", "K", "A", "A", "7"])
    }

    @Test func playerNames() {
        #expect(dutch.playerNames == ["Jij", "Anna", "Bram", "Cor"])
        #expect(english.playerNames == ["You", "Anna", "Bram", "Cor"])
    }

    @Test func meldTypes() {
        #expect(dutch.meldType(.run) == "rij")
        #expect(english.meldType(.run) == "run")
        #expect(english.meldType(.set) == "set")
    }

    @Test func englishLogUsesYouForThePlayer() {
        #expect(english.discarded("You", "2♣", human: true) == "You discard 2♣.")
        #expect(english.discarded("Anna", "2♣", human: false) == "Anna discards 2♣.")
        #expect(dutch.discarded("Jij", "2♣", human: true) == "Jij legt 2♣ af.")
        #expect(english.tookFromDiscard("Bram", "K♥", human: false) == "Bram takes K♥ from the discard pile.")
    }

    @Test func plurals() {
        #expect(english.laidMelds("Cor", 1) == "Cor lays down 1 combination.")
        #expect(english.laidMelds("Cor", 2) == "Cor lays down 2 combinations.")
        #expect(dutch.laidMelds("Cor", 2) == "Cor legt 2 combinaties.")
    }

    @Test func winnerLines() {
        #expect(english.winsGame(["You"], humanAlone: true) == "You win the game!")
        #expect(english.winsGame(["Anna"], humanAlone: false) == "Anna wins the game!")
        #expect(english.winsGame(["You", "Anna"], humanAlone: false) == "You and Anna win the game!")
        #expect(dutch.winsGame(["Jij", "Anna"], humanAlone: false) == "Jij en Anna winnen het spel!")
    }

    @Test func rulesMentionMinimum() {
        for strings in [dutch, english] {
            let rules = strings.rules(minOpen: 51)
            #expect(rules.count == 7)
            #expect(Set(rules.map(\.title)).count == 7)
            #expect(rules.contains { $0.text.contains("51") })
        }
    }

    /// De kaartvoorbeelden bij de spelregels moeten zelf kloppen met de regels.
    @Test func ruleExamplesFollowTheRules() throws {
        #expect(analyze(RuleExample.set)?.type == .set)
        #expect(analyze(RuleExample.run)?.type == .run)
        #expect(analyze(RuleExample.aroundCorner) == nil)
        #expect(analyze(RuleExample.sameSuit) == nil)
        #expect(analyzeAll(RuleExample.withJoker).map(\.jokerMeanings) == [[JokerMeaning(rank: 10, suit: .clubs)]])
        #expect(RuleExample.penalties.map(\.penalty) == [25, 11, 10, 7])
        for minOpen in [30, 40, 51] {
            let melds = try #require(RuleExample.opening(minOpen: minOpen))
            #expect(melds.count == 2)
            #expect(melds.reduce(0) { $0 + $1.value } >= minOpen)
        }
    }

    @Test func translationsDiffer() {
        #expect(dutch.newGame != english.newGame)
        #expect(dutch.invalidMeld != english.invalidMeld)
        #expect(dutch.drawToOpen(30) != english.drawToOpen(30))
        #expect(english.drawToOpen(30).contains("30"))
    }

    @Test func cardBackNamesInBothLanguages() {
        let dutchNames = CardBackStyle.allCases.map(dutch.cardBackName)
        let englishNames = CardBackStyle.allCases.map(english.cardBackName)
        #expect(Set(dutchNames).count == CardBackStyle.allCases.count)
        #expect(Set(englishNames).count == CardBackStyle.allCases.count)
        #expect(dutch.cardBackName(.waves) == "Golven")
        #expect(english.cardBackName(.waves) == "Waves")
    }

    @Test func cardBackSettingFallsBackToClassic() {
        #expect(CardBackStyle.allCases.count == 8)
        #expect(CardBackStyle.from(nil) == .classic)
        #expect(CardBackStyle.from("bestaat-niet") == .classic)
        for style in CardBackStyle.allCases {
            #expect(CardBackStyle.from(style.rawValue) == style)
        }
    }

    @Test func displaySizeNamesInBothLanguages() {
        #expect(DisplaySize.allCases.map(dutch.displaySizeName) == ["Normaal", "Groot", "Extra groot"])
        #expect(DisplaySize.allCases.map(english.displaySizeName) == ["Normal", "Large", "Extra large"])
    }

    @Test func displaySizeScalesUpAndRespectsDevice() {
        #expect(DisplaySize.from(99) == .normal)
        #expect(DisplaySize.normal.cardScale < DisplaySize.large.cardScale)
        #expect(DisplaySize.large.cardScale < DisplaySize.extraLarge.cardScale)
        #expect(DisplaySize.extraLarge.typeSize(system: .large) == .xxxLarge)
        // Staat het toestel al groter, dan wint het toestel.
        #expect(DisplaySize.normal.typeSize(system: .accessibility2) == .accessibility2)
    }
}
