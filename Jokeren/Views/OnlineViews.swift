import SwiftUI

/// Sleutels in UserDefaults voor online spelen.
enum OnlineKey {
    static let server = "onlineServer"
    static let name = "onlineName"
    static let defaultServer = "ws://localhost:8080"
}

/// Online spelen: naam en server invullen, een tafel maken of meedoen met een code,
/// en daarna wachten in de lobby tot het spel begint.
struct OnlineSetupView: View {
    /// Het spel is begonnen: ContentView toont nu deze tafel.
    var onStarted: (OnlineGame) -> Void

    @AppStorage(OnlineKey.server) private var server = OnlineKey.defaultServer
    @AppStorage(OnlineKey.name) private var name = ""
    @AppStorage(OptionKey.difficulty) private var difficulty = Difficulty.standard.rawValue
    @State private var joinCode = ""
    @State private var online: OnlineGame?
    @State private var error: String?
    @State private var saved = SavedOnlineSeat.load()

    var body: some View {
        Group {
            if let online, online.code != nil {
                OnlineLobbyView(online: online, onLeave: { self.online = nil; saved = nil })
                    .onChange(of: online.game.started, initial: true) { _, started in
                        if started { onStarted(online) }
                    }
            } else {
                form
            }
        }
        .navigationTitle(L.playOnline)
    }

    private var form: some View {
        Form {
            Section {
                Text(L.playOnlineFooter)
            }
            if let saved {
                Section {
                    Button {
                        begin(server: saved.server, name: saved.name) { $0.resume(saved) }
                    } label: {
                        Label(L.rejoinTable(saved.code), systemImage: "arrow.uturn.backward.circle")
                    }
                }
            }
            Section {
                TextField(L.yourName, text: $name)
                    .textContentType(.nickname)
                    .autocorrectionDisabled()
            } header: {
                Text(L.yourName)
            }
            Section {
                Button {
                    begin(server: server, name: name) { $0.create(options: GameSetup.load()) }
                } label: {
                    Label(L.createTable, systemImage: "plus.circle")
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            } footer: {
                Text(L.createTableFooter)
            }
            Section(L.joinTable) {
                TextField(L.tableCode, text: $joinCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .onChange(of: joinCode) { _, new in joinCode = String(new.uppercased().prefix(4)) }
                Button {
                    begin(server: server, name: name) { $0.join(code: joinCode) }
                } label: {
                    Label(L.joinTable, systemImage: "person.badge.plus")
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || joinCode.count != 4)
            }
            if let message = error ?? online?.lobbyError ?? failure {
                Section {
                    Text(message).foregroundStyle(.red)
                }
            }
            if online != nil && online?.code == nil && failure == nil && online?.lobbyError == nil {
                Section { ProgressView(L.connecting) }
            }
            Section {
                TextField(OnlineKey.defaultServer, text: $server)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text(L.serverAddress)
            } footer: {
                Text(L.serverFooter)
            }
        }
    }

    private var failure: String? {
        if case .failed(let text) = online?.connection { return L.cannotConnect(text) }
        return nil
    }

    private func begin(server: String, name: String, _ action: (OnlineGame) -> Void) {
        error = nil
        do {
            let game = try OnlineGame(server: server, name: name.trimmingCharacters(in: .whitespaces))
            online = game
            action(game)
        } catch {
            self.error = L.cannotConnect(server)
        }
    }
}

/// De lobby: de code van de tafel, wie er zit, en (voor wie de tafel maakte) computers erbij en Start.
struct OnlineLobbyView: View {
    let online: OnlineGame
    var onLeave: () -> Void
    @AppStorage(OptionKey.difficulty) private var difficulty = Difficulty.standard.rawValue
    @State private var bots = 0

    private var players: [Wire.PlayerView] { online.lobbyPlayers }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    Text(online.code ?? "")
                        .font(.system(size: 44, weight: .heavy, design: .monospaced))
                        .kerning(8)
                        .textSelection(.enabled)
                    Text(L.shareCodeHint).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            } header: {
                Text(L.table)
            }
            Section(L.playersAtTable) {
                ForEach(players, id: \.seat) { p in
                    HStack {
                        Image(systemName: p.status == .bot ? "cpu" : p.status == .human ? "person.fill" : "wifi.slash")
                        Text(p.seat == online.seat ? "\(p.name) (\(L.you.lowercased()))" : p.name)
                        Spacer()
                        if p.seat == online.state?.host { Text(L.hostBadge).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            if online.isHost {
                Section {
                    Stepper("\(L.addComputers): \(bots)", value: $bots, in: 0...max(0, 4 - players.count))
                    if bots > 0 {
                        Picker(L.difficulty, selection: $difficulty) {
                            ForEach(Difficulty.allCases) { Text(L.difficultyName($0)).tag($0.rawValue) }
                        }
                    }
                } footer: {
                    if players.count + bots < 2 { Text(L.needTwoPlayers) }
                }
                Section {
                    Button {
                        online.start(bots: bots, difficulty: Difficulty(rawValue: difficulty) ?? .standard)
                    } label: {
                        Text(L.start).bold().frame(maxWidth: .infinity)
                    }
                    .disabled(players.count + bots < 2)
                }
            } else {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(L.waitingForHost(online.hostName))
                    }
                }
            }
            if let error = online.lobbyError {
                Section { Text(error).foregroundStyle(.red) }
            }
            Section {
                Button(L.leaveTable, role: .destructive) {
                    online.leave()
                    onLeave()
                }
            }
        }
        .onAppear { bots = max(0, 2 - players.count) }
    }
}

/// Een balk bovenaan de tafel: kort bericht als iemand wegvalt of terugkomt, of als je eigen verbinding weg is.
struct OnlineBanner: View {
    let online: OnlineGame

    var body: some View {
        VStack(spacing: 6) {
            if online.connection == .reconnecting || online.connection == .connecting {
                banner(L.reconnecting, icon: "wifi.exclamationmark", color: .red)
            } else if case .failed(let text) = online.connection {
                banner(text, icon: "wifi.slash", color: .red)
            }
            if let notice = online.notice {
                banner(notice, icon: "cpu", color: .orange)
            }
        }
        .animation(.easeInOut, value: online.notice)
        .animation(.easeInOut, value: online.connection)
    }

    private func banner(_ text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.callout.weight(.semibold))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(color.opacity(0.92), in: Capsule())
            .foregroundStyle(.white)
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityAddTraits(.isStaticText)
    }
}

/// Bij een tegenstander: wie er speelt als het niet de speler zelf is.
struct SeatStatusLabel: View {
    let player: Player

    var body: some View {
        switch player.onlineStatus {
        case .computer:
            tag(L.computerPlaysFor(player.name), icon: "cpu", color: .orange)
        case .away:
            tag(L.awayBadge, icon: "wifi.slash", color: .red)
        case .bot:
            tag(L.computerBadge, icon: "cpu", color: .white.opacity(0.25))
        default:
            EmptyView()
        }
    }

    private func tag(_ text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon)
            .labelStyle(TightLabelStyle())
            .font(.caption2.bold())
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color, in: RoundedRectangle(cornerRadius: 5))
            .foregroundStyle(.white)
    }
}

/// De code van de tafel in de spelbalk; het icoon alleen als de verbinding weg is.
struct OnlineCodeLabelStyle: LabelStyle {
    var showIcon: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            if showIcon { configuration.icon }
            configuration.title
        }
    }
}

/// Icoon en tekst dicht bij elkaar, zodat een lange tekst in een smal vak past.
struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}
