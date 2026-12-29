import SwiftUI

/// The game table of one game. Which game that is, is decided by the overview (`RootView`).
struct ContentView: View {
    @Bindable var game: Game
    /// The language of the app; when it changes, the table is rebuilt.
    var language = Language.current
    /// Online play: the table and the connection. Nil for a game against the computer.
    var online: OnlineSession?
    /// The lesson this table belongs to; it shows balloons with what to do.
    var lesson: Lesson?
    /// Start a new game; the app then switches straight to that game.
    var onNewGame: (GameSetup) -> Void = { _ in }
    /// In a lesson: continue with the next one.
    var onNextLesson: () -> Void = {}
    /// Back to the overview of games.
    var onShowGames: () -> Void = {}
    @State private var showSetup = false
    @State private var showRules = false
    @State private var showLog = false
    @State private var showOptions = false
    @State private var askLeave = false
    /// The result, once the last card is in place.
    @State private var shownResult: RoundResult?
    @State private var animator = CardAnimator()
    @State private var speaker = Speaker()
    /// What wiggles now, because you have done nothing for a while.
    @State private var hint: TurnHint?
    /// How many times the hint has wiggled.
    @State private var hintCount = 0
    @State private var hintSound = HintSound()
    @AppStorage(SpeechAssistance.settingKey) private var speechOn = SpeechAssistance.standard
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(CardAnimation.settingKey) private var cardAnimationRaw = CardAnimation.standard.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage(DisplaySize.settingKey) private var displaySizeRaw = DisplaySize.standard.rawValue
    @Environment(\.dynamicTypeSize) private var systemTypeSize

    private var cardAnimation: CardAnimation { CardAnimation.from(cardAnimationRaw).effective(reduceMotion: reduceMotion) }
    private var displaySize: DisplaySize { DisplaySize.from(displaySizeRaw) }
    private var cardWidth: CGFloat { (sizeClass == .regular ? 66 : 46) * displaySize.cardScale }

    /// Everything that counts as doing something: when this changes, the wait for a hint starts again.
    private struct Activity: Equatable {
        var waiting: Bool
        var phase: Phase
        var hand: [Int]
        var selected: Set<Int>
        var messages: Int
    }

    private var activity: Activity {
        let covered = showSetup || showRules || showLog || showOptions || askLeave || shownResult != nil
            || game.jokerChoice != nil || game.askOpenFirst
        return Activity(waiting: game.hints && lesson == nil && game.isMyTurn && !covered && scenePhase == .active
                            && online?.table?.state?.paused != true,
                        phase: game.phase, hand: game.players.first?.hand.map(\.id) ?? [],
                        selected: game.selected, messages: game.messageCount)
    }

    /// With VoiceOver on, a lesson is always read aloud: otherwise you would not notice a new balloon.
    private var readsAloud: Bool { speechOn || (lesson != nil && UIAccessibility.isVoiceOverRunning) }

    /// The meld the balloon points to, to scroll to it.
    private var lessonMeld: Int? {
        for spot in lesson?.spots ?? [] {
            switch spot {
            case .meld(let id): return id
            case .joker(let id): return game.melds.first { $0.cards.contains { $0.id == id } }?.id
            default: break
            }
        }
        return nil
    }

    /// Waits until you have done nothing for a while, then wiggles what you can do until you do something.
    private func waitForHint() async {
        hint = nil
        hintCount = 0
        guard activity.waiting else { return }
        try? await Task.sleep(for: TurnHint.delay)
        guard !Task.isCancelled else { return }
        hint = game.turnHint
        guard hint != nil else { return }
        // Doing something cancels this task, and that ends the sound too.
        defer { hintSound.stop() }
        await hintSound.prepare()
        while !Task.isCancelled {
            hintCount += 1
            hintSound.play()
            try? await Task.sleep(for: TurnHint.interval)
        }
    }

    /// The number of wiggles for a part of the table: 0 if the hint is not about that part.
    private func wiggles(_ isHinted: (TurnHint) -> Bool) -> Int { hint.map(isHinted) == true ? hintCount : 0 }

