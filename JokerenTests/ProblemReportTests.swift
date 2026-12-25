import Foundation
import Testing
@testable import Jokeren

@MainActor
@Suite("Probleem melden", .serialized)
struct ProblemReportTests {
    private func emptyDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "JokerenTests.\(UUID().uuidString)"))
    }

    @Test func containsSettingsOptionsAndVersions() throws {
        Language.current = .dutch
        let defaults = try emptyDefaults()
        defaults.set(DisplaySize.large.rawValue, forKey: OptionKey.displaySize)
        defaults.set(CardAnimation.fast.rawValue, forKey: OptionKey.cardAnimation)
        defaults.set(true, forKey: OptionKey.speechAssistance)
        defaults.set(CardBackStyle.waves.rawValue, forKey: OptionKey.cardBack)
        defaults.set(51, forKey: OptionKey.minOpen)
        defaults.set(false, forKey: OptionKey.hints)
        let text = ProblemReport(game: nil, defaults: defaults).text
        for line in ["Taal: Automatisch (Nederlands)", "Grootte van kaarten en tekst: Groot", "Kaartanimaties: Snel",
                     "Spraakassistentie: aan", "Stem: Automatisch", "Achterkant van de kaarten: Golven",
                     "Uitkomen vanaf: 51 punten", "Hints: uit", "Neem joker op hand: aan"] {
            #expect(text.contains(line), "\(line) ontbreekt")
        }
        #expect(text.contains("iOS: ") && text.contains("Versie van de app: "))
        #expect(!text.contains("DIT SPEL"))
    }

    @Test func containsTheGame() throws {
        let game = makeGame(hands: [cards("2C 5H *"), cards("9S 9H", from: 50)], stock: cards("4S 7D", from: 100),
                            discard: cards("3C", from: 110), melds: [meld("5H * 7H", id: 3)],
                            opened: [true, true], phase: .play, minOpen: 40)
        game.round = 2
        game.log = ["twee", "een"]
        let text = ProblemReport(game: game, defaults: try emptyDefaults()).text
        #expect(text.contains("Uitkomen vanaf: 40 punten"))
        #expect(text.contains("Jouw hand: 2♣ 5♥ Joker"))
        #expect(text.contains("Op tafel (Anna): rij 5♥ [Joker als 6♥] 7♥"))
        #expect(text.contains("De codes van eerdere rondes zijn niet bewaard."))
        #expect(text.contains("VERLOOP\neen\ntwee\n"), "het verloop begint bij het begin")
        #expect(!text.contains("9♠"), "de kaarten van een ander staan er niet in")
    }

    @Test func wholeHistoryAndAllCodesAreKept() throws {
        Language.current = .dutch
        let game = Game()
        game.aiPauseScale = 0
        game.newGame(opponents: 2, minOpen: 30, endScore: 100, humans: [0, 1, 2])
        for _ in 0..<200 { game.addLog(GameEvent(.drewFromStock, 1)) }
        game.newRound()
        #expect(game.log.count == 202)
        let copy = Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: JSONEncoder().encode(game.snapshot)))
        let text = ProblemReport(game: copy, defaults: try emptyDefaults()).text
        #expect(text.contains("VERLOOP\nRonde 1 begint."))
        #expect(game.roundCodes.count == 2)
        for (index, code) in game.roundCodes.enumerated() { #expect(text.contains("Ronde \(index + 1): \(code.text)")) }
    }

    @Test func fileHasTheReport() throws {
        Language.current = .dutch
        let report = ProblemReport(game: nil, defaults: try emptyDefaults())
        let url = try report.write()
        #expect(url.lastPathComponent == "potje-jokeren-melding.txt")
        #expect(try Data(contentsOf: url) == report.data)
    }

    // MARK: Online history

    /// `count` different events, newest first.
    private func events(_ range: Range<Int>) -> [GameEvent] {
        range.reversed().map { GameEvent(.wentDown, $0 % 3, total: $0) }
    }

    @Test func shortHistoryFromTheHostIsComplete() {
        #expect(GameEvent.merge(events(0..<30), into: events(0..<35)) == events(0..<30))
    }

    @Test func laterPartsAreAddedToTheHistory() {
        #expect(GameEvent.merge(events(43..<103), into: events(0..<100)) == events(0..<103))
        #expect(GameEvent.merge(events(40..<100), into: events(0..<100)) == events(0..<100))
        #expect(GameEvent.merge(events(5..<65), into: events(0..<10)) == events(0..<65))
        #expect(GameEvent.merge(events(97..<157), into: events(0..<100)) == events(0..<157))
    }

    @Test func aTakeoverUndoesTheLastMoves() {
        let takeover = [GameEvent(.computerTakesOver, 2)]
        let latest = takeover + events(37..<96)
        #expect(GameEvent.merge(latest, into: events(0..<100)) == takeover + events(0..<96))
    }

    @Test func aGapKeepsBothParts() {
        #expect(GameEvent.merge(events(200..<260), into: events(0..<100)) == events(200..<260) + events(0..<100))
    }
}
