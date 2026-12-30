import SwiftUI

/// Play online: sign in to Game Center, find players, and then wait in the lobby until the game starts.
struct OnlineSetupView: View {
    let session: OnlineSession
    @Environment(\.dismiss) private var dismiss

    private var gameCenter: GameCenter { session.gameCenter }
    /// The table whose game has not started yet.
    private var lobby: OnlineTable? {
        guard let table = session.table, !table.game.started else { return nil }
        return table
    }

    var body: some View {
        NavigationStack {
            Form {
                if let lobby {
                    OnlineLobby(table: lobby, onLeave: session.leave)
                } else {
                    Section { Text(L.playOnlineFooter) }
                    access
                }
                if let problem = gameCenter.problem {
                    Section { Text(problem).font(.footnote).foregroundStyle(.red) }
                }
            }
            .navigationTitle(L.playOnline)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L.done) { dismiss() } }
        }
    }

    @ViewBuilder private var access: some View {
        switch gameCenter.access {
        case .checking:
            Section { ProgressView(L.gameCenterChecking) }
        case .notInBuild:
            explanation(L.notInBuildTitle, L.notInBuild, icon: "hammer")
        case .restricted:
            explanation(L.restrictedTitle, L.restricted, icon: "lock")
        case .signedOut:
            explanation(L.notSignedInTitle, L.notSignedIn, icon: "person.crop.circle.badge.exclamationmark")
            if gameCenter.canShowLogin {
                Section { Button(L.signIn) { gameCenter.showLogin() } }
            }
        case .ready:
            if gameCenter.isBusy {
                Section {
                    ProgressView(session.table == nil && session.saved != nil ? L.searchingTable : L.connecting)
                    Button(L.cancel, role: .cancel) { gameCenter.cancelSearch() }
                }
            } else {
                if session.saved != nil, session.table?.status != .playing {
                    Section {
                        Button { session.rejoin() } label: {
                            Label(L.backToTable, systemImage: "arrow.uturn.backward.circle")
                        }
                    } footer: {
                        Text(L.backToTableFooter)
                    }
                }
                Section {
                    Button { gameCenter.findPlayers() } label: {
                        Label(L.findPlayers, systemImage: "person.2.badge.plus")
                    }
                } footer: {
                    Text(L.findPlayersFooter)
                }
            }
        }
    }

    private func explanation(_ title: String, _ text: String, icon: String) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Label(title, systemImage: icon).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }
}

/// The lobby: who is there and which rules apply. The host chooses the rules, adds computers and starts.
private struct OnlineLobby: View {
    let table: OnlineTable
    var onLeave: () -> Void
    @AppStorage(OptionKey.minOpen) private var minOpen = 30
    @AppStorage(OptionKey.endScore) private var endScore = 100
    @AppStorage(OptionKey.jokerToHand) private var jokerToHand = true
    @AppStorage(OptionKey.exactSetSwap) private var exactSetSwap = false
    @AppStorage(OptionKey.freeSingleDiscard) private var freeSingleDiscard = false
    @AppStorage(OptionKey.layOffNextTurn) private var layOffNextTurn = true
    @AppStorage(OptionKey.hints) private var hints = true
    @AppStorage(OptionKey.difficulty) private var difficulty = Difficulty.standard.rawValue
    @State private var bots = 0

    private var setup: GameSetup {
        GameSetup(minOpen: minOpen, endScore: endScore, difficulty: Difficulty(rawValue: difficulty) ?? .standard,
                  jokerToHand: jokerToHand, exactSetSwap: exactSetSwap,
                  freeSingleDiscard: freeSingleDiscard, layOffNextTurn: layOffNextTurn, hints: hints)
    }

