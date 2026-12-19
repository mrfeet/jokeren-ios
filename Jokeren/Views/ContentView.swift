import SwiftUI

struct ContentView: View {
    @State private var game = Game()
    @State private var showSetup = true
    @State private var showRules = false
    @State private var showLog = false
    @State private var showOptions = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    /// Huidige taal; als die verandert, wordt de hele tafel opnieuw opgebouwd in de nieuwe taal.
    @State private var language = Language.current
    @AppStorage(DisplaySize.settingKey) private var displaySizeRaw = DisplaySize.standard.rawValue
    @Environment(\.dynamicTypeSize) private var systemTypeSize

    private var displaySize: DisplaySize { DisplaySize.from(displaySizeRaw) }
    private var cardWidth: CGFloat { (sizeClass == .regular ? 66 : 46) * displaySize.cardScale }

    var body: some View {
        VStack(spacing: 8) {
            header
            if game.started {
                opponents
                HStack(alignment: .top, spacing: 12) {
                    piles
                    ScrollView {
                        tableMelds.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(maxHeight: .infinity)
                playerArea
            } else {
                Spacer()
                Button(L.newGame) { showSetup = true }.buttonStyle(PillButton(primary: true))
                Spacer()
            }
        }
        .id(language)
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        .onChange(of: scenePhase) { _, phase in
            // Terug uit de Instellingen-app: misschien is de taal gewijzigd.
            guard phase == .active, Language.reload() else { return }
            language = Language.current
            game.refreshMessage()
        }
        .background(
            LinearGradient(colors: [.felt, .feltDark], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
        .foregroundStyle(.white)
        .sheet(isPresented: $showSetup) {
            SetupView { setup in
                game.newGame(opponents: setup.opponents, minOpen: setup.minOpen,
                             endScore: setup.endScore, difficulty: setup.difficulty,
                             jokerToHand: setup.jokerToHand, exactSetSwap: setup.exactSetSwap)
                showSetup = false
            }
            .interactiveDismissDisabled(!game.started)
        }
        .sheet(item: $game.roundResult) { result in
            RoundResultView(result: result) {
                if result.gameOver {
                    game.roundResult = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showSetup = true }
                } else {
                    game.newRound()
                }
            }
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: $showRules) { RulesView(minOpen: game.minOpen, jokerToHand: game.jokerToHand,
                                                    exactSetSwap: game.exactSetSwap) }
        .sheet(isPresented: $showLog) { LogView(entries: game.log) }
        .sheet(isPresented: $showOptions) { GameOptionsView(gameInProgress: game.started) }
        .confirmationDialog(
            L.chooseJokersTitle(game.jokerChoice?.options.first?.jokerMeanings.count ?? 1),
            isPresented: Binding(get: { game.jokerChoice != nil },
                                 set: { if !$0 { game.jokerChoice = nil } }),
            titleVisibility: .visible,
            presenting: game.jokerChoice
        ) { choice in
            ForEach(choice.options.indices, id: \.self) { i in
                let info = choice.options[i]
                Button(L.jokerOption(info.jokerMeanings.map(\.name), value: info.value)) {
                    game.resolveJokerChoice(choice, with: info)
                }
            }
            Button(L.cancel, role: .cancel) {}
        }
        .dynamicTypeSize(displaySize.typeSize(system: systemTypeSize))
    }

    // MARK: - Onderdelen

    private var header: some View {
        HStack(spacing: 4) {
            Text(L.appTitle)
                .font(.system(size: 30 * displaySize.cardScale, weight: .bold, design: .serif))
                .foregroundStyle(Color.gold)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .layoutPriority(1)
            if game.started {
                Text(L.roundLabel(game.round)).font(.caption).opacity(0.8).padding(.leading, 6)
                    .lineLimit(1)
                    .fixedSize()
            }
            Spacer()
            iconButton("list.bullet", label: L.history) { showLog = true }
            iconButton("questionmark.circle", label: L.rulesTitle) { showRules = true }
            iconButton("gearshape", label: L.ruleSet) { showOptions = true }
            iconButton("arrow.counterclockwise", label: L.newGame) { showSetup = true }
        }
    }

    private func iconButton(_ name: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.title3).frame(width: 44, height: 44)
        }
        .accessibilityLabel(label)
    }

    private var opponents: some View {
        HStack(spacing: 8) {
            ForEach(game.players.dropFirst()) { player in
                let active = game.current == player.id && game.phase != .roundOver
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(player.name).bold()
                        if player.opened { OpenedBadge() }
                    }
                    Text(L.cardsAndPenalty(player.hand.count, player.score))
                        .font(.caption2)
                        .opacity(0.85)
                    HStack(spacing: -11 * displaySize.cardScale) {
                        ForEach(0..<min(player.hand.count, 13), id: \.self) { _ in CardBack(width: 16 * displaySize.cardScale) }
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? Color.gold : .clear, lineWidth: 2))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var piles: some View {
        let canDraw = game.isMyTurn && game.phase == .draw
        let radius = cardWidth * 0.13
        // Bij grotere kaarten op een smalle telefoon passen de stapels niet meer onder elkaar.
        let layout = sizeClass != .regular && displaySize != .normal
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 10))
            : AnyLayout(VStackLayout(spacing: 10))
        return layout {
            Button { game.humanDraw(fromDiscard: false) } label: {
                VStack(spacing: 2) {
                    CardBack(width: cardWidth)
                        .overlay(Text("\(game.stock.count)").font(.headline).foregroundStyle(.white).shadow(radius: 2))
                        .overlay(RoundedRectangle(cornerRadius: radius).stroke(canDraw ? Color.gold : .clear, lineWidth: 3).padding(-3))
                    Text(L.stock).font(.caption2)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L.stockAccessibility(game.stock.count))

            Button { game.humanDraw(fromDiscard: true) } label: {
                VStack(spacing: 2) {
                    Group {
                        if let top = game.discard.last {
                            CardView(card: top, width: cardWidth)
                        } else {
                            RoundedRectangle(cornerRadius: radius)
                                .stroke(Color.white.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                                .frame(width: cardWidth, height: cardWidth * 1.42)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: radius)
                        .stroke(canDraw && !game.discard.isEmpty ? Color.gold : .clear, lineWidth: 3).padding(-3))
                    Text(L.discardPile).font(.caption2)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L.discardPile + (game.discard.last.map { ", \($0.name)" } ?? ""))
        }
    }

    private var tableMelds: some View {
        Group {
            if game.melds.isEmpty {
                Text(L.noMeldsYet)
                    .font(.callout)
                    .opacity(0.7)
                    .padding(.top, 20)
            } else {
                let target = game.canPlay && game.me.opened && !game.selected.isEmpty
                FlowLayout(spacing: 8) {
                    ForEach(game.melds) { meld in
                        MeldView(
                            title: L.meldTitle(meld.owner, meld.info.type),
                            info: meld.info,
                            cardWidth: cardWidth * 0.82,
                            highlight: target,
                            swapHighlight: target && game.selected.count == 1,
                            onTapMeld: { game.tapMeld(meld.id, slot: nil) },
                            onTapJoker: { slot in game.tapMeld(meld.id, slot: slot) }
                        )
                    }
                }
            }
        }
    }

    private var infoText: String {
        var parts: [String] = []
        if game.me.opened { parts.append(L.openedInfo) }
        parts.append(L.penaltyPoints(game.me.score))
        if let info = game.selectionInfo {
            parts.append(L.selectionInfo(info.type, info.value))
        }
        return parts.joined(separator: " · ")
    }

    private var playerArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L.you).bold()
                Spacer()
                Text(infoText).font(.caption)
            }
            Text(game.message)
                .font(.callout.weight(.medium))
                .foregroundStyle(game.warning ? Color(red: 1, green: 0.7, blue: 0.66) : Color.gold)
                .frame(minHeight: 20, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)

            if !game.staged.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        // Itereer over de combinaties zelf, niet over indexen: als de lijst leegloopt
                        // (uitkomen of terugnemen) mag SwiftUI geen verouderde index meer gebruiken.
                        ForEach(game.stagedInfo, id: \.layout.first?.card.id) { info in
                            MeldView(title: L.stagedTitle(info.value), info: info, cardWidth: cardWidth * 0.7)
                        }
                        Text(L.stagedTotal(game.stagedTotal, game.minOpen)).bold()
                    }
                }
            }

            FlowLayout(spacing: 5) {
                ForEach(game.me.hand) { card in
                    handCard(card)
                }
            }
            .padding(.top, 8)
            .animation(.easeOut(duration: 0.12), value: game.selected)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button(L.layMeld) { game.humanMeld() }
                        .buttonStyle(PillButton())
                        .disabled(!game.canPlay || game.selected.count < 3)
                    if !game.me.opened {
                        Button(L.goDown) { game.humanOpen() }
                            .buttonStyle(PillButton(primary: true))
                            .disabled(!game.canPlay || game.stagedTotal < game.minOpen)
                    }
                    if !game.staged.isEmpty {
                        Button(L.takeBack) { game.unstage() }.buttonStyle(PillButton())
                    }
                    Button(L.discard) { game.humanDiscard() }
                        .buttonStyle(PillButton(primary: true))
                        .disabled(!game.canPlay || game.selected.count != 1)
                    if game.canPlay && game.tookCardPending {
                        Button(L.putDiscardBack) { game.undoTake() }.buttonStyle(PillButton())
                    }
                    if game.canPlay && game.swappedJokerPending {
                        Button(L.undoSwap) { game.undoSwaps() }.buttonStyle(PillButton())
                    }
                    Menu {
                        Button(L.bySuit) { game.sortHand(bySuit: true) }
                        Button(L.byRank) { game.sortHand(bySuit: false) }
                    } label: {
                        Label(L.sort, systemImage: "arrow.up.arrow.down")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(Color.cardFace, in: Capsule())
                            .foregroundStyle(.black)
                    }
                }
            }
        }
        .padding(10)
        .background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(game.isMyTurn ? Color.gold : .clear, lineWidth: 2))
    }

    private func handCard(_ card: Card) -> some View {
        let isSelected = game.selected.contains(card.id)
        let isTaken = card.id == game.tookID
        let isNew = card.id == game.newID && game.isMyTurn
        let color: Color = isSelected ? .gold : (isTaken || isNew) ? .cyan : .clear
        return CardView(card: card, width: cardWidth)
            .overlay(
                RoundedRectangle(cornerRadius: cardWidth * 0.13)
                    .strokeBorder(color, style: StrokeStyle(lineWidth: 3, dash: isTaken && !isSelected ? [5, 3] : []))
            )
            .offset(y: isSelected ? -8 : 0)
            .onTapGesture { game.toggle(card) }
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

#Preview {
    ContentView()
}
