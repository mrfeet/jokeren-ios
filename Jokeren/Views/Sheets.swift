import SwiftUI
import UIKit

/// A new game: opponents, difficulty and game rules. Display, card back and language
/// apply to all games and are in `AppSettingsView`.
struct SetupView: View {
    var onStart: (GameSetup) -> Void
    /// Play online instead; nil = do not offer it.
    var onOnline: (() -> Void)? = nil

    // The game rules themselves are in `GameOptionsForm` (Rules set); here only for the summary.
    @AppStorage(OptionKey.opponents) private var opponents = 2
    @AppStorage(OptionKey.minOpen) private var minOpen = 30
    @AppStorage(OptionKey.endScore) private var endScore = 100
    @AppStorage(OptionKey.difficulty) private var difficulty = Difficulty.standard.rawValue
    @AppStorage(OptionKey.jokerToHand) private var jokerToHand = true
    @AppStorage(OptionKey.exactSetSwap) private var exactSetSwap = false
    @AppStorage(OptionKey.freeSingleDiscard) private var freeSingleDiscard = false
    @AppStorage(OptionKey.layOffNextTurn) private var layOffNextTurn = true
    @AppStorage(OptionKey.hints) private var hints = true
    @Environment(\.dismiss) private var dismiss
    /// The lesson that is open.
    @State private var lesson: LessonID?
    /// The open screens above the options; only the list of lessons is in here.
    @State private var path: [LessonListPage] = []
    private struct LessonListPage: Hashable {}

    #if DEBUG
    @State private var codeText = ""
    @State private var choosingReport = false
    @State private var reportIsUseless = false
    @State private var replayer: Replayer?
    @FocusState private var codeFocused: Bool
    private var code: RoundCode? { RoundCode(codeText) }
    private var codeIsInvalid: Bool {
        code == nil && !codeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    #else
    private let code: RoundCode? = nil
    private let codeIsInvalid = false
    #endif

    private static let optionsID = "options"
    private static let codeID = "code"
    private static let lastID = "last"

    /// Part of the options is still below the visible part.
    @State private var moreBelow = false

    private var setup: GameSetup {
        GameSetup(opponents: opponents, minOpen: minOpen, endScore: endScore,
                  difficulty: Difficulty(rawValue: difficulty) ?? .standard, jokerToHand: jokerToHand,
                  exactSetSwap: exactSetSwap, freeSingleDiscard: freeSingleDiscard,
                  layOffNextTurn: layOffNextTurn, hints: hints, code: code)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                Form {
                    Section {
                        Text(L.setupIntro)
                        NavigationLink {
                            RulesList(minOpen: minOpen, jokerToHand: jokerToHand, exactSetSwap: exactSetSwap,
                                      freeSingleDiscard: freeSingleDiscard, layOffNextTurn: layOffNextTurn)
                        } label: {
                            Label(L.howToPlay, systemImage: "questionmark.circle")
                        }
                        NavigationLink(value: LessonListPage()) {
                            Label(L.lessonsTitle, systemImage: "graduationcap")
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
                        .id(Self.optionsID)
                    }
                    #if DEBUG
                    codeSection
                    replaySection
                    #endif
                }
                .modifier(MoreBelowReader(moreBelow: $moreBelow))
                // Over the options and not part of the bar, so that showing it does not move them.
                .overlay(alignment: .bottom) { if moreBelow { moreButton(proxy) } }
                .safeAreaInset(edge: .bottom, spacing: 0) { startButton }
                #if DEBUG
                .task(id: codeFocused) {
                    // Scroll to the code, so that it and the message about it are not hidden behind the keyboard.
                    guard codeFocused, (try? await Task.sleep(for: .seconds(0.5))) != nil else { return }
                    withAnimation { proxy.scrollTo(Self.codeID, anchor: .center) }
                }
                #endif
            }
            .navigationTitle(L.newGame)
            .navigationDestination(for: LessonListPage.self) { _ in LessonList { lesson = $0 } }
        }
        .fullScreenCover(item: $lesson) { start in
            // New game: back to the options here. All games: this screen closes too.
            LessonFlow(lesson: start, onNewGame: {
                path = []
                lesson = nil
            }, onClose: {
                lesson = nil
                dismiss()
            })
        }
        .modifier(SetupSize(offersOnline: onOnline != nil))
    }

