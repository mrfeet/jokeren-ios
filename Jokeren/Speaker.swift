import AVFoundation
import UIKit

/// Spreekt een zin uit. Los van `Speaker`, zodat de tests zonder geluid draaien.
@MainActor
protocol SpeechOutput: AnyObject {
    /// Spreekt `text` uit en roept `finished` aan als dat klaar is.
    func speak(_ text: String, in language: Language, finished: @escaping @MainActor () -> Void)
    /// Stopt meteen.
    func stop()
}

/// Spraakassistentie aan de speeltafel. Volgt het spel en leest voor wat er nieuw is.
@MainActor
final class Speaker {
    private let output: SpeechOutput
    private var last: TableSpeech?
    /// De zin die nu klinkt.
    private(set) var current: TableSpeech.Line?
    private var pending: [TableSpeech.Line] = []
    /// Hoort bij de huidige zin; een zin die is afgebroken, telt niet meer mee.
    private var token = 0

    /// Langer wacht de computer nooit, ook niet als het toestel niet meldt dat een zin klaar is.
    static let longestWait = 6.0

    init(output: SpeechOutput? = nil) {
        self.output = output ?? SystemSpeech()
    }

    /// De tafel veranderde: vertel wat er nieuw is.
    func update(_ new: TableSpeech, enabled: Bool) {
        let old = last
        last = new
        guard enabled else { return }
        let lines = new.lines(since: old)
        guard !lines.isEmpty || new.turn != old?.turn else { return }
        // Volgen de beurten elkaar snel op, dan mag de zin over de vorige beurt uitklinken.
        // Een aanwijzing is dan verouderd en stopt meteen.
        if new.turn != old?.turn, case .turn = current {
            pending = lines
        } else {
            stop()
            pending = lines
            next()
        }
    }

    /// Vertelt alles opnieuw, bijvoorbeeld als de instelling net is aangezet.
    func restart(_ speech: TableSpeech) {
        stop()
        last = nil
        update(speech, enabled: true)
    }

    func stop() {
        pending = []
        guard current != nil else { return }
        token += 1
        current = nil
        output.stop()
    }

    private func next() {
        guard !pending.isEmpty else { return }
        let line = pending.removeFirst()
        current = line
        token += 1
        let mine = token
        output.speak(line.text(L), in: Language.current) { [weak self] in
            guard let self, self.token == mine else { return }
            self.current = nil
            self.next()
        }
    }

    /// Wacht tot alles is uitgesproken, zodat de computer niet door zijn eigen beurt heen speelt.
    func idle() async {
        let deadline = Date().addingTimeInterval(Self.longestWait)
        while current != nil, Date() < deadline {
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
        }
    }
}

/// De spraak van iOS zelf. Staat VoiceOver aan, dan leest VoiceOver de tekst voor in plaats van er doorheen te praten.
@MainActor
final class SystemSpeech: NSObject, SpeechOutput {
    private var synthesizer: AVSpeechSynthesizer?
    private var voices: [Language: AVSpeechSynthesisVoice] = [:]
    private var speaking: (id: ObjectIdentifier, finished: @MainActor () -> Void)?
    private var release: Task<Void, Never>?

    func speak(_ text: String, in language: Language, finished: @escaping @MainActor () -> Void) {
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: NSAttributedString(
                string: text, attributes: [.accessibilitySpeechQueueAnnouncement: true]))
            // Niet meteen: `Speaker` is nog bezig deze zin te starten.
            Task { finished() }
            return
        }
        release?.cancel()
        let synthesizer = prepare()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice(for: language)
        speaking = (ObjectIdentifier(utterance), finished)
        synthesizer.speak(utterance)
    }

    func stop() {
        speaking = nil
        synthesizer?.stopSpeaking(at: .immediate)
        releaseAudio()
    }

    private func prepare() -> AVSpeechSynthesizer {
        if let synthesizer { return synthesizer }
        // Ook hoorbaar in de stille stand: je hebt zelf om de stem gevraagd. Muziek van andere apps
        // gaat even zachter; een podcast of luisterboek pauzeert.
        try? AVAudioSession.sharedInstance().setCategory(
            .playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        let new = AVSpeechSynthesizer()
        new.delegate = self
        synthesizer = new
        // Terug uit de Instellingen-app kan er een andere stem gekozen of gedownload zijn.
        for name in [UIApplication.willEnterForegroundNotification, AVSpeechSynthesizer.availableVoicesDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(forgetVoices), name: name, object: nil)
        }
        return new
    }

    @objc nonisolated private func forgetVoices() {
        Task { @MainActor in self.voices = [:] }
    }

    /// De stem van iOS voor deze taal. Is dat de eenvoudige stem en staat er een betere op het toestel, dan die.
    private func voice(for language: Language) -> AVSpeechSynthesisVoice? {
        if let voice = voices[language] { return voice }
        let code = language.speechCode
        let standard = AVSpeechSynthesisVoice(language: code)
        let better = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == code && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .max { $0.quality.rawValue < $1.quality.rawValue }
        var voice = standard
        if standard == nil || standard?.quality == .default, let better,
           better.quality.rawValue > (standard?.quality.rawValue ?? 0) { voice = better }
        voices[language] = voice
        return voice
    }

    /// Geeft het geluid terug aan andere apps, maar niet tussen twee zinnen door.
    private func releaseAudio() {
        release?.cancel()
        release = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled, let self, self.speaking == nil else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func ended(_ id: ObjectIdentifier) {
        guard let speaking, speaking.id == id else { return }
        self.speaking = nil
        releaseAudio()
        speaking.finished()
    }
}

extension SystemSpeech: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.ended(id) }
    }

    /// Ook als iOS zelf afbreekt, bijvoorbeeld bij een telefoontje.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.ended(id) }
    }
}
