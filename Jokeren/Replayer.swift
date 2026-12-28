#if DEBUG
import Foundation
import Observation

/// Replays the game of a report move by move. Your moves come from the report; the computer plays its turns again
/// itself. Going back means playing again from the start, without pauses. Only in debug builds.
@MainActor
@Observable
final class Replayer: Identifiable {
    enum Step: Equatable {
        case move(PlayedMove)
        case newRound(Int)
    }

    enum Problem: Equatable {
        /// The table is different from this step on; replaying can continue.
        case differs(step: Int)
        /// This step is not possible at this table.
        case stopped(step: Int)
    }

    let script: ReplayScript
    let steps: [Step]
    private(set) var game: Game
    /// How many steps have been done.
    private(set) var position = 0
    private(set) var problem: Problem?
    /// All steps are done and the table is exactly the same as in the report.
    private(set) var endMatches = false
    /// Being replayed without pauses, to another position.
    private(set) var isSeeking = false
    private(set) var isPlaying = false
    /// The computer's thinking pauses at normal speed (0 in tests).
    @ObservationIgnored var aiPauseScale: Double = 1
    @ObservationIgnored private let code: RoundCode
    @ObservationIgnored private var playTask: Task<Void, Never>?

    init?(_ script: ReplayScript) {
        guard let code = RoundCode(script.header.start.code) else { return nil }
        self.script = script
        self.code = code
        steps = (script.header.start.round...script.header.round).flatMap { round -> [Step] in
            (round == script.header.start.round ? [] : [.newRound(round)])
                + script.moves.filter { $0.round == round }.map(Step.move)
        }
        game = Game()
        game = makeGame(pauses: 1)
    }

    /// It is your turn or the round is over: the next step can be done.
    var isQuiet: Bool { isQuiet(game) }
    var isAtEnd: Bool { position == steps.count }
    var canStep: Bool { !isAtEnd && isQuiet && !isSeeking && !isStopped }
    var isStopped: Bool { if case .stopped = problem { true } else { false } }
    var next: Step? { isAtEnd ? nil : steps[position] }

    private func isQuiet(_ game: Game) -> Bool { game.isMyTurn || game.phase == .roundOver }

    /// The game at the start of the script.
    private func makeGame(pauses: Double) -> Game {
        let game = Game(), header = script.header
        game.aiPauseScale = pauses
        // The result of a round would cover the table; the replay goes on with its own buttons.
        game.onSave = { [weak self] game in
            if game.phase == .roundOver { game.roundResult = nil }
            self?.checkEnd(game)
        }
        game.newGame(opponents: code.players - 1, minOpen: header.minOpen, endScore: header.endScore,
                     difficulty: header.difficulty, jokerToHand: header.jokerToHand, exactSetSwap: header.exactSetSwap,
                     freeSingleDiscard: header.freeSingleDiscard,
                     layOffNextTurn: header.layOffNextTurn ?? false, hints: false, code: code,
                     start: header.start)
        return game
    }

    /// Does the next step.
    func step() {
        guard canStep else { return }
        advance(game)
        game.refreshMessage()
    }

    private func advance(_ game: Game) {
        let number = position + 1
        switch steps[position] {
        case .newRound:
            guard game.phase == .roundOver, !game.finished else { problem = .stopped(step: number); return }
            position = number
            game.newRound()
        case .move(let played):
            if problem == nil, game.checksum != played.check { problem = .differs(step: number) }
            // The position first: the last move can end the round, and then the end is checked at once.
            position = number
            do { try game.perform(played.move, by: 0) } catch {
                position = number - 1
                problem = .stopped(step: number)
            }
        }
        checkEnd(game)
    }

    /// Compares the table with the one in the report, once everything has been replayed.
    private func checkEnd(_ game: Game) {
        guard isAtEnd, isQuiet(game), !endMatches, let end = script.header.end else { return }
        if game.checksum == end { endMatches = true } else if problem == nil { problem = .differs(step: steps.count) }
    }

    /// Goes to the table after `target` steps.
    func seek(to target: Int) async {
        guard !isSeeking else { return }
        pause()
        isSeeking = true
        defer { isSeeking = false }
        game.stop()
        position = 0
        problem = nil
        endMatches = false
        let new = makeGame(pauses: 0)
        while true {
            while !isQuiet(new) { await Task.yield() }
            guard position < min(target, steps.count), !isStopped else { break }
            advance(new)
        }
        checkEnd(new)
        new.aiPauseScale = aiPauseScale
        new.freshDeal = false
        new.refreshMessage()
        game = new
    }

    /// The position at the start of the round `offset` rounds away, or the start or end of the replay.
    func roundStart(offset: Int) -> Int {
        let starts = [0] + steps.indices.filter { if case .newRound = steps[$0] { true } else { false } }.map { $0 + 1 }
        let index = (starts.lastIndex { $0 <= position } ?? 0) + offset
        return index < 0 ? 0 : index < starts.count ? starts[index] : steps.count
    }

    /// Does all steps, with a pause to be able to follow them.
    func play() {
        guard !isPlaying else { return }
        isPlaying = true
        playTask = Task {
            while !Task.isCancelled, !isAtEnd, !isStopped {
                if canStep { step() }
                try? await Task.sleep(for: .seconds(1.2))
            }
            if !Task.isCancelled { isPlaying = false }
        }
    }

    func pause() {
        playTask?.cancel()
        isPlaying = false
    }

    func close() {
        pause()
        game.stop()
    }
}
#endif
