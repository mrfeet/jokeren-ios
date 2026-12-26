import Foundation

/// The tune that plays during the fireworks. It has a beat every 0.6 seconds, just like the bursts of `Fireworks`,
/// so both have to start at the same moment: first `prepare`, then `play`.
@MainActor
final class VictoryMusic {
    static var url: URL? { Bundle.main.url(forResource: "victory", withExtension: "m4a") }
    private static let fadeOut = 0.4

    private var player: SoundPlayer?

    /// Gets everything ready. Stays silent if another app is already playing music.
    func prepare() async {
        guard player == nil, let url = Self.url, await !AudioSession.shared.otherMusicPlays(), !Task.isCancelled,
              let new = await SoundPlayer.load(url) else { return }
        player = new
        await AudioSession.shared.begin(.music)
        await new.prepare()
    }

    func play() {
        player?.play()
    }

    /// Fades out if the tune is still playing, and releases the audio.
    func stop() {
        guard let player else { return }
        self.player = nil
        Task {
            await player.stop(fadeOut: Self.fadeOut)
            AudioSession.shared.end(.music)
        }
    }
}
