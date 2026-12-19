import SwiftUI

// MARK: - Regels
//
// De spelregels (uitkomen vanaf, einde van het spel) staan op het scherm Regels, bereikbaar via
// de tandwielknop in de spelbalk en via Nieuw spel. Tegenstanders, moeilijkheid, weergave,
// achterkant en taal staan los op Nieuw spel. Een nieuwe spelregel toevoegen:
//   1. Geef hem een sleutel in `OptionKey` en een standaardwaarde (ook in `GameSetup` als het spel hem nodig heeft).
//   2. Voeg in `GameOptionsForm` een regel toe aan de sectie Spel (of een nieuwe sectie).
//   3. Zet de teksten in Strings.swift.
// Regels gelden vanaf het volgende spel.

/// Sleutels in UserDefaults van alle spelopties.
enum OptionKey {
    static let opponents = "opponents"
    static let minOpen = "minOpen"
    static let endScore = "endScore"
    static let jokerToHand = "jokerToHand"
    static let exactSetSwap = "exactSetSwap"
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
    var jokerToHand = true
    var exactSetSwap = false

    static func load(_ defaults: UserDefaults = .standard) -> GameSetup {
        var setup = GameSetup()
        if let n = defaults.object(forKey: OptionKey.opponents) as? Int { setup.opponents = n }
        if let n = defaults.object(forKey: OptionKey.minOpen) as? Int { setup.minOpen = n }
        if let n = defaults.object(forKey: OptionKey.endScore) as? Int { setup.endScore = n }
        if let b = defaults.object(forKey: OptionKey.jokerToHand) as? Bool { setup.jokerToHand = b }
        if let b = defaults.object(forKey: OptionKey.exactSetSwap) as? Bool { setup.exactSetSwap = b }
        if let n = defaults.object(forKey: OptionKey.difficulty) as? Int {
            setup.difficulty = Difficulty(rawValue: n) ?? .standard
        }
        return setup
    }
}

/// De spelregels als secties van een `Form`. Wordt gebruikt in het scherm Regels
/// en als pagina onder Nieuw spel.
struct GameOptionsForm: View {
    /// Midden in een spel: dan staat bij de spelregels dat ze pas bij het volgende spel gelden.
    var gameInProgress = false

    @AppStorage(OptionKey.minOpen) private var minOpen = 30
    @AppStorage(OptionKey.endScore) private var endScore = 100
    @AppStorage(OptionKey.jokerToHand) private var jokerToHand = true
    @AppStorage(OptionKey.exactSetSwap) private var exactSetSwap = false

    var body: some View {
        // Spel: geldt vanaf het volgende spel.
        Section {
            Picker(L.openFrom, selection: $minOpen) {
                ForEach([30, 40, 51], id: \.self) { Text(L.points($0)).tag($0) }
            }
            Picker(L.gameEndsAt, selection: $endScore) {
                Text(L.penaltyLimit(100)).tag(100)
                Text(L.penaltyLimit(200)).tag(200)
                Text(L.oneRound).tag(0)
            }
            Toggle(L.jokerToHand, isOn: $jokerToHand)
            Toggle(L.exactSetSwap, isOn: $exactSetSwap)
        } header: {
            Text(L.gameSection)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(L.jokerToHandFooter)
                Text(L.exactSetSwapFooter)
                if gameInProgress { Text(L.appliesNextGame) }
            }
        }
    }
}

/// Het scherm Regels, geopend met de tandwielknop in de spelbalk.
struct GameOptionsView: View {
    var gameInProgress = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { GameOptionsForm(gameInProgress: gameInProgress) }
                .navigationTitle(L.ruleSet)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(L.done) { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}
