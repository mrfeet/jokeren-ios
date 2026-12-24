import SwiftUI

// MARK: - Regels
//
// De spelregels (uitkomen vanaf, einde van het spel) staan op het scherm Regels, bereikbaar via
// de tandwielknop in de spelbalk en via Nieuw spel. Tegenstanders, moeilijkheid, weergave,
// achterkant en taal staan los op Nieuw spel. Een nieuwe spelregel toevoegen:
//   1. Geef hem een sleutel in `OptionKey` en een standaardwaarde (ook in `GameSetup` als het spel hem nodig heeft).
//   2. Voeg in `GameOptionsForm` een regel toe aan de sectie Spel (of een nieuwe sectie).
//   3. Zet de teksten in Strings.swift.
//   4. Neem hem op in `SavedRuleSet`, zodat opgeslagen sets hem ook bewaren.
// Regels gelden vanaf het volgende spel.

/// Sleutels in UserDefaults van alle spelopties.
enum OptionKey {
    static let opponents = "opponents"
    static let minOpen = "minOpen"
    static let endScore = "endScore"
    static let jokerToHand = "jokerToHand"
    static let exactSetSwap = "exactSetSwap"
    static let freeSingleDiscard = "freeSingleDiscard"
    /// De opgeslagen sets spelregels (JSON van `[SavedRuleSet]`).
    static let savedRuleSets = "savedRuleSets"
    static let difficulty = Difficulty.settingKey
    static let displaySize = DisplaySize.settingKey
    static let cardBack = CardBackStyle.settingKey
    static let cardAnimation = CardAnimation.settingKey
    static let speechAssistance = SpeechAssistance.settingKey
}

/// De opties waarmee een nieuw spel begint, zoals ze in UserDefaults staan.
struct GameSetup: Equatable {
    var opponents = 2
    var minOpen = 30
    var endScore = 100
    var difficulty = Difficulty.standard
    var jokerToHand = true
    var exactSetSwap = false
    var freeSingleDiscard = false
    /// Speel de ronde van deze code na (alleen in te voeren in debug-builds; wordt niet onthouden).
    var code: RoundCode?

    static func load(_ defaults: UserDefaults = .standard) -> GameSetup {
        var setup = GameSetup()
        if let n = defaults.object(forKey: OptionKey.opponents) as? Int { setup.opponents = n }
        if let n = defaults.object(forKey: OptionKey.minOpen) as? Int { setup.minOpen = n }
        if let n = defaults.object(forKey: OptionKey.endScore) as? Int { setup.endScore = n }
        if let b = defaults.object(forKey: OptionKey.jokerToHand) as? Bool { setup.jokerToHand = b }
        if let b = defaults.object(forKey: OptionKey.exactSetSwap) as? Bool { setup.exactSetSwap = b }
        if let b = defaults.object(forKey: OptionKey.freeSingleDiscard) as? Bool { setup.freeSingleDiscard = b }
        if let n = defaults.object(forKey: OptionKey.difficulty) as? Int {
            setup.difficulty = Difficulty(rawValue: n) ?? .standard
        }
        return setup
    }
}

/// Een set spelregels die onder een naam is opgeslagen (op het scherm Regels).
/// Een nieuwe spelregel hoort hier ook bij: zet hem in de struct, in `init(name:defaults:)` en in `apply(to:)`.
struct SavedRuleSet: Codable, Equatable, Identifiable {
    var name: String
    var minOpen = 30
    var endScore = 100
    var jokerToHand = true
    var exactSetSwap = false
    var freeSingleDiscard = false

    var id: String { name }

    init(name: String, minOpen: Int = 30, endScore: Int = 100, jokerToHand: Bool = true, exactSetSwap: Bool = false,
         freeSingleDiscard: Bool = false) {
        self.name = name
        self.minOpen = minOpen
        self.endScore = endScore
        self.jokerToHand = jokerToHand
        self.exactSetSwap = exactSetSwap
        self.freeSingleDiscard = freeSingleDiscard
    }

    /// De regels die nu ingesteld zijn, onder deze naam.
    init(name: String, defaults: UserDefaults) {
        let setup = GameSetup.load(defaults)
        self.init(name: name, minOpen: setup.minOpen, endScore: setup.endScore,
                  jokerToHand: setup.jokerToHand, exactSetSwap: setup.exactSetSwap,
                  freeSingleDiscard: setup.freeSingleDiscard)
    }

