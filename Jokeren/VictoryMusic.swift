import AVFoundation

/// The tune that plays during the fireworks. It has a beat every 0.6 seconds, just like the bursts of `Fireworks`,
/// so both have to start at the same moment: first `prepare`, then `play`.
@MainActor
final class VictoryMusic {
    static var url: URL? { Bundle.main.url(forResource: "victory", withExtension: "m4a") }
    private static let fadeOut = 0.4

    private var player: AVAudioPlayer?

    /// Gets everything ready. Stays silent if another app is already playing music.
    func prepare() async {
        guard player == nil, let url = Self.url, await !AudioSession.shared.otherMusicPlays(), !Task.isCancelled,
              let new = try? AVAudioPlayer(contentsOf: url) else { return }
        player = new
        await AudioSession.shared.begin(.music)
        new.prepareToPlay()
    }

    func play() {
        player?.play()
    }

    /// Fades out if the tune is still playing, and releases the audio.
    func stop() {
        guard let player else { return }
        self.player = nil
        Task {
            if player.isPlaying {
                player.setVolume(0, fadeDuration: Self.fadeOut)
                try? await Task.sleep(for: .seconds(Self.fadeOut))
                player.stop()
            }
            AudioSession.shared.end(.music)
        }
    }
}
