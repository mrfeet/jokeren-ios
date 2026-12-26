import AVFoundation

/// Plays one sound file without using the main thread. `AVAudioPlayer` activates the audio session by itself,
/// even if it is already active, and that can block. So every call to it runs on the queue of `AudioSession`.
final class SoundPlayer: @unchecked Sendable {
    /// Only used on the queue.
    private let player: AVAudioPlayer

    private init(_ player: AVAudioPlayer) { self.player = player }

    static func load(_ url: URL) async -> SoundPlayer? {
        await onQueue { (try? AVAudioPlayer(contentsOf: url)).map(SoundPlayer.init) }
    }

    /// Call this once the audio session is set up, so that `play` starts right away.
    func prepare() async {
        await Self.onQueue { _ = self.player.prepareToPlay() }
    }

    /// Plays from the start.
    func play() {
        AudioSession.queue.async {
            self.player.currentTime = 0
            self.player.play()
        }
    }

    /// Fades out if the sound is still playing. Returns when it is silent.
    func stop(fadeOut: TimeInterval) async {
        let wasPlaying = await Self.onQueue {
            guard self.player.isPlaying else { return false }
            self.player.setVolume(0, fadeDuration: fadeOut)
            return true
        }
        guard wasPlaying else { return }
        try? await Task.sleep(for: .seconds(fadeOut))
        await Self.onQueue { self.player.stop() }
    }

    private static func onQueue<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { done in
            AudioSession.queue.async { done.resume(returning: work()) }
        }
    }
}
