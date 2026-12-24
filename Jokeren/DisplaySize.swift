import SwiftUI

/// How large cards and text appear on screen. Can be chosen under New game → Display.
enum DisplaySize: Int, CaseIterable, Identifiable {
    case normal, large, extraLarge

    /// Key in UserDefaults.
    static let settingKey = "displaySize"
    static let standard = DisplaySize.normal

    var id: Int { rawValue }

    /// The chosen size; an unknown value becomes the default.
    static func from(_ raw: Int) -> DisplaySize {
        DisplaySize(rawValue: raw) ?? standard
    }

    /// Factor by which the card width is enlarged.
    var cardScale: CGFloat {
        switch self {
        case .normal: return 1
        case .large: return 1.2
        case .extraLarge: return 1.4
        }
    }

    /// Minimum text size. If the device's text size is already larger, that one still applies.
    var typeSize: DynamicTypeSize {
        switch self {
        case .normal: return .large
        case .large: return .xxLarge
        case .extraLarge: return .xxxLarge
        }
    }

    /// The text size the app uses: the larger of this setting and the device's own.
    func typeSize(system: DynamicTypeSize) -> DynamicTypeSize {
        max(system, typeSize)
    }
}
