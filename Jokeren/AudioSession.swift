import AVFoundation

/// The one audio session of the app, shared by Voice assistance, the victory tune and the hint sound.
/// Without this, a sentence that just ended would switch off the sound under the music.
@MainActor
final class AudioSession {
    enum Use { case voice, music, effect }

    /// How the session is set up for what is playing now.
    enum Mode {
        /// Audible in silent mode too: the user asked for the voice. Music from other apps is ducked;
        /// a podcast or audiobook pauses.
        case voice
        /// Follows the silent switch and leaves other apps alone.
        case music
    }

    static let shared = AudioSession()
    /// Hands the audio back to other apps, but not in between two sentences.
    private static let linger = 0.6

    private var uses: Set<Use> = []
    private var release: Task<Void, Never>?

    /// Changing the audio session can block, so it does not happen on the main thread. The queue is serial:
    /// a session that is just being released is activated again afterwards, so it never cuts off new sound.
    /// `SoundPlayer` uses it too.
    nonisolated static let queue = DispatchQueue(label: "com.mrfeet.jokeren.audio", qos: .userInitiated)

    /// The voice wins: it has to be audible, also while the music or an effect plays.
    nonisolated static func mode(for uses: Set<Use>) -> Mode? {
        if uses.contains(.voice) { return .voice }
        return uses.isEmpty ? nil : .music
    }

    /// Returns when the session is ready for `use`.
    func begin(_ use: Use) async {
        release?.cancel()
        uses.insert(use)
        await apply()
    }

    func end(_ use: Use) {
        uses.remove(use)
        release?.cancel()
        release = Task {
            // Something else still plays: only the mode changes, and that can be done right away.
            if uses.isEmpty { try? await Task.sleep(for: .seconds(Self.linger)) }
            guard !Task.isCancelled else { return }
            await apply()
        }
    }

    /// Whether another app is playing music that ours should not play over.
    func otherMusicPlays() async -> Bool {
        await withCheckedContinuation { (found: CheckedContinuation<Bool, Never>) in
            Self.queue.async { found.resume(returning: AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint) }
        }
    }

    private func apply() async {
        let mode = Self.mode(for: uses)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            Self.queue.async {
                let session = AVAudioSession.sharedInstance()
                switch mode {
                case .voice:
                    // Not .voicePrompt: that seems to have its own volume, apart from the normal one, so the voice
                    // can be very quiet on a loud device.
                    try? session.setCategory(.playback, mode: .default,
                                             options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
                    try? session.setActive(true)
                case .music:
                    try? session.setCategory(.ambient, mode: .default)
                    try? session.setActive(true)
                case nil:
                    try? session.setActive(false, options: .notifyOthersOnDeactivation)
                }
                done.resume()
            }
        }
    }
}