    var body: some View {
        if case .failed(let text) = table.status {
            Section { Text(text).foregroundStyle(.red) }
        } else if table.status == .outdated {
            Section {
                Text(L.outdated).foregroundStyle(.red)
                if let url = AppStorePage.url {
                    Link(destination: url) { Label(L.openAppStore, systemImage: "arrow.down.app") }
                }
            }
        } else if case .othersOutdated(let names) = table.status {
            Section { Text(L.othersOutdated(names)).foregroundStyle(.red) }
        } else if let state = table.state {
            Section(L.playersAtTable) {
                ForEach(state.players, id: \.seat) { player in
                    HStack {
                        Image(systemName: "person.fill")
                        Text(player.seat == state.you ? "\(player.name) (\(L.you.lowercased()))" : player.name).lineLimit(1)
                        Spacer()
                        if player.seat == state.host {
                            Text(L.hostBadge).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if table.isHost {
                hostOptions(free: 4 - state.players.count)
            } else {
                Section(L.ruleSet) { Text(L.optionsSummary(state.options.setup)) }
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(L.waitingForHost(table.hostName))
                    }
                }
            }
        } else {
            Section { ProgressView(L.connecting) }
        }
        Section { Button(L.leaveTable, role: .destructive, action: onLeave) }
    }

    @ViewBuilder private func hostOptions(free: Int) -> some View {
        Section {
            if free > 0 {
                Stepper("\(L.addComputers): \(min(bots, free))", value: $bots, in: 0...free)
                if bots > 0 {
                    Picker(L.difficulty, selection: $difficulty) {
                        ForEach(Difficulty.allCases) { Text(L.difficultyName($0)).tag($0.rawValue) }
                    }
                }
            }
            NavigationLink {
                Form { GameOptionsForm() }.navigationTitle(L.ruleSet)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Label(L.ruleSet, systemImage: "gearshape")
                    Text(L.optionsSummary(setup)).font(.footnote).foregroundStyle(.secondary)
                }
            }
        } footer: {
            Text(L.hostRulesFooter)
        }
        .onChange(of: setup, initial: true) { _, new in table.updateLobby(new) }
        Section {
            Button { table.start(setup, bots: min(bots, free)) } label: {
                Text(L.start).bold().frame(maxWidth: .infinity)
            }
        }
    }
}

/// Messages on the online table: someone drops out or comes back, or there is no connection.
struct OnlineBanner: View {
    let session: OnlineSession
    let table: OnlineTable

    var body: some View {
        VStack(spacing: 6) {
            if table.status == .offline {
                banner(L.youAreOffline, icon: "wifi.slash", color: .red)
                if session.gameCenter.isBusy {
                    banner(L.searchingTable, icon: "magnifyingglass", color: .black)
                } else {
                    Button(L.backToTable) { session.rejoin() }.buttonStyle(PillButton(primary: true))
                }
            } else if table.status == .hostLost {
                banner(L.hostLost, icon: "wifi.exclamationmark", color: .red)
            } else if table.state?.paused == true {
                banner(L.hostPaused, icon: "pause.circle", color: .red)
            }
            if let notice = table.notice {
                banner(notice, icon: "person.wave.2", color: .orange)
            }
        }
        .animation(.easeInOut, value: table.notice)
        .animation(.easeInOut, value: table.status)
    }

    private func banner(_ text: String, icon: String, color: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.callout.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(color.opacity(0.92), in: RoundedRectangle(cornerRadius: 18))
            .foregroundStyle(.white)
            .transition(.opacity)
    }
}

/// Next to another player: who is playing if it is not that player.
struct SeatStatusLabel: View {
    let player: Player

    var body: some View {
        switch player.onlineStatus {
        case .computer: tag(L.computerPlaysFor(player.name), icon: "cpu", color: .orange)
        case .away: tag(L.awayBadge, icon: "wifi.slash", color: .red)
        case .bot: tag(L.computerBadge, icon: "cpu", color: .white.opacity(0.25))
        case .human, nil: EmptyView()
        }
    }

    private func tag(_ text: String, icon: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Image(systemName: icon)
            Text(text)
        }
        .font(.caption2.bold())
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(color, in: RoundedRectangle(cornerRadius: 5))
        .foregroundStyle(.white)
    }
}
