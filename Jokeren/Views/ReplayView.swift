#if DEBUG
import SwiftUI

/// The table of a replayed game, with buttons to go through the moves. The table itself does not respond to taps.
struct ReplayView: View {
    let replayer: Replayer
    @State private var showLog = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ContentView(game: replayer.game)
                .id(replayer.game.id)
                .allowsHitTesting(false)
            controls
        }
        .sheet(isPresented: $showLog) { LogView(entries: replayer.game.log, codes: replayer.game.codesByRound) }
        .onDisappear { replayer.close() }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L.replayPosition(replayer.position, of: replayer.steps.count)).font(.headline).monospacedDigit()
                Spacer()
                button("list.bullet", L.history) { showLog = true }
                button("xmark", L.close) { dismiss() }
            }
            Text(status).font(.footnote).foregroundStyle(replayer.problem == nil ? Color.secondary : .red)
            if replayer.problem != nil, replayer.script.header.app != ProblemReport.appVersion {
                Text(L.replayVersion(replayer.script.header.app, here: ProblemReport.appVersion)).font(.footnote)
            }
            HStack {
                Group {
                    button("backward.end", L.replayPreviousRound) { seek(to: previousRound) }
                    Spacer()
                    button("chevron.left", L.replayBack) { seek(to: replayer.position - 1) }
                }
                .disabled(replayer.position == 0 || replayer.isSeeking)
                Spacer()
                button(replayer.isPlaying ? "pause.fill" : "play.fill", replayer.isPlaying ? L.replayPause : L.replayPlay) {
                    if replayer.isPlaying { replayer.pause() } else { replayer.play() }
                }
                .disabled(replayer.isAtEnd || replayer.isStopped || replayer.isSeeking)
                Spacer()
                button("chevron.right", L.replayForward) { replayer.step() }
                    .disabled(!replayer.canStep || replayer.isPlaying)
                Spacer()
                button("forward.end", L.replayNextRound) { seek(to: replayer.roundStart(offset: 1)) }
                    .disabled(replayer.isAtEnd || replayer.isStopped || replayer.isSeeking)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(uiColor: .secondarySystemBackground))
    }

    /// The start of this round, or of the one before if this round has only just started.
    private var previousRound: Int {
        let start = replayer.roundStart(offset: 0)
        return start < replayer.position ? start : replayer.roundStart(offset: -1)
    }

    private var status: String {
        switch replayer.problem {
        case .differs(let step): return L.replayDiffers(step)
        case .stopped(let step): return L.replayStopped(step)
        case nil: break
        }
        if replayer.isSeeking || !replayer.isQuiet { return L.replayComputers }
        guard let next = replayer.next else { return L.replayDone(checked: replayer.endMatches) }
        return L.replayNext(describe(next))
    }

    private func describe(_ step: Replayer.Step) -> String {
        guard case .move(let played) = step else { return L.nextRound }
        let game = replayer.game
        let known = game.me.hand + game.melds.flatMap(\.cards)
        func names(_ ids: [Int]) -> String {
            ids.map { id in known.first { $0.id == id }.map { $0.isJoker ? L.joker : $0.name } ?? "?" }.joined(separator: " ")
        }
        func show(_ plan: MeldPlan) -> String {
            let jokers = (plan.jokers ?? []).filter { plan.cards.contains($0.id) }
                .map { L.jokerAs(JokerMeaning(rank: $0.rank, suit: $0.suit).name) }
            return names(plan.cards) + (jokers.isEmpty ? "" : " (\(jokers.joined(separator: ", ")))")
        }
        func meld(_ id: Int) -> String { names(game.melds.first { $0.id == id }?.info.layout.map(\.card.id) ?? []) }
        switch played.move {
        case .draw(let fromDiscard):
            guard fromDiscard, let top = game.discard.last else { return L.drewFromStock(L.you, human: true) }
            return L.tookFromDiscard(L.you, top.name, human: true)
        case .undoTake: return L.putDiscardBack
        case .open(let plans): return "\(L.goDown): \(plans.map(show).joined(separator: " + "))"
        case .meld(let plan): return "\(L.layMeld): \(show(plan))"
        case .layOff(let id, let plan): return "\(show(plan)) → \(meld(id))"
        case .swap(let id, _, let card): return "\(names([card])) ↔ \(L.joker), \(meld(id))"
        case .undoSwaps: return L.undoSwap
        case .discard(let card): return "\(L.discard): \(names([card]))"
        case .ready: return L.nextRound
        }
    }

    private func seek(to position: Int) { Task { await replayer.seek(to: position) } }

    private func button(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.title3).frame(width: 44, height: 40) }
            .accessibilityLabel(label)
    }
}
#endif