    // Een set uit een oudere versie mist nieuwere regels: die krijgen hun standaardwaarde.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        minOpen = try c.decodeIfPresent(Int.self, forKey: .minOpen) ?? 30
        endScore = try c.decodeIfPresent(Int.self, forKey: .endScore) ?? 100
        jokerToHand = try c.decodeIfPresent(Bool.self, forKey: .jokerToHand) ?? true
        exactSetSwap = try c.decodeIfPresent(Bool.self, forKey: .exactSetSwap) ?? false
        freeSingleDiscard = try c.decodeIfPresent(Bool.self, forKey: .freeSingleDiscard) ?? false
    }

    /// Zet deze regels als de huidige regels.
    func apply(to defaults: UserDefaults) {
        defaults.set(minOpen, forKey: OptionKey.minOpen)
        defaults.set(endScore, forKey: OptionKey.endScore)
        defaults.set(jokerToHand, forKey: OptionKey.jokerToHand)
        defaults.set(exactSetSwap, forKey: OptionKey.exactSetSwap)
        defaults.set(freeSingleDiscard, forKey: OptionKey.freeSingleDiscard)
    }

    /// Of deze set dezelfde regels heeft als `other` (de naam telt niet mee).
    func sameRules(as other: SavedRuleSet) -> Bool {
        minOpen == other.minOpen && endScore == other.endScore
            && jokerToHand == other.jokerToHand && exactSetSwap == other.exactSetSwap
            && freeSingleDiscard == other.freeSingleDiscard
    }

    /// Voor de samenvatting met `L.optionsSummary`.
    var setup: GameSetup {
        GameSetup(minOpen: minOpen, endScore: endScore, jokerToHand: jokerToHand, exactSetSwap: exactSetSwap,
                  freeSingleDiscard: freeSingleDiscard)
    }

    /// Lees de opgeslagen sets uit de JSON in UserDefaults; onleesbare gegevens geven een lege lijst.
    static func decodeList(_ data: Data) -> [SavedRuleSet] {
        guard !data.isEmpty else { return [] }
        return (try? JSONDecoder().decode([SavedRuleSet].self, from: data)) ?? []
    }

    static func encodeList(_ sets: [SavedRuleSet]) -> Data {
        (try? JSONEncoder().encode(sets)) ?? Data()
    }

    /// Voegt `set` toe aan `sets`. Een set met dezelfde naam (hoofdletters tellen niet) wordt vervangen.
    /// De lijst blijft op naam gesorteerd.
    static func adding(_ set: SavedRuleSet, to sets: [SavedRuleSet]) -> [SavedRuleSet] {
        var result = sets.filter { $0.name.compare(set.name, options: .caseInsensitive) != .orderedSame }
        result.append(set)
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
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
    @AppStorage(OptionKey.freeSingleDiscard) private var freeSingleDiscard = false
    @AppStorage(OptionKey.savedRuleSets) private var savedData = Data()

    @State private var askingName = false
    @State private var newName = ""

    private var savedSets: [SavedRuleSet] { SavedRuleSet.decodeList(savedData) }

    /// De regels die nu ingesteld zijn.
    private var current: SavedRuleSet {
        SavedRuleSet(name: "", minOpen: minOpen, endScore: endScore, jokerToHand: jokerToHand, exactSetSwap: exactSetSwap,
                     freeSingleDiscard: freeSingleDiscard)
    }

    private func use(_ set: SavedRuleSet) {
        minOpen = set.minOpen
        endScore = set.endScore
        jokerToHand = set.jokerToHand
        exactSetSwap = set.exactSetSwap
        freeSingleDiscard = set.freeSingleDiscard
    }

    private func saveCurrent() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var set = current
        set.name = name
        savedData = SavedRuleSet.encodeList(SavedRuleSet.adding(set, to: savedSets))
    }

    var body: some View {
        // Opgeslagen sets: tik om te gebruiken, veeg om te verwijderen.
        Section {
            ForEach(savedSets) { set in
                Button {
                    use(set)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            // Vaste kleuren: anders kleurt de knop alles in de accentkleur.
                            Text(set.name).foregroundStyle(Color(uiColor: .label))
                            Text(L.optionsSummary(set.setup))
                                .font(.footnote)
                                .foregroundStyle(Color(uiColor: .secondaryLabel))
                        }
                        Spacer()
                        if set.sameRules(as: current) {
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                    }
                }
                .accessibilityAddTraits(set.sameRules(as: current) ? .isSelected : [])
            }
            .onDelete { offsets in
                var sets = savedSets
                sets.remove(atOffsets: offsets)
                savedData = SavedRuleSet.encodeList(sets)
            }
            Button {
                newName = savedSets.first { $0.sameRules(as: current) }?.name ?? ""
                askingName = true
            } label: {
                Label(L.saveRuleSet, systemImage: "square.and.arrow.down")
            }
        } header: {
            Text(L.savedRuleSets)
        } footer: {
            if !savedSets.isEmpty { Text(L.savedRuleSetsFooter) }
        }
        .alert(L.saveRuleSetTitle, isPresented: $askingName) {
            TextField(L.ruleSetName, text: $newName)
            Button(L.save) { saveCurrent() }
                .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button(L.cancel, role: .cancel) {}
        } message: {
            Text(L.saveRuleSetMessage)
        }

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
            Toggle(L.freeSingleDiscard, isOn: $freeSingleDiscard)
        } header: {
            Text(L.gameSection)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(L.jokerToHandFooter)
                Text(L.exactSetSwapFooter)
                Text(L.freeSingleDiscardFooter)
                if gameInProgress { Text(L.appliesNextGame) }
            }
        }
    }
}
