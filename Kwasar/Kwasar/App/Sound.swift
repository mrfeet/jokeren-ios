import AVFoundation

/// Plays the effects and the music. Follows the silent switch and leaves music from other apps alone.
@MainActor
final class Sound {
    private let engine = AVAudioEngine()
    private let format = AVAudioFormat(standardFormatWithSampleRate: Synth.rate, channels: 1)!
    private let musicPlayer = AVAudioPlayerNode()
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var effects: [Synth.Effect: AVAudioPCMBuffer] = [:]
    private var music: AVAudioPCMBuffer?
    private var musicWanted = false
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        players = (0..<8).map { _ in AVAudioPlayerNode() }
        for player in players + [musicPlayer] {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
        }
        musicPlayer.volume = 0.7
        for effect in Synth.Effect.allCases { effects[effect] = buffer(Synth.render(effect)) }
        // The tune takes a moment to make, so that does not hold up the title screen.
        Task {
            let samples = await Task.detached(priority: .userInitiated) { Synth.music() }.value
            music = buffer(samples)
            applyMusic()
        }
        // The engine stops when headphones come or go, and after a phone call.
        for name in [Notification.Name.AVAudioEngineConfigurationChange, AVAudioSession.interruptionNotification] {
            _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.resume() }
            }
        }
        resume()
    }

    /// Starts the engine, if it is not running.
    func resume() {
        guard started, !engine.isRunning else { return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        try? AVAudioSession.sharedInstance().setActive(true)
        try? engine.start()
        musicPlayer.stop()
        applyMusic()
    }

    func setMusic(_ wanted: Bool) {
        guard wanted != musicWanted else { return }
        musicWanted = wanted
        applyMusic()
    }

    private func applyMusic() {
        // A player that starts while the engine is off crashes the app.
        guard engine.isRunning, let music else { return }
        if musicWanted, !AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint {
            guard !musicPlayer.isPlaying else { return }
            musicPlayer.scheduleBuffer(music, at: nil, options: .loops)
            musicPlayer.play()
        } else { musicPlayer.stop() }
    }

    func play(_ events: [GameEvent]) {
        guard engine.isRunning else { return }
        // Each sound at most once per frame, however much happens.
        for effect in Set(events.compactMap(Self.effect)) {
            guard let buffer = effects[effect] else { continue }
            let player = players[nextPlayer]
            nextPlayer = (nextPlayer + 1) % players.count
            player.scheduleBuffer(buffer, at: nil, options: .interrupts)
            player.play()
        }
    }

    private nonisolated static func effect(for event: GameEvent) -> Synth.Effect? {
        switch event {
        case .shot: .shot
        case .laser: .laser
        case .hit: .hit
        case .blast: .blast
        case .capsule: .capsule
        case .powerUp: .powerUp
        case .shieldHit: .shield
        case .shipLost: .lost
        case .bossArrives: .boss
        case .bossDown: .victory
        case .points: nil
        }
    }

    private func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        for (index, sample) in samples.enumerated() { channel[index] = sample }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }
}
