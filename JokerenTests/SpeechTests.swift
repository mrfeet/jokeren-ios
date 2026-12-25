import Foundation
import Testing
@testable import Jokeren

@MainActor
@Suite("Spraakassistentie")
struct SpeechTests {
    /// Remembers what would have been said.
    private final class SilentOutput: SpeechOutput {
        var said: [String] = []
        var stops = 0
        private var finished: (@MainActor () -> Void)?

        func speak(_ text: String, in language: Language, finished: @escaping @MainActor () -> Void) {
            said.append(text)
            self.finished = finished
        }
        func stop() { stops += 1 }
        /// The current sentence has been spoken.
        func finish() {
            let done = finished
            finished = nil
            done?()
        }
    }

    private func table() -> Game {
        makeGame(hands: [cards("2S 3H 4D"), cards("4S 5H 9C", from: 20), cards("6S 7H 8C", from: 30)],
                 stock: cards("9D 8D 7D", from: 40), discard: cards("7C", from: 50))
    }

    @Test func offByDefaultAndKeyMatchesSettingsBundle() throws {
        #expect(!SpeechAssistance.standard)
        let bundle = try #require(Bundle.main.url(forResource: "Settings", withExtension: "bundle"))
        let root = try #require(NSDictionary(contentsOf: bundle.appendingPathComponent("Root.plist")))
        let items = try #require(root["PreferenceSpecifiers"] as? [[String: Any]])
        let item = try #require(items.first { $0["Key"] as? String == SpeechAssistance.settingKey })
        #expect(item["DefaultValue"] as? Bool == SpeechAssistance.standard)
    }

