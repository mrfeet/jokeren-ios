import Foundation

/// Where replaying a game begins: the round, its code, the penalty points at that moment and the id of the next meld
/// (moves name a meld by its id, and those count on through all rounds).
struct ReplayStart: Codable, Equatable {
    let round: Int
    let code: String
    let scores: [Int]
    let firstMeld: Int
}

/// One move of yours, with a checksum of the table just before it. While replaying, a different checksum shows that
/// the computer played differently than it did then.
struct PlayedMove: Codable, Equatable {
    let round: Int
    let check: String
    let move: GameMove
}

/// Everything needed to replay a game against the computer: the rules, the start and your exact moves. The cards and
/// the moves of the computer follow from the code of the first round, as long as the app plays the same way.
///
/// In a report this is a line of JSON with the rules, followed by a line for each move.
struct ReplayScript: Equatable {
    struct Header: Codable, Equatable {
        /// Version of the format; also how the first line is recognized.
        var replay = 1
        let app: String
        let difficulty: Difficulty
        let minOpen: Int
        let endScore: Int
        let jokerToHand: Bool
        let exactSetSwap: Bool
        let freeSingleDiscard: Bool
        /// Missing in a report from a version without this rule.
        let layOffNextTurn: Bool?
        let start: ReplayStart
        /// The round the game was in.
        let round: Int
        /// Checksum of the table in the report; nil in the middle of a turn of the computer.
        let end: String?
    }

    let header: Header
    let moves: [PlayedMove]
}

extension ReplayScript {
    /// Nil if the game cannot be replayed: online, or nothing was kept from the start of a round.
    @MainActor
    init?(_ game: Game, app: String) {
        guard game.remote == nil, let start = game.replayStart, game.players.count > 1 else { return nil }
        header = Header(app: app, difficulty: game.players[1].difficulty, minOpen: game.minOpen, endScore: game.endScore,
                        jokerToHand: game.jokerToHand, exactSetSwap: game.exactSetSwap,
                        freeSingleDiscard: game.freeSingleDiscard, layOffNextTurn: game.layOffNextTurn,
                        start: start, round: game.round,
                        end: game.isStable ? game.checksum : nil)
        moves = game.moves
    }

    /// Reads the moves from the text of a report. Nil if they are not in it or a line is damaged.
    init?(report: String) {
        let lines = report.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("{") }
        let decoder = JSONDecoder()
        guard let first = lines.first, let header = try? decoder.decode(Header.self, from: Data(first.utf8)),
              header.replay == 1, header.round >= header.start.round else { return nil }
        let moves = lines.dropFirst().compactMap { try? decoder.decode(PlayedMove.self, from: Data($0.utf8)) }
        guard moves.count == lines.count - 1 else { return nil }
        self.header = header
        self.moves = moves
    }

    var lines: [String] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        func line(_ value: some Encodable) -> String {
            (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        }
        return [line(header)] + moves.map { line($0) }
    }
}

extension Game {
    /// A short checksum (FNV-1a) of all cards and scores. The order of your own hand does not count, nor does staging.
    var checksum: String {
        var hash: UInt32 = 2_166_136_261
        func add(_ numbers: [Int]) {
            for number in numbers + [-1] {
                for byte in 0..<4 { hash = (hash ^ (UInt32(truncatingIfNeeded: number) >> (8 * byte) & 255)) &* 16_777_619 }
            }
        }
        add([round, current, ["draw": 0, "play": 1][phase.rawValue] ?? 2])
        for player in players {
            let hand = player.hand.map(\.id)
            add(player.id == 0 ? (hand + staged.flatMap { $0 }.map(\.id)).sorted() : hand)
            add([player.score, player.opened ? 1 : 0])
        }
        add(stock.map(\.id))
        add(discard.map(\.id))
        for meld in melds {
            add([meld.id, meld.ownerID])
            add(meld.info.layout.flatMap { [$0.card.id, $0.rank, $0.suit.rawValue] })
        }
        return String(format: "%08x", hash)
    }
}
