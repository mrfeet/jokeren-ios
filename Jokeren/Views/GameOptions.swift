import SwiftUI

// MARK: - Rules
//
// The game rules (go down from, end of the game) are on the Rules set screen, reachable through
// the gear button in the game bar and through New game. Opponents, difficulty, display,
// card back and language are separately on New game. To add a new game rule:
//   1. Give it a key in `OptionKey` and a default value (also in `GameSetup` if the game needs it).
//   2. Add a row to the Game section in `GameOptionsForm` (or a new section).
//   3. Put the texts in Strings.swift.
//   4. Include it in `SavedRuleSet`, so that saved sets keep it too.
// Rules apply from the next game.

/// Keys in UserDefaults of all game options.
enum OptionKey {
    static let opponents = "opponents"
    static let minOpen = "minOpen"
    static let endScore = "endScore"
    static let jokerToHand = "jokerToHand"
    static let exactSetSwap = "exactSetSwap"
    static let freeSingleDiscard = "freeSingleDiscard"
    static let layOffNextTurn = "layOffNextTurn"
    static let hints = "hints"
    /// The saved sets of game rules (JSON of `[SavedRuleSet]`).
    static let savedRuleSets = "savedRuleSets"
    static let difficulty = Difficulty.settingKey
    static let displaySize = DisplaySize.settingKey
    static let cardBack = CardBackStyle.settingKey
    static let cardAnimation = CardAnimation.settingKey
    static let speechAssistance = SpeechAssistance.settingKey
}

/// The options a new game starts with, as they are in UserDefaults.
struct GameSetup: Equatable {
    var opponents = 2
    var minOpen = 30
    var endScore = 100
    var difficulty = Difficulty.standard
    var jokerToHand = true
    var exactSetSwap = false
    var freeSingleDiscard = false
    /// Has no switch on the Rules set screen yet, so it is always on for now.
    var layOffNextTurn = true
    var hints = true
    /// Replay the round of this code (can only be entered in debug builds; is not remembered).
    var code: RoundCode?

    static func load(_ defaults: UserDefaults = .standard) -> GameSetup {
        var setup = GameSetup()
        if let n = defaults.object(forKey: OptionKey.opponents) as? Int { setup.opponents = n }
        if let n = defaults.object(forKey: OptionKey.minOpen) as? Int { setup.minOpen = n }
        if let n = defaults.object(forKey: OptionKey.endScore) as? Int { setup.endScore = n }
        if let b = defaults.object(forKey: OptionKey.jokerToHand) as? Bool { setup.jokerToHand = b }
        if let b = defaults.object(forKey: OptionKey.exactSetSwap) as? Bool { setup.exactSetSwap = b }
        if let b = defaults.object(forKey: OptionKey.freeSingleDiscard) as? Bool { setup.freeSingleDiscard = b }
        if let b = defaults.object(forKey: OptionKey.layOffNextTurn) as? Bool { setup.layOffNextTurn = b }
        if let b = defaults.object(forKey: OptionKey.hints) as? Bool { setup.hints = b }
        if let n = defaults.object(forKey: OptionKey.difficulty) as? Int {
            setup.difficulty = Difficulty(rawValue: n) ?? .standard
        }
        return setup
    }
}

/// A set of game rules saved under a name (on the Rules set screen).
/// A new game rule belongs here too: put it in the struct, in `init(name:defaults:)` and in `apply(to:)`.
struct SavedRuleSet: Codable, Equatable, Identifiable {
    var name: String
    var minOpen = 30
    var endScore = 100
    var jokerToHand = true
    var exactSetSwap = false
    var freeSingleDiscard = false
    var layOffNextTurn = true
    var hints = true

    var id: String { name }

    init(name: String, minOpen: Int = 30, endScore: Int = 100, jokerToHand: Bool = true, exactSetSwap: Bool = false,
         freeSingleDiscard: Bool = false, layOffNextTurn: Bool = true, hints: Bool = true) {
        self.name = name
        self.minOpen = minOpen
        self.endScore = endScore
        self.jokerToHand = jokerToHand
        self.exactSetSwap = exactSetSwap
        self.freeSingleDiscard = freeSingleDiscard
        self.layOffNextTurn = layOffNextTurn
        self.hints = hints
    }

    /// The rules that are currently set, under this name.
    init(name: String, defaults: UserDefaults) {
        let setup = GameSetup.load(defaults)
        self.init(name: name, minOpen: setup.minOpen, endScore: setup.endScore,
                  jokerToHand: setup.jokerToHand, exactSetSwap: setup.exactSetSwap,
                  freeSingleDiscard: setup.freeSingleDiscard, layOffNextTurn: setup.layOffNextTurn, hints: setup.hints)
    }

