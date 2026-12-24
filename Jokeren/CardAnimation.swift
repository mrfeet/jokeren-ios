import Foundation

/// Hoe snel kaarten zichtbaar van en naar de stapels, de handen en de tafel gaan. Geldt voor de hele app.
/// Te kiezen bij Instellingen in de app en in de Instellingen-app (Settings.bundle gebruikt dezelfde sleutel en waarden).
enum CardAnimation: String, CaseIterable, Identifiable {
    case none, slow, fast

    /// Sleutel in UserDefaults.
    static let settingKey = "cardAnimation"
    /// Langzaam, zodat iedereen goed kan volgen welke kaart erbij komt.
    static let standard = CardAnimation.slow

    var id: String { rawValue }

    /// De gekozen snelheid; een onbekende waarde wordt de standaard.
    static func from(_ raw: String?) -> CardAnimation {
        raw.flatMap(CardAnimation.init) ?? standard
    }

    /// Wat er echt gebeurt: met Verminder beweging van iOS vliegen er geen kaarten.
    func effective(reduceMotion: Bool) -> CardAnimation { reduceMotion ? .none : self }

    // MARK: Tijden (in seconden). Alle tijden van de animaties staan hier.

    /// Hoe lang één kaart onderweg is.
    var duration: Double {
        switch self {
        case .none: return 0
        case .slow: return 0.9
        case .fast: return 0.3
        }
    }

    /// Hoe lang het uitdelen van een hele ronde hooguit duurt.
    var dealLimit: Double {
        switch self {
        case .none: return 0
        case .slow: return 4
        case .fast: return 1.5
        }
    }

    /// Rust na een beweging, voordat de computer verdergaat.
    var rest: Double {
        switch self {
        case .none: return 0
        case .slow: return 0.3
        case .fast: return 0.1
        }
    }

    /// Wachten met uitdelen tot het scherm Nieuw spel of de uitslag dicht is.
    var dealDelay: Double { self == .none ? 0 : 0.6 }

    /// Tijd tussen het vertrek van twee kaarten die samen bewegen.
    func stagger(count: Int) -> Double {
        count > 1 ? min(duration / 6, duration / Double(count - 1)) : 0
    }

    /// Tijd tussen het vertrek van twee kaarten bij het uitdelen.
    func dealStagger(count: Int) -> Double {
        count > 1 ? min(duration / 6, (dealLimit - duration) / Double(count - 1)) : 0
    }
}
