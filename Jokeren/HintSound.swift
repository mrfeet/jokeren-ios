import Foundation

/// The sound of the hint wiggle: a little bell that rings once for each swing of the cards.
/// Made by `Sound/make_wiggle.py`. Follows the silent switch and leaves music from other apps alone.
@MainActor
final class HintSound {
    static var url: URL? { Bundle.main.url(forResource: "wiggle", withExtension: "m4a") }
    /// Short enough to stop at once, long enough not to click.
    private static let fadeOut = 0.08

    private var player: SoundPlayer?

    /// Gets everything ready, so that the sound starts together with the wiggle.
    func prepare() async {
        guard player == nil, let url = Self.url, let new = await SoundPlayer.load(url) else { return }
        player = new
        await AudioSession.shared.begin(.effect)
        await new.prepare()
    }

    func play() {
        player?.play()
    }

    /// Ends the sound if it still plays, and releases the audio.
    func stop() {
        guard let player else { return }
        self.player = nil
        Task {
            await player.stop(fadeOut: Self.fadeOut)
            AudioSession.shared.end(.effect)
        }
    }
}