    @Test func turnsWithoutNames() {
        let dutch = Strings(language: .dutch), english = Strings(language: .english)
        #expect((0...3).map(dutch.spokenTurn) == ["Jij bent aan de beurt.", "Speler één is aan de beurt.",
                                                  "Speler twee is aan de beurt.", "Speler drie is aan de beurt."])
        #expect((0...3).map(english.spokenTurn) == ["It's your turn.", "It's player one's turn.",
                                                    "It's player two's turn.", "It's player three's turn."])
    }

    @Test func screenTextBecomesSpeakable() {
        let dutch = Strings(language: .dutch)
        #expect(dutch.spoken(dutch.invalidMeld).contains("3 tot 4 gelijke"))
        #expect(dutch.spoken(dutch.doesNotFit) == "Die kaarten passen niet bij deze combinatie.")
        #expect(dutch.spoken(dutch.drawFreeDiscard) == dutch.drawFreeDiscard)
        #expect(dutch.spoken(dutch.mustOpenFirst(30)) == dutch.mustOpenFirst(30))
        #expect(Strings(language: .english).spoken("3–4 cards") == "3 to 4 cards")
    }

    @Test func myTurnThenWhatICanDo() {
        let game = table()
        game.message = "Pak een kaart."
        let output = SilentOutput(), speaker = Speaker(output: output)
        speaker.update(game.speech, enabled: true)
        #expect(output.said == ["Jij bent aan de beurt."])
        output.finish()
        #expect(output.said == ["Jij bent aan de beurt.", "Pak een kaart."])
        output.finish()
        #expect(speaker.current == nil)
    }

    /// Every text that appears above the hand is read aloud, even one that does not exist yet.
    @Test func anyNewTextIsSpoken() {
        let game = table()
        let output = SilentOutput(), speaker = Speaker(output: output)
        speaker.update(game.speech, enabled: true)
        game.message = "Een heel nieuwe tekst."
        speaker.update(game.speech, enabled: true)
        #expect(output.said.last == "Een heel nieuwe tekst.")
        #expect(output.stops == 1) // interrupts what was still playing
        output.finish()
        game.message = "Een heel nieuwe tekst."
        speaker.update(game.speech, enabled: true)
        #expect(output.said.count == 3) // the same message is spoken again
    }

    @Test func selectingCardsIsSilent() {
        let game = table()
        let output = SilentOutput(), speaker = Speaker(output: output)
        speaker.update(game.speech, enabled: true)
        let before = game.speech
        game.select("2S")
        #expect(game.speech == before)
    }

    @Test func fastTurnsFinishTheSentenceAndSkipOldOnes() {
        let game = table()
        game.current = 1
        let output = SilentOutput(), speaker = Speaker(output: output)
        speaker.update(game.speech, enabled: true)
        game.current = 2
        speaker.update(game.speech, enabled: true)
        game.current = 0
        game.message = "Pak een kaart."
        speaker.update(game.speech, enabled: true)
        #expect(output.stops == 0)
        for _ in 0..<3 { output.finish() }
        #expect(output.said == ["Speler één is aan de beurt.", "Jij bent aan de beurt.", "Pak een kaart."])
    }

    @Test func oldInstructionStopsWhenTheTurnEnds() {
        let game = table()
        game.message = "Leg een kaart af."
        let output = SilentOutput(), speaker = Speaker(output: output)
        speaker.update(game.speech, enabled: true)
        output.finish()
        game.message = ""
        game.current = 1
        speaker.update(game.speech, enabled: true)
        #expect(output.stops == 1)
        #expect(output.said.last == "Speler één is aan de beurt.")
    }

    @Test func roundOverIsQuiet() {
        let game = table()
        game.phase = .roundOver
        #expect(game.speech.turn == nil)
        #expect(game.speech.lines(since: nil).isEmpty)
    }

    /// Online the name of the player is shown above your hand; it is not read aloud as well.
    @Test func onlineTurnTextIsNotRepeated() {
        let game = table()
        game.players[1].displayName = "Sanne"
        game.current = 1
        game.message = L.turnOf("Sanne")
        #expect(game.speech.lines(since: nil) == [.turn(seat: 1)])
        game.message = L.computerPlaysFor("Sanne")
        #expect(game.speech.lines(since: nil) == [.turn(seat: 1)])
        game.message = L.waitingForOthers
        #expect(game.speech.lines(since: nil) == [.message(L.waitingForOthers), .turn(seat: 1)])
        game.current = 0
        game.players[0].onlineStatus = .computer
        game.message = L.computerFinishesYourTurn
        #expect(game.speech.lines(since: nil) == [.message(L.computerFinishesYourTurn)])
    }

    @Test func offSaysNothingAndTurningOnTellsTheCurrentState() {
        let game = table()
        game.message = "Pak een kaart."
        let output = SilentOutput(), speaker = Speaker(output: output)
        speaker.update(game.speech, enabled: false)
        #expect(output.said.isEmpty)
        speaker.restart(game.speech)
        output.finish()
        #expect(output.said == ["Jij bent aan de beurt.", "Pak een kaart."])
        speaker.stop()
        #expect(speaker.current == nil)
    }

    @Test func computerWaitsUntilTheSentenceIsDone() async {
        let game = table()
        let output = SilentOutput(), speaker = Speaker(output: output)
        await speaker.idle() // nothing to say: returns right away
        speaker.update(game.speech, enabled: true)
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            output.finish()
        }
        let start = Date()
        await speaker.idle()
        let waited = Date().timeIntervalSince(start)
        #expect(waited > 0.1 && waited < Speaker.longestWait)
        #expect(speaker.current == nil)
    }

    private let voices = [
        VoiceChoice(id: "ellen", name: "Ellen", region: "nl-BE"),
        VoiceChoice(id: "xander", name: "Xander", region: "nl-NL", gender: .male),
        VoiceChoice(id: "claire", name: "Claire", region: "nl-NL", gender: .female, quality: .enhanced),
        VoiceChoice(id: "samantha", name: "Samantha", region: "en-US"),
        VoiceChoice(id: "daniel", name: "Daniel", region: "en-GB", gender: .male),
    ]

    @Test func voicesOfTheLanguageBestFirst() {
        #expect(VoiceChoice.sorted(voices, for: .dutch).map(\.id) == ["claire", "xander", "ellen"])
        #expect(VoiceChoice.sorted(voices, for: .english).map(\.id) == ["samantha", "daniel"])
        #expect(VoiceChoice.settingKey(.dutch) != VoiceChoice.settingKey(.english))
    }

    @Test func chosenVoiceWins() {
        let dutch = VoiceChoice.sorted(voices, for: .dutch), english = VoiceChoice.sorted(voices, for: .english)
        func pick(_ chosen: String?) -> String? {
            VoiceChoice.pick(from: dutch, chosen: chosen, standard: voices[1], for: .dutch)?.id
        }
        #expect(pick("ellen") == "ellen")
        #expect(pick("xander") == "xander") // also when a better voice is installed
        #expect(pick("") == "claire")
        #expect(pick("removed") == "claire")
        #expect(VoiceChoice.pick(from: english, chosen: "daniel", standard: voices[3], for: .english)?.id == "daniel")
        #expect(VoiceChoice.pick(from: english, chosen: nil, standard: voices[3], for: .english)?.id == "samantha")
    }

    @Test func voiceDetails() {
        #expect(Strings(language: .dutch).voiceDetail(voices[2]) == "Nederlands (Nederland) · vrouw · verbeterd")
        #expect(Strings(language: .english).voiceDetail(voices[4]) == "English (United Kingdom) · male")
    }
}
