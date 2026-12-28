import SwiftUI

/// The start of the app: the overview of games, with the game table of the chosen game behind it.
struct RootView: View {
    @State private var store: GameStore
    /// The game that is open (empty = the overview).
    @State private var path: [UUID] = []
    @State private var showSetup = false
    @State private var showSettings = false
    /// The lessons, offered the first time the app opens.
    @State private var showLessons = false
    @AppStorage(LessonFlow.offeredKey) private var lessonsOffered = false
    /// Online play through Game Center.
    @State private var online: OnlineSession
    /// A finished game whose final score you are viewing.
    @State private var finishedGame: GameSummary?
    @State private var language = Language.current
    @Environment(\.scenePhase) private var scenePhase

    init(store: GameStore? = nil) {
        let store = store ?? GameStore()
        let achievements = AchievementTracker()
        store.achievements = achievements
        _store = State(initialValue: store)
        _online = State(initialValue: OnlineSession(achievements: achievements))
    }

    var body: some View {
        NavigationStack(path: $path) {
            GamesListView(store: store, online: online, onOpen: open, onNewGame: { showSetup = true },
                          onSettings: { showSettings = true })
                .id(language)
                .navigationDestination(for: UUID.self) { id in
                    if let table = online.table, table.game.id == id {
                        ContentView(game: table.game, language: language, online: online,
                                    onNewGame: startGame, onShowGames: { path = [] })
                            .toolbar(.hidden, for: .navigationBar)
                    } else if let game = store.game(id) {
                        ContentView(game: game, language: language,
                                    onNewGame: startGame,
                                    onShowGames: { path = [] })
                            .toolbar(.hidden, for: .navigationBar)
                    }
                }
        }
        .environment(\.locale, language.locale)
        .sheet(isPresented: $showSetup) {
            SetupView(onStart: startGame, onOnline: {
                showSetup = false
                // Only open once the other screen is closed.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { online.isShowingSetup = true }
            })
        }
        .sheet(isPresented: $online.isShowingSetup) { OnlineSetupView(session: online) }
        .onChange(of: online.table?.status, initial: true) { old, new in
            // The game starts (or you are back): go to the table.
            guard new == .playing, old != .playing, let table = online.table else { return }
            online.isShowingSetup = false
            if path.last != table.game.id { path = [table.game.id] }
        }
        .onChange(of: online.table?.game.id) { _, id in
            // The table is gone or replaced: do not stay at an old table.
            if let last = path.last, last != id, store.game(last) == nil { path = [] }
        }
        .task {
            // The unit tests run inside this app; they do not need Game Center.
            guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
            #if DEBUG
            if OnlineDemo.startIfAsked(in: online) { return }
            #endif
            // Whoever already has games knows the app. Game Center waits, so that its login does not cover the welcome.
            if !lessonsOffered, store.games.isEmpty {
                showLessons = true
            } else {
                online.gameCenter.start()
            }
        }
        .sheet(isPresented: $showSettings) { AppSettingsView() }
        .fullScreenCover(isPresented: $showLessons, onDismiss: { online.gameCenter.start() }) {
            LessonFlow(onNewGame: {
                showLessons = false
                // Only open once the other screen is closed.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showSetup = true }
            }, onClose: { showLessons = false })
        }
        .sheet(item: $finishedGame) { summary in
            let game = store.game(summary.id)
            FinishedGameView(summary: summary, log: game?.log ?? [], codes: game?.codesByRound ?? [], game: game) {
                finishedGame = nil
                store.delete(summary.id)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { store.saveAll() }
            // Back from the Settings app: the language may have changed.
            guard phase == .active, Language.reload() else { return }
            language = Language.current
            for game in store.games.values { game.refreshMessage() }
            online.table?.refreshTexts()
        }
    }

    private func open(_ summary: GameSummary) {
        if summary.kind == .online {
            path = [summary.id]
        } else if summary.status.isFinished {
            finishedGame = summary
        } else {
            path = [summary.id]
        }
    }

    /// Starts a new game and switches straight to it. The other games stay in the overview.
    private func startGame(_ setup: GameSetup) {
        let game = store.newComputerGame(setup)
        showSetup = false
        path = [game.id]
    }
}

/// The list of running and finished games.
struct GamesListView: View {
    let store: GameStore
    var online: OnlineSession?
    var onOpen: (GameSummary) -> Void
    var onNewGame: () -> Void
    var onSettings: () -> Void = {}