    /// Stays in view below the options, also while scrolling.
    private var startButton: some View {
        Button { onStart(setup) } label: {
            Text(L.start).font(.headline).foregroundStyle(.black)
                .frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(codeIsInvalid)
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(Color(.systemGroupedBackground))
    }

    /// Shows that there is more below, and goes there.
    private func moreButton(_ proxy: ScrollViewProxy) -> some View {
        Button {
            #if DEBUG
            let last = Self.lastID
            #else
            let last = Self.optionsID
            #endif
            withAnimation { proxy.scrollTo(last, anchor: .bottom) }
        } label: {
            Label(L.moreOptions, systemImage: "chevron.down")
                .font(.footnote.bold())
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(.thinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(.top, 34)
        .frame(maxWidth: .infinity)
        .background {
            LinearGradient(colors: [Color(.systemGroupedBackground).opacity(0), Color(.systemGroupedBackground)],
                           startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
        }
        // VoiceOver scrolls through the options by itself.
        .accessibilityHidden(true)
        .transition(.opacity)
    }

    #if DEBUG
    /// The code of an earlier round, to play with the same shuffled cards.
    private var codeSection: some View {
        Section {
            TextField(L.codePlaceholder, text: $codeText)
                .focused($codeFocused)
                .font(.body.monospaced())
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .accessibilityLabel(L.codeSection)
                .id(Self.codeID)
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

    /// Replay the game of a report.
    private var replaySection: some View {
        Section {
            Button { choosingReport = true } label: { Label(L.replayReport, systemImage: "play.rectangle") }
                .id(Self.lastID)
                .fileImporter(isPresented: $choosingReport, allowedContentTypes: [.plainText]) { result in
                    guard case .success(let url) = result else { return }
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let text = (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) } ?? ""
                    replayer = ReplayScript(report: text).flatMap(Replayer.init)
                    reportIsUseless = replayer == nil
                }
                .fullScreenCover(item: $replayer) { ReplayView(replayer: $0) }
        } footer: {
            Text(reportIsUseless ? L.replayNothing : L.replayFooter)
                .foregroundStyle(reportIsUseless ? .red : .secondary)
        }
    }
    #endif
}

/// Opens New game at its full height; on the iPad as a panel that fits the options.
private struct SetupSize: ViewModifier {
    let offersOnline: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content
                .frame(idealWidth: 640, idealHeight: offersOnline ? 710 : 590)
                .presentationDetents([.large])
                .presentationSizing(.page.fitted(horizontal: true, vertical: true))
        } else {
            content.presentationDetents([.large])
        }
    }
}

/// Keeps track of whether a list has more below its visible part. Before iOS 18 that is unknown, so false.
private struct MoreBelowReader: ViewModifier {
    @Binding var moreBelow: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollGeometryChange(for: Bool.self) {
                let visibleBottom = $0.contentOffset.y + $0.containerSize.height - $0.contentInsets.bottom
                // The last bit is only the margin below the last section.
                return visibleBottom < $0.contentSize.height - 20
            } action: { _, more in
                withAnimation { moreBelow = more }
            }
        } else {
            content
        }
    }
}

struct RoundResultView: View {
    let result: RoundResult
    var onContinue: () -> Void
    /// Only at the end of the game: back to the overview of games.
    var onShowGames: (() -> Void)? = nil
    /// Online there is no New game button after the game; you go back to the overview instead.
    var isOnline = false

    private var headline: String {
        guard let name = result.winnerName else { return result.stuck == true ? L.stuck : L.outOfCards }
        return L.winsRound(name, human: result.humanWon)
    }

    private var championLine: String {
        L.winsGame(result.champions, humanAlone: result.humanSoleChampion)
    }

    var body: some View {
        if result.humanWonGame {
            wonGame
        } else {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.feltDark)
                .foregroundStyle(.white)
                .presentationDetents([.medium, .large])
        }
    }

    /// Fills the whole screen, for a cover with a clear background: the table stays visible behind the fireworks.
    /// The fireworks are over the panel but behind its text, so that the result stays readable and the buttons work.
    private var wonGame: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            // Only the shape of the panel; the text itself comes on top of the fireworks.
            panel.hidden()
                .background(Color.feltDark, in: RoundedRectangle(cornerRadius: 28))
                .padding(16)
                .accessibilityHidden(true)
            FireworksView().ignoresSafeArea()
            panel.padding(16)
        }
        .foregroundStyle(.white)
        .presentationBackground(.clear)
    }

    /// Scrolls only if the text is too large for the screen.
    private var panel: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(maxWidth: 520)
    }

    private var content: some View {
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
    }
}

struct LogView: View {
    let entries: [String]
    let codes: [(round: Int, code: RoundCode)]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            HistoryList(entries: entries, codes: codes)
                .toolbar { Button(L.done) { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The history of a game, both during the game and afterwards. Debug builds also show the code of each round
/// at the top, to play it again; online there are no codes.
struct HistoryList: View {
    let entries: [String]
    let codes: [(round: Int, code: RoundCode)]

    var body: some View {
        List {
            #if DEBUG
            if !codes.isEmpty {
                Section(L.codeSection) {
                    ForEach(codes, id: \.round) { RoundCodeLabel(code: $0.code.text, round: $0.round) }
                }
            }
            #endif
            Section {
                ForEach(Array(entries.enumerated()), id: \.offset) { Text($0.element) }
            }
        }
        .navigationTitle(L.history)
    }
}

/// Choosing which card the joker represents: every possibility is shown as a complete meld,
/// with the joker as the card it would then be (purple border).
struct JokerChoiceView: View {
    let choice: JokerChoice
    var cardWidth: CGFloat = 46
    /// The explanation in a lesson.
    var note: String? = nil
    var onChoose: (MeldInfo) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let note { Text(note).frame(maxWidth: .infinity, alignment: .leading) }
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

/// One possibility in the joker choice: the meld as it would lie, and the points.
struct JokerOptionRow: View {
    let info: MeldInfo
    var cardWidth: CGFloat = 46

    var body: some View {
        HStack(spacing: 12) {
            // Long runs overlap, so that they fit on the screen.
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
    /// In the middle of a game: there is then also a link to the game rules.
    var gameInProgress = false
    /// The game on the table, for Report a problem.
    var game: Game?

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

                ReportProblemSection(game: game)
            }
            .navigationTitle(L.settings)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L.done) { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}
