import Foundation
import Testing
@testable import Jokeren

/// Plays whole games with your moves through the same functions as the buttons, makes a report and replays it.
@MainActor
@Suite("Melding naspelen", .serialized)
struct ReplayTests {
    private func newGame(_ level: Difficulty, seed: UInt32, players: Int = 3, jokerToHand: Bool = true, free: Bool = false) -> Game {
        Language.current = .dutch
        let game = Game()
        game.aiPauseScale = 0
        game.newGame(opponents: 2, minOpen: 30, endScore: 100, difficulty: level, jokerToHand: jokerToHand,
                     freeSingleDiscard: free, code: RoundCode(seed: seed, players: players, starter: 1))
        return game
    }

    private func waitForMe(_ game: Game) async {
        while !game.isMyTurn && game.phase != .roundOver { await Task.yield() }
    }

    /// One turn of yours: draw, go down, lay, swap, lay off and discard, whatever is possible.
    private func playTurn(_ game: Game, _ turn: Int) {
        if turn % 5 == 0, !game.discard.isEmpty {
            // Change your mind about the discard.
            game.humanDraw(fromDiscard: true)
            game.undoTake()
        }
        game.humanDraw(fromDiscard: false)
        guard game.canPlay else { return }
        func lay(_ cards: [Card]) {
            game.selected = Set(cards.map(\.id))
            game.humanMeld()
            // The last option, so that the choice differs from what the app would pick by itself.
            if let choice = game.jokerChoice { game.resolveJokerChoice(choice, with: choice.options.last!) }
        }
        for found in leavingDiscard(findMelds(in: game.me.hand), of: game.me.hand, keep: game.cardsToKeep) where game.canPlay { lay(found.cards) }
        guard game.canPlay else { return }
        if !game.me.opened {
            if game.stagedTotal >= game.minOpen { game.humanOpen() } else if !game.staged.isEmpty { game.unstage() }
        }
        if game.canPlay, game.me.opened {
            for card in game.me.hand where game.canPlay && game.me.hand.count > game.cardsToKeep {
                guard game.me.hand.contains(card) else { continue }
                game.selected = [card.id]
                if let meld = game.melds.first(where: { !game.swappableJokers(in: $0).isEmpty }),
                   let slot = meld.info.layout.first(where: { game.swappableJokers(in: meld).contains($0.card.id) }) {
                    game.tapMeld(meld.id, slot: slot)
                    if game.swappedJokerPending { game.undoSwaps() }
                } else if let meld = game.melds.first(where: { game.selectionFits($0) }) {
                    game.tapMeld(meld.id, slot: nil)
                    if let choice = game.jokerChoice { game.resolveJokerChoice(choice, with: choice.options[0]) }
                }
            }
        }
        guard game.canPlay else { return }
        let card = game.me.hand.last { !$0.isJoker } ?? game.me.hand[0]
        game.selected = [card.id]
        game.humanDiscard()
    }

    /// Plays until the game is over, or until `turns` turns.
    private func play(_ game: Game, turns: Int = .max) async {
        var turn = 0
        while turn < turns {
            await waitForMe(game)
            if game.phase == .roundOver {
                if game.finished { return }
                game.newRound()
                continue
            }
            turn += 1
            playTurn(game, turn)
        }
        await waitForMe(game)
    }

    private func replayer(for game: Game) throws -> Replayer {
        let script = try #require(ReplayScript(report: ProblemReport(game: game).text))
        let replayer = try #require(Replayer(script))
        replayer.aiPauseScale = 0
        return replayer
    }

    @Test(arguments: [(Difficulty.easy, UInt32(11), true, false), (.normal, 22, false, true), (.hard, 33, true, false)])
    func wholeGameFromAReport(level: Difficulty, seed: UInt32, jokerToHand: Bool, free: Bool) async throws {
        let game = newGame(level, seed: seed, jokerToHand: jokerToHand, free: free)
        await play(game)
        #expect(game.finished && game.round > 1)
        let replayer = try replayer(for: game)
        await replayer.seek(to: replayer.steps.count)
        #expect(replayer.problem == nil)
        #expect(replayer.isAtEnd && replayer.endMatches)
        #expect(replayer.game.log == game.log, "ook elke zet van de computer is dezelfde")
        #expect(replayer.game.players.map(\.score) == game.players.map(\.score))
    }