    var body: some View {
        List {
            Section {
                Button(action: onNewGame) {
                    Label(L.newGame, systemImage: "plus")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PillButton(primary: true))
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                if let online {
                    Button { online.isShowingSetup = true } label: {
                        Label(L.playOnline, systemImage: "globe")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PillButton())
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 6, trailing: 0))
                }
            } footer: {
                if store.games.isEmpty, online?.table?.game.started != true {
                    Text(L.noGamesYet).foregroundStyle(.white.opacity(0.75))
                }
            }

            if let table = online?.table, table.game.started {
                Section(L.onlineTable) {
                    let summary = table.game.summary(.online)
                    Button { onOpen(summary) } label: { GameRow(summary: summary) }
                        .listRowBackground(Color.black.opacity(0.22))
                        .swipeActions { Button(L.leaveTable, role: .destructive) { online?.leave() } }
                }
            }
            if !store.running.isEmpty {
                Section(L.runningGames) { rows(store.running) }
            }
            if !store.finishedGames.isEmpty {
                Section(L.finishedGames) { rows(store.finishedGames) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(
            LinearGradient(colors: [.felt, .feltDark], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
        .foregroundStyle(.white)
        .navigationTitle(L.appTitle)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: onSettings) { Image(systemName: "gearshape") }
                    .accessibilityLabel(L.settings)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onNewGame) { Image(systemName: "plus") }
                    .accessibilityLabel(L.newGame)
            }
        }
    }

    private func rows(_ summaries: [GameSummary]) -> some View {
        ForEach(summaries) { summary in
            Button { onOpen(summary) } label: { GameRow(summary: summary) }
                .listRowBackground(Color.black.opacity(0.22))
                .swipeActions {
                    Button(L.delete, role: .destructive) { store.delete(summary.id) }
                }
        }
    }
}

/// One game in the overview.
struct GameRow: View {
    let summary: GameSummary

    private var statusText: String {
        switch summary.status {
        case .yourTurn: return L.yourTurn
        case .waiting(let name): return L.waitingFor(name)
        case .finished(let won): return won ? L.youWon : L.youLost
        }
    }

    private var statusColor: Color {
        switch summary.status {
        case .yourTurn: return .gold
        case .waiting: return .white.opacity(0.7)
        case .finished(let won): return won ? .gold : .white.opacity(0.7)
        }
    }

    private var icon: String {
        switch summary.kind {
        case .computer: return "desktopcomputer"
        case .online: return "globe"
        }
    }

    private var details: String {
        let round = L.roundLabel(summary.round)
        var parts = [round.prefix(1).uppercased() + round.dropFirst()]
        if let level = summary.difficulty { parts.append(L.difficultyName(level)) }
        parts.append(L.startedOn(summary.createdAt.formatted(
            .dateTime.day().month(.abbreviated).locale(Language.current.locale))))
        return parts.joined(separator: " · ")
    }

    private var scores: String {
        summary.scores.map { "\($0.name) \($0.score)" }.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(statusColor)
                .frame(width: 30)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(L.against(summary.opponents)).font(.headline)
                    Spacer(minLength: 6)
                    Text(summary.updatedAt, format: .dateTime.day().month(.abbreviated).hour().minute())
                        .font(.caption2)
                        .opacity(0.7)
                }
                Text(statusText).font(.subheadline.weight(.semibold)).foregroundStyle(statusColor)
                Text(details).font(.caption).opacity(0.8)
                Text(scores).font(.caption).opacity(0.8)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The final score of a finished game. It cannot be played further.
struct FinishedGameView: View {
    let summary: GameSummary
    let log: [String]
    let codes: [(round: Int, code: RoundCode)]
    /// The game itself, for Report a problem.
    var game: Game?
    var onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(L.winsGame(summary.champions,
                                    humanAlone: summary.champions == [L.you]))
                        .font(.title3.bold())
                        .foregroundStyle(Color.gold)
                    Text(summary.updatedAt, format: .dateTime.day().month().year().hour().minute())
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section {
                    ForEach(summary.scores.sorted { $0.score < $1.score }) { row in
                        HStack {
                            Text(row.name)
                            Spacer()
                            Text("\(row.score)").monospacedDigit()
                        }
                    }
                } header: {
                    Text("\(L.finalStandings) · \(L.penaltyPointsHeader)")
                } footer: {
                    Text(L.finishedGameFooter)
                }
                if !log.isEmpty {
                    Section {
                        NavigationLink(L.history) {
                            HistoryList(entries: log, codes: codes)
                        }
                    }
                }
                ReportProblemSection(game: game)
                Section {
                    Button(L.delete, role: .destructive, action: onDelete)
                }
            }
            .navigationTitle(L.against(summary.opponents))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L.done) { dismiss() } }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview {
    RootView(store: GameStore(folder: nil))
}