    var body: some View {
        VStack(spacing: 8) {
            header
            #if DEBUG
            // There is no code online; should that ever change, it still must not be shown here.
            if online == nil, let code = game.roundCode { RoundCodeLabel(code: code.text) }
            #endif
            if game.finished && game.roundResult == nil && online == nil {
                finishedBanner
            }
            if game.started {
                opponents
                // No wider: three melds of three cards must still fit next to each other on an iPhone 17 Pro.
                HStack(alignment: .top, spacing: 10) {
                    piles
                    // Separates the piles from the melds on the table.
                    Rectangle().fill(Color.white.opacity(0.35)).frame(width: 1).accessibilityHidden(true)
                    ScrollViewReader { proxy in
                        ScrollView {
                            tableMelds.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .cardTableArea(animator)
                        .onChange(of: animator.focus) { _, focus in
                            // Show the meld that a card is heading to.
                            guard let focus else { return }
                            withAnimation(.easeInOut(duration: cardAnimation.duration / 2)) { proxy.scrollTo(focus.meld) }
                        }
                        .onChange(of: hint) { _, hint in
                            guard let hint, let meld = game.melds.first(where: { hint.melds.contains($0.id) }) else { return }
                            withAnimation { proxy.scrollTo(meld.id) }
                        }
                        .onChange(of: lessonMeld) { _, meld in
                            guard let meld else { return }
                            withAnimation { proxy.scrollTo(meld) }
                        }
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
        .background(
            LinearGradient(colors: [.felt, .feltDark], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
        .foregroundStyle(.white)
        .cardFlights(animator)
        .overlayPreferenceValue(LessonSpots.self) { spots in
            if let lesson { LessonBalloon(lesson: lesson, spots: spots, onNext: onNextLesson, onNewGame: { onNewGame(GameSetup()) },
                                          onStop: onShowGames) }
        }
        .onChange(of: game.id, initial: true) {
            animator.attach(game, speed: cardAnimation)
            waitForSpeech(animator, speaker)
        }
        .onChange(of: game.tableCards) { animator.update(cardAnimation) }
        .onChange(of: cardAnimation) { _, speed in if speed == .none { animator.cancel() } }
        .onChange(of: game.speech, initial: true) { _, speech in
            speaker.update(speech, enabled: readsAloud && scenePhase != .background)
        }
        .onChange(of: speechOn) { _, on in if on { speaker.restart(game.speech) } else { speaker.stop() } }
        .onChange(of: scenePhase) { _, phase in if phase == .background { speaker.stop() } }
        .onDisappear {
            animator.detach()
            speaker.stop()
        }
        .onChange(of: game.roundResult?.id, initial: true) { showResult() }
        .task { lesson?.start() }
        .task(id: activity) { await waitForHint() }
        .sheet(isPresented: $showSetup) {
            SetupView { setup in
                showSetup = false
                onNewGame(setup)
            }
        }
        .sheet(item: result(wonGame: false)) { resultView($0).interactiveDismissDisabled() }
        // Not a sheet, so that the fireworks cover the whole screen, also on the iPad.
        .fullScreenCover(item: result(wonGame: true)) { resultView($0) }
        .sheet(isPresented: $showRules) { RulesView(minOpen: game.minOpen, jokerToHand: game.jokerToHand,
                                                    exactSetSwap: game.exactSetSwap,
                                                    freeSingleDiscard: game.freeSingleDiscard,
                                                    layOffNextTurn: game.layOffNextTurn) }
        .sheet(isPresented: $showLog) { LogView(entries: game.log, codes: game.codesByRound) }
        .sheet(isPresented: $showOptions) { AppSettingsView(gameInProgress: game.started, game: lesson == nil ? game : nil) }
        .sheet(item: $game.jokerChoice) { choice in
            JokerChoiceView(choice: choice, cardWidth: cardWidth, note: lesson?.text) { info in
                game.resolveJokerChoice(choice, with: info)
            }
        }
        .alert(L.openFirstTitle, isPresented: $game.askOpenFirst) {
            // The chosen card stays selected, so that you can discard right after going down.
            Button(L.goDown) { game.humanOpen() }
            // The taken discard is staged: without going down you are then not allowed to discard.
            if !game.tookCardPending {
                Button(L.discardAnyway) { game.humanDiscard(withoutOpening: true) }
            }
            Button(L.cancel, role: .cancel) {}
        } message: {
            Text(L.openFirstMessage(game.stagedTotal))
        }
        .overlay {
            // In the middle of the table, so that the names of the other players stay visible.
            if let online, let table = online.table {
                OnlineBanner(session: online, table: table).padding(.horizontal, 12).offset(y: -40)
            }
        }
        .dynamicTypeSize(displaySize.typeSize(system: systemTypeSize))
    }

    /// The computer waits not only for the cards, but also until Voice assistance has finished speaking.
    private func waitForSpeech(_ animator: CardAnimator, _ speaker: Speaker) {
        game.waitForAnimations = { [weak animator, weak speaker] in
            await animator?.idle()
            await speaker?.idle()
        }
    }

    /// The shown result, only if you did or did not win the whole game with it.
    private func result(wonGame: Bool) -> Binding<RoundResult?> {
        Binding {
            shownResult?.humanWonGame == wonGame ? shownResult : nil
        } set: {
            shownResult = $0
        }
    }

    private func resultView(_ result: RoundResult) -> some View {
        RoundResultView(result: result, onContinue: {
            if result.gameOver, let online {
                game.roundResult = nil
                onShowGames()
                // First back to the overview, only then clean up the table.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { online.leave() }
            } else if result.gameOver {
                game.roundResult = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { showSetup = true }
            } else {
                game.newRound()
            }
        }, onShowGames: result.gameOver && online == nil ? {
            game.roundResult = nil
            onShowGames()
        } : nil, isOnline: online != nil)
    }

    /// Shows the result of the round, or removes it. If the last card is still moving, the result waits for it.
    private func showResult() {
        // In a lesson the balloon tells the result.
        guard lesson == nil else { return }
        guard let result = game.roundResult, cardAnimation != .none else {
            shownResult = game.roundResult
            return
        }
        Task {
            // The last move was only just made: give the card time to depart.
            try? await Task.sleep(for: .milliseconds(50))
            await animator.idle()
            if game.roundResult?.id == result.id { shownResult = result }
        }
    }

    // MARK: - Parts

    private var header: some View {
        HStack(spacing: 4) {
            iconButton("chevron.left", label: L.backToGames) { onShowGames() }
                .padding(.leading, -10)
            Text(L.appTitle)
                .font(.system(size: 30 * displaySize.cardScale, weight: .bold, design: .serif))
                .foregroundStyle(Color.gold)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .layoutPriority(1)
            if game.started {
                Text(lesson.map { L.lessonLabel($0.id) } ?? L.roundLabel(game.round)).font(.caption).opacity(0.8).padding(.leading, 6)
                    .lineLimit(1)
                    .fixedSize()
            }
            Spacer()
            HStack(spacing: 4) {
                iconButton("list.bullet", label: L.history) { showLog = true }
                iconButton("questionmark.circle", label: L.rulesTitle) { showRules = true }
                iconButton("gearshape", label: L.settings) { showOptions = true }
            }
            .lessonSpot(.menu)
            if let online {
                iconButton("rectangle.portrait.and.arrow.right", label: L.leaveTable) { askLeave = true }
                    .confirmationDialog(L.leaveTable, isPresented: $askLeave, titleVisibility: .visible) {
                        Button(L.leaveTable, role: .destructive) {
                            onShowGames()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { online.leave() }
                        }
                        Button(L.cancel, role: .cancel) {}
                    } message: {
                        Text(L.leaveTableQuestion)
                    }
            } else if lesson == nil {
                iconButton("arrow.counterclockwise", label: L.newGame) { showSetup = true }
            }
        }
    }

    private func iconButton(_ name: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.title3).frame(width: 40, height: 44)
        }
        .accessibilityLabel(label)
    }

    /// A finished game cannot be played further: only back to the overview or a new game.
    private var finishedBanner: some View {
        HStack(spacing: 8) {
            Text(L.gameOver).bold().foregroundStyle(Color.gold)
            Spacer()
            Button(L.backToGames) { onShowGames() }.buttonStyle(PillButton())
            Button(L.newGame) { showSetup = true }.buttonStyle(PillButton(primary: true))
        }
        .padding(8)
        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private func nameAndBadge(_ player: Player) -> some View {
        Text(player.name).bold().lineLimit(1)
        if player.opened { OpenedBadge() }
    }

    private var opponents: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(game.players.dropFirst()) { player in
                let active = game.current == player.id && game.phase != .roundOver
                let count = max(0, player.hand.count - animator.arriving(atSeat: player.id))
                let backWidth = 16 * displaySize.cardScale
                VStack(alignment: .leading, spacing: 3) {
                    // If the label does not fit next to the name (three opponents on a phone), it goes below it.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 4) { nameAndBadge(player) }
                        VStack(alignment: .leading, spacing: 2) { nameAndBadge(player) }
                    }
                    SeatStatusLabel(player: player)
                    Text(L.cardsAndPenalty(count, player.score))
                        .font(.caption2)
                        .opacity(0.85)
                    HStack(spacing: -11 * displaySize.cardScale) {
                        ForEach(0..<min(count, 13), id: \.self) { _ in CardBack(width: backWidth) }
                    }
                    // Cards come and go at the right side of the fan.
                    .overlay(alignment: .trailing) { Color.clear.frame(width: backWidth).cardSpot(.seat(player.id)) }
                    .frame(minWidth: backWidth, minHeight: backWidth * 1.42, alignment: .leading)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? Color.gold : .clear, lineWidth: 2))
                .accessibilityElement(children: .combine)
            }
        }
        .lessonSpot(.opponents)
    }

    private var piles: some View {
        let canDraw = game.isMyTurn && game.phase == .draw
        let radius = cardWidth * 0.13
        // With larger cards on a narrow phone the piles no longer fit below each other.
        let layout = sizeClass != .regular && displaySize != .normal
            ? AnyLayout(HStackLayout(alignment: .top, spacing: 10))
            : AnyLayout(VStackLayout(spacing: 10))
        return layout {
            Button { game.humanDraw(fromDiscard: false) } label: {
                VStack(spacing: 2) {
                    CardBack(width: cardWidth)
                        .wiggle(wiggles(\.piles))
                        .cardSpot(.stock)
                        .lessonSpot(.stock)
                        .overlay(Text("\(game.stock.count)").font(.headline).foregroundStyle(.white).shadow(radius: 2))
                        .overlay(RoundedRectangle(cornerRadius: radius).stroke(canDraw ? Color.gold : .clear, lineWidth: 3).padding(-3))
                    Text(L.stock).font(.caption2)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L.stockAccessibility(game.stock.count))

            Button { game.tapDiscardPile() } label: {
                VStack(spacing: 2) {
                    Group {
                        // As long as the discarded card is on its way, the previous one is still on top.
                        if let top = game.discard.last(where: { !animator.isArriving($0.id, at: .discard) }) {
                            CardView(card: top, width: cardWidth)
                        } else {
                            RoundedRectangle(cornerRadius: radius)
                                .stroke(Color.white.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                                .frame(width: cardWidth, height: cardWidth * 1.42)
                        }
                    }
                    .wiggle(wiggles { $0.piles && !game.discard.isEmpty })
                    .cardSpot(.discard)
                    .lessonSpot(.discard)
                    .overlay(RoundedRectangle(cornerRadius: radius)
                        .stroke(canDraw && !game.discard.isEmpty ? Color.gold : .clear, lineWidth: 3).padding(-3))
                    Text(L.discardPile).font(.caption2)
                }
                // Without this the inside of the empty, dashed pile does not respond to taps.
                .contentShape(Rectangle())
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
                FlowLayout(spacing: 8) {
                    ForEach(game.melds) { meld in
                        MeldView(
                            title: L.meldTitle(meld.owner, meld.info.type),
                            info: meld.info,
                            cardWidth: cardWidth * 0.82,
                            highlight: game.lightsUp(meld),
                            swappableJokers: game.litJokers(in: meld),
                            place: .meld(meld.id),
                            onTapMeld: { game.tapMeld(meld.id, slot: nil) },
                            onTapJoker: { slot in game.tapMeld(meld.id, slot: slot) }
                        )
                        .wiggle(wiggles { $0.melds.contains(meld.id) }, degrees: 2)
                        .lessonSpot(.meld(meld.id))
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
                        // Iterate over the melds themselves, not over indices: when the list empties
                        // (going down or taking back) SwiftUI must not use a stale index any more.
                        ForEach(game.stagedInfo, id: \.layout.first?.card.id) { info in
                            MeldView(title: L.stagedTitle(info.value), info: info, cardWidth: cardWidth * 0.7, place: .staged)
                        }
                        Text(L.stagedTotal(game.stagedTotal, game.minOpen)).bold()
                    }
                }
                .lessonSpot(.staged)
            }

            FlowLayout(spacing: 5) {
                ForEach(game.me.hand) { card in
                    handCard(card)
                }
            }
            // Room for a selected card in the top row: 11 higher, plus 2 of border.
            .padding(.top, 13)
            .animation(.easeOut(duration: 0.12), value: game.selected)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button(L.layMeld) { game.humanMeld() }
                            .buttonStyle(PillButton())
                            .disabled(!game.canPlay || game.selected.count < 3)
                            .hintedButton(.layMeld, wiggles { $0.button == .layMeld })
                        if !game.me.opened {
                            Button(L.goDown) { game.humanOpen() }
                                .buttonStyle(PillButton(primary: true))
                                .disabled(!game.canPlay || game.stagedTotal < game.minOpen)
                                .hintedButton(.goDown, wiggles { $0.button == .goDown })
                        }
                        if !game.staged.isEmpty {
                            Button(L.takeBack) { game.unstage() }.buttonStyle(PillButton())
                        }
                        Button(L.discard) { game.humanDiscard() }
                            .buttonStyle(PillButton(primary: true))
                            .disabled(!game.canPlay || game.selected.count != 1)
                            .hintedButton(.discard, wiggles { $0.button == .discard })
                        if game.canPlay && game.canPutDiscardBack {
                            Button(L.putDiscardBack) { game.undoTake() }.buttonStyle(PillButton())
                                .hintedButton(.putDiscardBack, wiggles { $0.button == .putDiscardBack })
                        }
                        if game.canPlay && game.swappedJokerPending {
                            Button(L.undoSwap) { game.undoSwaps() }.buttonStyle(PillButton())
                                .hintedButton(.undoSwap, wiggles { $0.button == .undoSwap })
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
                        .lessonSpot(.sort)
                        .id(LessonSpot.sort)
                    }
                }
                .onChange(of: hint) { _, hint in
                    guard let button = hint?.button else { return }
                    withAnimation { proxy.scrollTo(button) }
                }
                .onChange(of: lesson?.spots, initial: true) { _, spots in
                    // The balloon can point to a button that is off screen.
                    switch spots?.first {
                    case .button(let button): withAnimation { proxy.scrollTo(button) }
                    case .sort: withAnimation { proxy.scrollTo(LessonSpot.sort) }
                    default: break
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
        // Not in a lesson: it would look like the ring of the balloon.
        let isNew = card.id == game.newID && game.isMyTurn && lesson == nil
        let color: Color = isSelected ? .gold : (isTaken || isNew) ? .cyan : .clear
        return CardView(card: card, width: cardWidth)
            .overlay(
                // The extra thickness of a selected card goes outward, so that the border does not cover the rank.
                RoundedRectangle(cornerRadius: cardWidth * 0.13 + (isSelected ? 2 : 0))
                    .strokeBorder(color, style: StrokeStyle(lineWidth: isSelected ? 5 : 3,
                                                            dash: isTaken && !isSelected ? [5, 3] : []))
                    .padding(isSelected ? -2 : 0)
            )
            .wiggle(wiggles { $0.cards.contains(card.id) })
            .cardSpot(.hand, card: card)
            .lessonSpot(.hand(card.id))
            // A card that flies away should not also fade out in your hand.
            .transition(cardAnimation == .none ? .opacity : .identity)
            .offset(y: isSelected ? -11 : 0)
            .onTapGesture { game.toggle(card) }
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

#if DEBUG
/// The code of a round: small below the title bar, or with the number of the round in the history. Tap to copy.
struct RoundCodeLabel: View {
    let code: String
    var round: Int? = nil
    @State private var copied = false

    private var text: String { round.map { L.roundCode(code, round: $0) } ?? L.roundCode(code) }

    var body: some View {
        Button {
            UIPasteboard.general.string = code
            copied = true
        } label: {
            Label(copied ? L.copied : text, systemImage: copied ? "checkmark" : "doc.on.doc")
                .font((round == nil ? Font.caption2 : .body).monospaced())
                .opacity(round == nil ? 0.8 : 1)
                // Fixed minimum height: the checkmark is shorter than the copy icon, otherwise the table jumps.
                .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text)
        .accessibilityHint(L.copyCode)
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}
#endif

#Preview {
    let game = Game()
    game.newGame(opponents: 2, minOpen: 30, endScore: 100)
    return ContentView(game: game)
}
