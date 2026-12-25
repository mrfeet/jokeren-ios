import AVFoundation
import UIKit

/// Speaks a sentence. Separate from `Speaker`, so the tests run without sound.
@MainActor
protocol SpeechOutput: AnyObject {
    /// Speaks `text` and calls `finished` when done.
    func speak(_ text: String, in language: Language, finished: @escaping @MainActor () -> Void)
    /// Stops immediately.
    func stop()
}

/// Voice assistance at the table. Follows the game and reads aloud what is new.
@MainActor
final class Speaker {
    private let output: SpeechOutput
    private var last: TableSpeech?
    /// The sentence being spoken now.
    private(set) var current: TableSpeech.Line?
    private var pending: [TableSpeech.Line] = []
    /// Belongs to the current sentence; an interrupted sentence no longer counts.
    private var token = 0

    /// The computer never waits longer than this, even if the device never reports that a sentence is done.
    static let longestWait = 6.0

    init(output: SpeechOutput? = nil) {
        self.output = output ?? SystemSpeech.shared
    }

    /// The table changed: say what is new.
    func update(_ new: TableSpeech, enabled: Bool) {
        let old = last
        last = new
        guard enabled else { return }
        let lines = new.lines(since: old)
        guard !lines.isEmpty || new.turn != old?.turn else { return }
        // When turns follow each other quickly, the sentence about the previous turn may finish.
        // An instruction is outdated by then and stops immediately.
        if new.turn != old?.turn, case .turn = current {
            pending = lines
        } else {
            stop()
            pending = lines
            next()
        }
    }

    /// Says everything again, for example when the setting was just turned on.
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

    /// Waits until everything has been spoken, so the computer does not play over its own announcement.
    func idle() async {
        let deadline = Date().addingTimeInterval(Self.longestWait)
        while current != nil, Date() < deadline {
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
        }
    }
}

/// The speech of iOS itself. If VoiceOver is on, VoiceOver reads the text instead of us talking over it.
@MainActor
final class SystemSpeech: NSObject, SpeechOutput {
    /// One for the whole app, so a preview and the table never use the audio at the same time.
    static let shared = SystemSpeech()

    private var synthesizer: AVSpeechSynthesizer?
    private struct VoiceKey: Hashable { let language: Language, chosen: String }
    private var voices: [VoiceKey: AVSpeechSynthesisVoice] = [:]
    private var isPreviewing = false
    private var speaking: (id: ObjectIdentifier, finished: @MainActor () -> Void)?
    private var release: Task<Void, Never>?

    func speak(_ text: String, in language: Language, finished: @escaping @MainActor () -> Void) {
        isPreviewing = false
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: NSAttributedString(
                string: text, attributes: [.accessibilitySpeechQueueAnnouncement: true]))
            // Not right away: `Speaker` is still starting this sentence.
            Task { finished() }
            return
        }
        let synthesizer = prepare()
        let utterance = AVSpeechUtterance(string: text)
        let id = ObjectIdentifier(utterance)
        speaking = (id, finished)
        release?.cancel()
        Task {
            // Both can block for a while, so neither runs on the main thread. Activating here also
            // keeps the synthesizer from doing it implicitly.
            utterance.voice = await self.voice(for: language)
            await Self.setAudioActive(true)
            guard self.speaking?.id == id else { return self.releaseAudio() }
            synthesizer.speak(utterance)
        }
    }

    /// Lets you hear the chosen voice. A sentence from the table that this interrupts counts as done afterwards.
    func preview(_ text: String, in language: Language) {
        let interrupted = speaking?.finished
        speaking = nil
        synthesizer?.stopSpeaking(at: .immediate)
        speak(text, in: language) { [weak self] in
            self?.isPreviewing = false
            interrupted?()
        }
        isPreviewing = true
    }

    func stopPreview() {
        guard isPreviewing, let finished = speaking?.finished else { return }
        stop()
        finished()
    }

    func stop() {
        speaking = nil
        isPreviewing = false
        synthesizer?.stopSpeaking(at: .immediate)
        releaseAudio()
    }

    private func prepare() -> AVSpeechSynthesizer {
        if let synthesizer { return synthesizer }
        // Audible in silent mode too: the user asked for the voice. Music from other apps is ducked;
        // a podcast or audiobook pauses.
        try? AVAudioSession.sharedInstance().setCategory(
            .playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        let new = AVSpeechSynthesizer()
        new.delegate = self
        synthesizer = new
        // Back from the Settings app, another voice may have been chosen or downloaded.
        for name in [UIApplication.willEnterForegroundNotification, AVSpeechSynthesizer.availableVoicesDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(forgetVoices), name: name, object: nil)
        }
        return new
    }

    @objc nonisolated private func forgetVoices() {
        Task { @MainActor in self.voices = [:] }
    }

    private func voice(for language: Language) async -> AVSpeechSynthesisVoice? {
        let chosen = UserDefaults.standard.string(forKey: VoiceChoice.settingKey(language)) ?? ""
        let key = VoiceKey(language: language, chosen: chosen)
        if let voice = voices[key] { return voice }
        let voice = await withCheckedContinuation { (found: CheckedContinuation<AVSpeechSynthesisVoice?, Never>) in
            Self.audioQueue.async { found.resume(returning: Self.findVoice(chosen, for: language)) }
        }
        voices[key] = voice
        return voice
    }

    nonisolated private static func findVoice(_ chosen: String, for language: Language) -> AVSpeechSynthesisVoice? {
        let standard = AVSpeechSynthesisVoice(language: language.speechCode)
        let voice = VoiceChoice.pick(
            from: VoiceChoice.installed(for: language), chosen: chosen,
            standard: standard.map { VoiceChoice(id: $0.identifier, name: $0.name, region: $0.language, quality: $0.quality) },
            for: language)
        return voice.flatMap { AVSpeechSynthesisVoice(identifier: $0.id) } ?? standard
    }

    /// Hands the audio back to other apps, but not in between two sentences.
    private func releaseAudio() {
        release?.cancel()
        release = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled, let self, self.speaking == nil else { return }
            await Self.setAudioActive(false)
        }
    }

    /// Turning the audio session on and off can block, so it does not happen on the main thread. The queue is serial:
    /// a session that is just being released is activated again afterwards, so it never cuts off the new sentence.
    private static let audioQueue = DispatchQueue(label: "com.mrfeet.jokeren.audio", qos: .userInitiated)

    private static func setAudioActive(_ active: Bool) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            audioQueue.async {
                try? AVAudioSession.sharedInstance().setActive(active, options: active ? [] : .notifyOthersOnDeactivation)
                done.resume()
            }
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

    /// Also when iOS itself interrupts, for example for a phone call.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.ended(id) }
    }
}
