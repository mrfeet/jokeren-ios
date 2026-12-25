import AVFoundation

/// The voice of Voice assistance, chosen in the app itself. Apps cannot rely on the voice chosen in the
/// Accessibility settings: since iOS 26, `AVSpeechSynthesisVoice(language:)` ignores it.
struct VoiceChoice: Identifiable, Equatable {
    /// The identifier iOS uses for the voice.
    let id: String
    let name: String
    /// For example nl-NL or nl-BE.
    let region: String
    var gender = AVSpeechSynthesisVoiceGender.unspecified
    var quality = AVSpeechSynthesisVoiceQuality.default

    /// Key in UserDefaults; each language of the app has its own voice. Empty or missing: automatic.
    static func settingKey(_ language: Language) -> String {
        language == .dutch ? "voiceDutch" : "voiceEnglish"
    }

    /// The voices on this device that speak `language`, best quality first. Can block; don't call on the main thread.
    static func installed(for language: Language) -> [VoiceChoice] {
        sorted(AVSpeechSynthesisVoice.speechVoices()
            .filter { !$0.voiceTraits.contains(.isNoveltyVoice) }
            .map { VoiceChoice(id: $0.identifier, name: $0.name, region: $0.language, gender: $0.gender, quality: $0.quality) },
               for: language)
    }

    static func sorted(_ voices: [VoiceChoice], for language: Language) -> [VoiceChoice] {
        voices.filter { $0.region.prefix(2) == language.speechCode.prefix(2) }
            .sorted {
                if $0.quality != $1.quality { return $0.quality.rawValue > $1.quality.rawValue }
                // The usual region of the language goes first.
                let usual = ($0.region == language.speechCode, $1.region == language.speechCode)
                if usual.0 != usual.1 { return usual.0 }
                return ($0.region, $0.name, $0.id) < ($1.region, $1.name, $1.id)
            }
    }

    /// The voice to speak with: the chosen one, or automatically the best one for the usual region.
    /// A chosen voice that was removed from the device falls back to automatic.
    static func pick(from voices: [VoiceChoice], chosen: String?, standard: VoiceChoice?, for language: Language) -> VoiceChoice? {
        if let chosen, let voice = voices.first(where: { $0.id == chosen }) { return voice }
        let best = voices.first { $0.region == language.speechCode }
        if let standard {
            guard standard.quality == .default, let best, best.quality.rawValue > standard.quality.rawValue else { return standard }
        }
        return best
    }
}