    /// The games above must really contain the moves that the history describes too vaguely.
    @Test func everyKindOfMoveIsReplayed() async throws {
        var kinds = Set<String>()
        for (seed, jokerToHand) in [(UInt32(22), false), (33, true), (44, true), (55, false)] {
            let game = newGame(.normal, seed: seed, jokerToHand: jokerToHand)
            await play(game)
            for played in game.moves {
                switch played.move {
                case .draw: kinds.insert("draw")
                case .undoTake: kinds.insert("undoTake")
                case .open: kinds.insert("open")
                case .meld: kinds.insert("meld")
                case .layOff: kinds.insert("layOff")
                case .swap: kinds.insert("swap")
                case .undoSwaps: kinds.insert("undoSwaps")
                case .discard: kinds.insert("discard")
                case .ready: break
                }
            }
            let replayer = try replayer(for: game)
            await replayer.seek(to: replayer.steps.count)
            #expect(replayer.problem == nil && replayer.endMatches)
        }
        #expect(kinds == ["draw", "undoTake", "open", "meld", "layOff", "swap", "undoSwaps", "discard"])
    }

    @Test func gameInProgressAlsoAfterSavingAndLoading() async throws {
        let game = newGame(.normal, seed: 5)
        await play(game, turns: 3)
        let copy = Game(snapshot: try JSONDecoder().decode(Game.Snapshot.self, from: JSONEncoder().encode(game.snapshot)))
        copy.aiPauseScale = 0
        await play(copy, turns: 2)
        let replayer = try replayer(for: copy)
        await replayer.seek(to: replayer.steps.count)
        #expect(replayer.problem == nil && replayer.endMatches)
        #expect(replayer.game.log == copy.log)
    }

    @Test func stepByStepAndBack() async throws {
        let game = newGame(.normal, seed: 6)
        await play(game, turns: 4)
        let replayer = try replayer(for: game)
        await replayer.seek(to: 0)
        var checks: [String] = []
        while !replayer.isAtEnd {
            await waitForMe(replayer.game)
            checks.append(replayer.game.checksum)
            replayer.step()
        }
        await waitForMe(replayer.game)
        #expect(replayer.endMatches && replayer.problem == nil)
        await replayer.seek(to: 2)
        #expect(replayer.position == 2 && !replayer.endMatches)
        #expect(replayer.game.checksum == checks[2])
    }

    /// A game that was saved by a version without moves can be replayed from the next round.
    @Test func gameFromOlderVersionStartsAtTheNextRound() async throws {
        let game = newGame(.normal, seed: 7)
        await play(game, turns: 2)
        var old = game.snapshot
        old.replayStart = nil
        old.moves = nil
        let copy = Game(snapshot: old)
        copy.aiPauseScale = 0
        #expect(ReplayScript(copy, app: "") == nil)
        while copy.round == 1 { await play(copy, turns: 1) }
        #expect(copy.replayStart?.round == 2 && copy.replayStart?.scores.contains { $0 > 0 } == true)
        let replayer = try replayer(for: copy)
        await replayer.seek(to: replayer.steps.count)
        #expect(replayer.problem == nil && replayer.endMatches)
        #expect(replayer.game.round == copy.round)
    }

    @Test func aDifferenceIsNoticed() async throws {
        let game = newGame(.normal, seed: 8)
        await play(game, turns: 3)
        let script = try #require(ReplayScript(game, app: ""))
        var moves = script.moves
        moves[2] = PlayedMove(round: 1, check: "00000000", move: moves[2].move)
        let different = try #require(Replayer(ReplayScript(header: script.header, moves: moves)))
        await different.seek(to: moves.count)
        #expect(different.problem == .differs(step: 3))

        moves[2] = PlayedMove(round: 1, check: script.moves[2].check, move: .discard(999))
        let impossible = try #require(Replayer(ReplayScript(header: script.header, moves: moves)))
        await impossible.seek(to: moves.count)
        #expect(impossible.problem == .stopped(step: 3) && impossible.position == 2)
    }

    @Test func uselessFilesAreRefused() async throws {
        #expect(ReplayScript(report: "zomaar tekst") == nil)
        #expect(ReplayScript(report: ProblemReport(game: nil).text) == nil)
        let game = newGame(.normal, seed: 9)
        await play(game, turns: 2)
        let text = ProblemReport(game: game).text
        #expect(ReplayScript(report: text.replacingOccurrences(of: "\n", with: "\r\n"))?.moves == game.moves)
        #expect(ReplayScript(report: String(text.dropLast(5))) == nil, "een afgebroken bestand")
    }
}
