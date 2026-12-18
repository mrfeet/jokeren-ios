import SwiftUI
import UIKit

// MARK: - Spelopties
//
// Alle spelopties staan op één scherm, bereikbaar via de knop Spelopties (tandwiel) in de spelbalk
// en via Nieuw spel. Een nieuwe optie toevoegen:
//   1. Geef hem een sleutel in `OptionKey` en een standaardwaarde.
//   2. Voeg in `GameOptionsForm` een regel toe aan de passende sectie (of een nieuwe sectie).
//   3. Zet de teksten in Strings.swift.
// Opties voor het spelverloop gaan in de sectie Spel en gelden vanaf het volgende spel;
// opties voor het uiterlijk gaan in Weergave en gelden meteen.

/// Sleutels in UserDefaults van alle spelopties.
enum OptionKey {
    static let opponents = "opponents"
    static let minOpen = "minOpen"
    static let endScore = "endScore"
    static let difficulty = Difficulty.settingKey
    static let displaySize = DisplaySize.settingKey
    static let cardBack = CardBackStyle.settingKey
}

/// De opties waarmee een nieuw spel begint, zoals ze in UserDefaults staan.
struct GameSetup: Equatable {
    var opponents = 2
    var minOpen = 30
    var endScore = 100
    var difficulty = Difficulty.standard

    static func load(_ defaults: UserDefaults = .standard) -> GameSetup {
        var setup = GameSetup()
        if let n = defaults.object(forKey: OptionKey.opponents) as? Int { setup.opponents = n }
        if let n = defaults.object(forKey: OptionKey.minOpen) as? Int { setup.minOpen = n }
        if let n = defaults.object(forKey: OptionKey.endScore) as? Int { setup.endScore = n }
        if let n = defaults.object(forKey: OptionKey.difficulty) as? Int {
            setup.difficulty = Difficulty(rawValue: n) ?? .standard
        }
        return setup
    }
}

/// Alle spelopties als secties van een `Form`. Wordt gebruikt in het Spelopties-scherm
/// en als pagina onder Nieuw spel.
struct GameOptionsForm: View {
    /// Midden in een spel: dan staat bij de spelregels dat ze pas bij het volgende spel gelden.
    var gameInProgress = false

    @AppStorage(OptionKey.opponents) private var opponents = 2
    @AppStorage(OptionKey.minOpen) private var minOpen = 30
    @AppStorage(OptionKey.endScore) private var endScore = 100
    @AppStorage(OptionKey.difficulty) private var difficulty = Difficulty.standard.rawValue
    @AppStorage(OptionKey.displaySize) private var displaySize = DisplaySize.standard.rawValue
    @AppStorage(OptionKey.cardBack) private var cardBack = CardBackStyle.standard.rawValue
    @Environment(\.openURL) private var openURL

    var body: some View {
        // Spel: geldt vanaf het volgende spel.
        Section {
            Picker(L.opponents, selection: $opponents) {
                ForEach(1...3, id: \.self) { Text("\($0)").tag($0) }
            }
            Picker(L.difficulty, selection: $difficulty) {
                ForEach(Difficulty.allCases) { Text(L.difficultyName($0)).tag($0.rawValue) }
            }
            Picker(L.openFrom, selection: $minOpen) {
                ForEach([30, 40, 51], id: \.self) { Text(L.points($0)).tag($0) }
            }
            Picker(L.gameEndsAt, selection: $endScore) {
                Text(L.penaltyLimit(100)).tag(100)
                Text(L.penaltyLimit(200)).tag(200)
                Text(L.oneRound).tag(0)
            }
        } header: {
            Text(L.gameSection)
        } footer: {
            if gameInProgress { Text(L.appliesNextGame) }
        }

        // Weergave: geldt meteen.
        Section {
            Picker(L.displaySize, selection: $displaySize) {
                ForEach(DisplaySize.allCases) { Text(L.displaySizeName($0)).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
        } header: {
            Text(L.display)
        } footer: {
            Text(L.displaySizeFooter)
        }

        Section(L.cardBack) {
            CardBackPicker(selection: $cardBack)
        }

        Section(L.languageSetting) {
            Button(L.changeLanguageInSettings) {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        }
    }
}

/// Het Spelopties-scherm, geopend met de tandwielknop in de spelbalk.
struct GameOptionsView: View {
    var gameInProgress = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { GameOptionsForm(gameInProgress: gameInProgress) }
                .navigationTitle(L.gameOptions)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(L.done) { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}
