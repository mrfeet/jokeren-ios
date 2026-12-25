import SwiftUI
import UIKit

/// Een nieuw spel: tegenstanders, moeilijkheid en spelregels. Weergave, achterkant en taal
/// gelden voor alle spellen en staan in `AppSettingsView`.
struct SetupView: View {
    var onStart: (GameSetup) -> Void
    /// Liever online spelen; nil = niet aanbieden.
    var onOnline: (() -> Void)? = nil

    // De spelregels zelf staan in `GameOptionsForm` (Regels); hier alleen voor de samenvatting.
    @AppStorage(OptionKey.opponents) private var opponents = 2
    @AppStorage(OptionKey.minOpen) private var minOpen = 30
    @AppStorage(OptionKey.endScore) private var endScore = 100
    @AppStorage(OptionKey.difficulty) private var difficulty = Difficulty.standard.rawValue
    @AppStorage(OptionKey.jokerToHand) private var jokerToHand = true
    @AppStorage(OptionKey.exactSetSwap) private var exactSetSwap = false
    @AppStorage(OptionKey.freeSingleDiscard) private var freeSingleDiscard = false

    #if DEBUG
    @State private var codeText = ""
    @FocusState private var codeFocused: Bool
    private var code: RoundCode? { RoundCode(codeText) }
    private var codeIsInvalid: Bool {
        code == nil && !codeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    #else
    private let code: RoundCode? = nil
    private let codeIsInvalid = false
    #endif

    private static let startID = "start"

    private var setup: GameSetup {
        GameSetup(opponents: opponents, minOpen: minOpen, endScore: endScore,
                  difficulty: Difficulty(rawValue: difficulty) ?? .standard, jokerToHand: jokerToHand,
                  exactSetSwap: exactSetSwap, freeSingleDiscard: freeSingleDiscard, code: code)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    Section {
                        Text(L.setupIntro)
                        NavigationLink {
                            RulesList(minOpen: minOpen, jokerToHand: jokerToHand, exactSetSwap: exactSetSwap,
                                      freeSingleDiscard: freeSingleDiscard)
                        } label: {
                            Label(L.howToPlay, systemImage: "questionmark.circle")
                        }
                    }
                    if let onOnline {
                        Section {
                            Button(action: onOnline) { Label(L.playOnline, systemImage: "globe") }
                        } footer: {
                            Text(L.playOnlineFooter)
                        }
                    }
                    Section {
                        Picker(L.opponents, selection: $opponents) {
                            ForEach(1...3, id: \.self) { Text("\($0)").tag($0) }
                        }
                        Picker(L.difficulty, selection: $difficulty) {
                            ForEach(Difficulty.allCases) { Text(L.difficultyName($0)).tag($0.rawValue) }
                        }
                        NavigationLink {
                            Form { GameOptionsForm() }
                                .navigationTitle(L.ruleSet)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Label(L.ruleSet, systemImage: "gearshape")
                                Text(L.optionsSummary(setup))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    #if DEBUG
                    codeSection
                    #endif
                    Section {
                        Button {
                            onStart(setup)
                        } label: {
                            Text(L.start).bold().frame(maxWidth: .infinity)
                        }
                        .disabled(codeIsInvalid)
                        .id(Self.startID)
                    }
                }
                #if DEBUG
                .task(id: codeFocused) {
                    // Schuif door tot en met Start, zodat de melding over de code niet achter het toetsenbord valt.
                    guard codeFocused, (try? await Task.sleep(for: .seconds(0.5))) != nil else { return }
                    withAnimation { proxy.scrollTo(Self.startID, anchor: .bottom) }
                }
                #endif
            }
            .navigationTitle(L.newGame)
        }
        .presentationDetents([.medium, .large])
    }

    #if DEBUG
    /// De code van een eerdere ronde, om met dezelfde geschudde kaarten te spelen.
    private var codeSection: some View {
        Section {
            TextField(L.codePlaceholder, text: $codeText)
                .focused($codeFocused)
                .font(.body.monospaced())
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .accessibilityLabel(L.codeSection)
        } header: {
            Text(L.codeSection)
        } footer: {
            if let code {
                Text(L.codeValid(players: code.players, starter: code.starter))
            } else if codeIsInvalid {
                Text(L.codeInvalid).foregroundStyle(.red)
            } else {
                Text(L.codeFooter)
            }
        }
    }
    #endif
}

struct RoundResultView: View {
    let result: RoundResult
    var onContinue: () -> Void
    /// Alleen aan het eind van het spel: terug naar het overzicht van spellen.
    var onShowGames: (() -> Void)? = nil
    /// Online is er na het spel geen knop Nieuw spel, maar ga je terug naar het overzicht.
    var isOnline = false

    private var headline: String {
        guard let name = result.winnerName else { return result.stuck == true ? L.stuck : L.outOfCards }
        return L.wentOut(name, human: result.humanWon)
    }

