import SwiftUI

/// Hoe groot kaarten en teksten in beeld staan. Te kiezen bij Spelopties → Weergave.
enum DisplaySize: Int, CaseIterable, Identifiable {
    case normal, large, extraLarge

    /// Sleutel in UserDefaults.
    static let settingKey = "displaySize"
    static let standard = DisplaySize.normal

    var id: Int { rawValue }

    /// De gekozen grootte; een onbekende waarde wordt de standaard.
    static func from(_ raw: Int) -> DisplaySize {
        DisplaySize(rawValue: raw) ?? standard
    }

    /// Factor waarmee de kaartbreedte wordt vergroot.
    var cardScale: CGFloat {
        switch self {
        case .normal: return 1
        case .large: return 1.2
        case .extraLarge: return 1.4
        }
    }

    /// Minimale tekstgrootte. Staat de tekstgrootte van het toestel al groter, dan blijft die gelden.
    var typeSize: DynamicTypeSize {
        switch self {
        case .normal: return .large
        case .large: return .xxLarge
        case .extraLarge: return .xxxLarge
        }
    }

    /// De tekstgrootte die de app gebruikt: de grootste van deze instelling en die van het toestel.
    func typeSize(system: DynamicTypeSize) -> DynamicTypeSize {
        max(system, typeSize)
    }
}