    // A set from an older version lacks newer rules: those get their default value.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        minOpen = try c.decodeIfPresent(Int.self, forKey: .minOpen) ?? 30
        endScore = try c.decodeIfPresent(Int.self, forKey: .endScore) ?? 100
        jokerToHand = try c.decodeIfPresent(Bool.self, forKey: .jokerToHand) ?? true
        exactSetSwap = try c.decodeIfPresent(Bool.self, forKey: .exactSetSwap) ?? false
        freeSingleDiscard = try c.decodeIfPresent(Bool.self, forKey: .freeSingleDiscard) ?? false
        layOffNextTurn = try c.decodeIfPresent(Bool.self, forKey: .layOffNextTurn) ?? true
        hints = try c.decodeIfPresent(Bool.self, forKey: .hints) ?? true
    }

    /// Makes these rules the current rules.
    func apply(to defaults: UserDefaults) {
        defaults.set(minOpen, forKey: OptionKey.minOpen)
        defaults.set(endScore, forKey: OptionKey.endScore)
        defaults.set(jokerToHand, forKey: OptionKey.jokerToHand)
        defaults.set(exactSetSwap, forKey: OptionKey.exactSetSwap)
        defaults.set(freeSingleDiscard, forKey: OptionKey.freeSingleDiscard)
        defaults.set(layOffNextTurn, forKey: OptionKey.layOffNextTurn)
        defaults.set(hints, forKey: OptionKey.hints)
    }

    /// Whether this set has the same rules as `other` (the name does not count).
    func sameRules(as other: SavedRuleSet) -> Bool {
        minOpen == other.minOpen && endScore == other.endScore
            && jokerToHand == other.jokerToHand && exactSetSwap == other.exactSetSwap
            && freeSingleDiscard == other.freeSingleDiscard && layOffNextTurn == other.layOffNextTurn
            && hints == other.hints
    }

    /// For the summary with `L.optionsSummary`.
    var setup: GameSetup {
        GameSetup(minOpen: minOpen, endScore: endScore, jokerToHand: jokerToHand, exactSetSwap: exactSetSwap,
                  freeSingleDiscard: freeSingleDiscard, layOffNextTurn: layOffNextTurn, hints: hints)
    }

    /// Reads the saved sets from the JSON in UserDefaults; unreadable data gives an empty list.
    static func decodeList(_ data: Data) -> [SavedRuleSet] {
        guard !data.isEmpty else { return [] }
        return (try? JSONDecoder().decode([SavedRuleSet].self, from: data)) ?? []
    }

    static func encodeList(_ sets: [SavedRuleSet]) -> Data {
        (try? JSONEncoder().encode(sets)) ?? Data()
    }

    /// Adds `set` to `sets`. A set with the same name (ignoring case) is replaced.
    /// The list stays sorted by name.
    static func adding(_ set: SavedRuleSet, to sets: [SavedRuleSet]) -> [SavedRuleSet] {
        var result = sets.filter { $0.name.compare(set.name, options: .caseInsensitive) != .orderedSame }
        result.append(set)
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// The game rules as sections of a `Form`. Used on the Rules set screen
/// and as a page under New game.
struct GameOptionsForm: View {
    /// In the middle of a game: the game rules then say that they only apply from the next game.
    var gameInProgress = false

    @AppStorage(OptionKey.minOpen) private var minOpen = 30
    @AppStorage(OptionKey.endScore) private var endScore = 100
    @AppStorage(OptionKey.jokerToHand) private var jokerToHand = true
    @AppStorage(OptionKey.exactSetSwap) private var exactSetSwap = false
    @AppStorage(OptionKey.freeSingleDiscard) private var freeSingleDiscard = false
    @AppStorage(OptionKey.layOffNextTurn) private var layOffNextTurn = true
    @AppStorage(OptionKey.hints) private var hints = true
    @AppStorage(OptionKey.savedRuleSets) private var savedData = Data()

    @State private var askingName = false
    @State private var newName = ""

    private var savedSets: [SavedRuleSet] { SavedRuleSet.decodeList(savedData) }

    /// The rules that are currently set.
    private var current: SavedRuleSet {
        SavedRuleSet(name: "", minOpen: minOpen, endScore: endScore, jokerToHand: jokerToHand, exactSetSwap: exactSetSwap,
                     freeSingleDiscard: freeSingleDiscard, layOffNextTurn: layOffNextTurn, hints: hints)
    }

    private func use(_ set: SavedRuleSet) {
        minOpen = set.minOpen
        endScore = set.endScore
        jokerToHand = set.jokerToHand
        exactSetSwap = set.exactSetSwap
        freeSingleDiscard = set.freeSingleDiscard
        layOffNextTurn = set.layOffNextTurn
        hints = set.hints
    }

    private func saveCurrent() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var set = current
        set.name = name
        savedData = SavedRuleSet.encodeList(SavedRuleSet.adding(set, to: savedSets))
    }

    var body: some View {
        // Saved sets: tap to use, swipe to delete.
        Section {
            ForEach(savedSets) { set in
                Button {
                    use(set)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            // Fixed colors: otherwise the button tints everything in the accent color.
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

        // Game: applies from the next game.
        Section {
            Picker(L.openFrom, selection: $minOpen) {
                ForEach([30, 40, 51], id: \.self) { Text(L.points($0)).tag($0) }
            }
            Picker(L.gameEndsAt, selection: $endScore) {
                Text(L.penaltyLimit(100)).tag(100)
                Text(L.penaltyLimit(200)).tag(200)
                Text(L.oneRound).tag(0)
            }
            RuleToggle(title: L.jokerToHand, help: L.jokerToHandFooter, isOn: $jokerToHand)
            RuleToggle(title: L.exactSetSwap, help: L.exactSetSwapFooter, isOn: $exactSetSwap)
            RuleToggle(title: L.freeSingleDiscard, help: L.freeSingleDiscardFooter, isOn: $freeSingleDiscard)
            RuleToggle(title: L.hints, help: L.hintsFooter, isOn: $hints)
        } header: {
            Text(L.gameSection)
        } footer: {
            if gameInProgress { Text(L.appliesNextGame) }
        }
    }
}

/// A switch for a game rule, with the explanation of that rule in the same row.
private struct RuleToggle: View {
    let title: String
    let help: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                Text(help)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        // VoiceOver reads the name first and the explanation after it, as a hint.
        .accessibilityLabel(title)
        .accessibilityHint(help)
    }
}
