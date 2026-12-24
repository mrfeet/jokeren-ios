import Foundation

/// How fast cards visibly move to and from the piles, the hands and the table. Applies to the whole app.
/// Can be chosen under Settings in the app and in the Settings app (Settings.bundle uses the same key and values).
enum CardAnimation: String, CaseIterable, Identifiable {
    case none, slow, fast

    /// Key in UserDefaults.
    static let settingKey = "cardAnimation"
    /// Slow, so that everyone can easily follow which card is added.
    static let standard = CardAnimation.slow

    var id: String { rawValue }

    /// The chosen speed; an unknown value becomes the default.
    static func from(_ raw: String?) -> CardAnimation {
        raw.flatMap(CardAnimation.init) ?? standard
    }

    /// What really happens: with iOS Reduce Motion on, no cards fly.
    func effective(reduceMotion: Bool) -> CardAnimation { reduceMotion ? .none : self }

    // MARK: Timing (in seconds). All animation timings are here.

    /// How long a single card is on its way.
    var duration: Double {
        switch self {
        case .none: return 0
        case .slow: return 0.9
        case .fast: return 0.3
        }
    }

    /// The maximum duration of dealing a whole round.
    var dealLimit: Double {
        switch self {
        case .none: return 0
        case .slow: return 4
        case .fast: return 1.5
        }
    }

    /// Pause after a movement, before the computer continues.
    var rest: Double {
        switch self {
        case .none: return 0
        case .slow: return 0.3
        case .fast: return 0.1
        }
    }

    /// Wait with dealing until the New game screen or the result is closed.
    var dealDelay: Double { self == .none ? 0 : 0.6 }

    /// Time between the departure of two cards that move together.
    func stagger(count: Int) -> Double {
        count > 1 ? min(duration / 6, duration / Double(count - 1)) : 0
    }

    /// Time between the departure of two cards while dealing.
    func dealStagger(count: Int) -> Double {
        count > 1 ? min(duration / 6, (dealLimit - duration) / Double(count - 1)) : 0
    }
}