    private var championLine: String {
        L.winsGame(result.champions, humanAlone: result.humanSoleChampion)
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(result.gameOver ? L.gameOver : L.roundOver)
                .font(.system(size: 32, weight: .bold, design: .serif))
                .foregroundStyle(Color.gold)
            Text(headline).font(.title3.bold())
            if result.stuck == true {
                Text(L.stuckExplanation)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                GridRow {
                    Text(L.player).bold()
                    Text(L.thisRound).bold().gridColumnAlignment(.trailing)
                    Text(L.total).bold().gridColumnAlignment(.trailing)
                }
                Divider().overlay(Color.white.opacity(0.4))
                ForEach(result.rows) { row in
                    GridRow {
                        Text(row.name)
                        Text("\(row.points)")
                        Text("\(row.total)")
                    }
                }
            }

            if result.gameOver {
                Text(championLine).font(.title2.bold()).foregroundStyle(Color.gold)
            }

            HStack(spacing: 10) {
                if let onShowGames {
                    Button(L.backToGames, action: onShowGames).buttonStyle(PillButton())
                }
                Button(!result.gameOver ? L.nextRound : isOnline ? L.backToGames : L.newGame, action: onContinue)
                    .buttonStyle(PillButton(primary: true))
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            // Achter de tekst, zodat de uitslag leesbaar blijft en de knoppen werken.
            if result.humanWonGame { FireworksView().ignoresSafeArea() }
        }
        .background(Color.feltDark)
        .foregroundStyle(.white)
        // Het vuurwerk krijgt het hele scherm.
        .presentationDetents(result.humanWonGame ? [.large] : [.medium, .large])
    }
}

struct LogView: View {
    let entries: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(Array(entries.enumerated()), id: \.offset) { item in
                Text(item.element)
            }
            .navigationTitle(L.history)
            .toolbar { Button(L.done) { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Kiezen welke kaart de joker voorstelt: elke mogelijkheid staat er als complete combinatie,
/// met de joker als de kaart die hij dan is (paars omrand).
struct JokerChoiceView: View {
    let choice: JokerChoice
    var cardWidth: CGFloat = 46
    var onChoose: (MeldInfo) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(choice.options.indices, id: \.self) { i in
                        let info = choice.options[i]
                        Button { onChoose(info) } label: { JokerOptionRow(info: info, cardWidth: cardWidth) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L.jokerOption(info.jokerMeanings.map(\.name), value: info.value))
                    }
                }
                .padding()
            }
            .background(LinearGradient(colors: [.felt, .feltDark], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            .navigationTitle(L.chooseJokersTitle(choice.options.first?.jokerMeanings.count ?? 1))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L.cancel) { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Eén mogelijkheid in de jokerkeuze: de combinatie zoals hij dan ligt, en de punten.
struct JokerOptionRow: View {
    let info: MeldInfo
    var cardWidth: CGFloat = 46

    var body: some View {
        HStack(spacing: 12) {
            // Lange rijen schuiven in elkaar, zodat ze op het scherm passen.
            HStack(spacing: info.layout.count > 5 ? -cardWidth * 0.45 : 4) {
                ForEach(info.layout, id: \.card.id) { slot in
                    if slot.card.isJoker {
                        CardView(card: Card(id: -1, suit: slot.suit, rank: slot.rank), width: cardWidth)
                            .overlay(RoundedRectangle(cornerRadius: cardWidth * 0.13)
                                .stroke(Color.jokerPurple, lineWidth: 3))
                            .overlay(alignment: .bottom) {
                                Text(L.jokerLabel)
                                    .font(.system(size: cardWidth * 0.16, weight: .heavy))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 3)
                                    .background(Color.jokerPurple, in: RoundedRectangle(cornerRadius: 3))
                                    .offset(y: cardWidth * 0.12)
                            }
                    } else {
                        CardView(card: slot.card, width: cardWidth)
                    }
                }
            }
            .padding(.vertical, cardWidth * 0.15)
            Spacer(minLength: 0)
            Text(L.pointsShort(info.value))
                .font(.headline)
                .foregroundStyle(Color.gold)
        }
        .padding(10)
        .background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
    }
}

/// Settings for the whole app (all games): size of cards and text, card animations, speech, card back and language.
/// Opened with the gear in the overview and in the game bar.
struct AppSettingsView: View {
    @AppStorage(OptionKey.displaySize) private var displaySize = DisplaySize.standard.rawValue
    @AppStorage(OptionKey.cardBack) private var cardBack = CardBackStyle.standard.rawValue
    @AppStorage(OptionKey.cardAnimation) private var cardAnimation = CardAnimation.standard.rawValue
    @AppStorage(OptionKey.speechAssistance) private var speechAssistance = SpeechAssistance.standard
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    /// Midden in een spel: dan staat er ook een link naar de spelregels.
    var gameInProgress = false

    var body: some View {
        NavigationStack {
            Form {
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

                Section {
                    Picker(L.cardAnimations, selection: $cardAnimation) {
                        ForEach(CardAnimation.allCases) { Text(L.cardAnimationName($0)).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text(L.cardAnimations)
                } footer: {
                    Text(L.cardAnimationsFooter)
                }

                Section {
                    Toggle(L.speechAssistance, isOn: $speechAssistance)
                    if speechAssistance {
                        NavigationLink(L.voice) { VoicePickerView() }
                    }
                } footer: {
                    Text(L.speechAssistanceFooter)
                }

                Section(L.cardBack) {
                    CardBackPicker(selection: $cardBack)
                }

                Section(L.languageSetting) {
                    Button(L.changeLanguageInSettings) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }

                Section {
                    NavigationLink {
                        Form { GameOptionsForm(gameInProgress: gameInProgress) }
                            .navigationTitle(L.ruleSet)
                    } label: {
                        Label(L.ruleSet, systemImage: "list.bullet.rectangle")
                    }
                }
            }
            .navigationTitle(L.settings)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L.done) { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}
