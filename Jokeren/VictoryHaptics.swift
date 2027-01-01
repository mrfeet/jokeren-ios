import UIKit

/// Lets you feel the bangs of the fireworks. Only an iPhone can do this: on an iPad, a Mac and in the simulator
/// nothing happens. iOS itself skips it when the player has switched off haptics in the system settings.
@MainActor
struct VictoryHaptics {
    struct Tap: Equatable {
        /// In seconds after the start of the show.
        let time: Double
        /// 0...1
        let strength: Double
    }

    /// A tap that is later than this no longer fits its bang, for example after the app was in the background.
    nonisolated static let tolerance = 0.1

    /// Returns after the last tap, or right away when the task is cancelled.
    func play(_ taps: [Tap], from start: ContinuousClock.Instant) async {
        let generator = UIImpactFeedbackGenerator(style: .heavy)
        for tap in taps {
            generator.prepare()
            let moment = start + .seconds(tap.time)
            guard (try? await Task.sleep(until: moment, tolerance: .milliseconds(5), clock: .continuous)) != nil else { return }
            guard ContinuousClock.now - moment < .seconds(Self.tolerance) else { continue }
            generator.impactOccurred(intensity: tap.strength)
        }
    }
}

extension Fireworks {
    /// One tap for each bang; the finale is the strongest.
    var taps: [VictoryHaptics.Tap] {
        rockets.sorted { $0.burst < $1.burst }
            .map { VictoryHaptics.Tap(time: $0.burst, strength: $0.isFinale ? 1 : 0.7) }
    }
}
