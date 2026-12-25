import Foundation

/// The code of a round, for example `K7F2QX-3-1`: the seed used for shuffling, the number of players
/// and who starts (1 = you). If you start a new game with this code, everyone gets the same
/// cards, the draw pile is in the same order and the same player starts.
///
/// The game rules, the difficulty and the score are not included. Only debug builds show the code
/// and let you enter one.
struct RoundCode: Equatable, Codable {
    /// 30 bits: six characters of 5 bits each.
    let seed: UInt32
    let players: Int
    /// Index of the player who starts (0 = you).
    let starter: Int

    /// The 32 characters of a code (Crockford base32): without I, L, O and U, which resemble other characters.
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    private static let seedLength = 6

    init(seed: UInt32, players: Int, starter: Int) {
        self.seed = seed & 0x3FFF_FFFF
        self.players = players
        self.starter = starter
    }

    /// Reads a typed code; `nil` if it is not valid. Capitals, spaces and dashes do
    /// not matter, and an O counts as 0 and an I or L as 1.
    init?(_ text: String) {
        let symbols = text.uppercased().filter { !$0.isWhitespace && !"-–—".contains($0) }
            .map { $0 == "O" ? "0" : $0 == "I" || $0 == "L" ? "1" : $0 }
        guard symbols.count == Self.seedLength + 2 else { return nil }
        var values: [Int] = []
        for symbol in symbols {
            guard let value = Self.alphabet.firstIndex(of: symbol) else { return nil }
            values.append(value)
        }
        let players = values[Self.seedLength], first = values[Self.seedLength + 1]
        guard (2...4).contains(players), (1...players).contains(first) else { return nil }
        self.init(seed: values.prefix(Self.seedLength).reduce(0) { $0 << 5 | UInt32($1) },
                  players: players, starter: first - 1)
    }

    var text: String {
        let symbols = (0..<Self.seedLength).reversed().map { Self.alphabet[Int(seed >> (5 * $0)) & 31] }
        return "\(String(symbols))-\(players)-\(starter + 1)"
    }

    static func randomSeed() -> UInt32 { UInt32.random(in: 0...0x3FFF_FFFF) }

    // Each purpose has its own sequence, so that the computer's choices do not affect the shuffling.

    /// For shuffling the cards and reshuffling the discard pile.
    var cardGenerator: SeededGenerator { generator(0) }
    /// For the random choices of the easy computer.
    var computerGenerator: SeededGenerator { generator(1) }
    /// The seed of the next round. It follows from this one, so that the rest of the game is repeatable too.
    var nextSeed: UInt32 {
        var generator = generator(2)
        return UInt32(truncatingIfNeeded: generator.next() >> 34)
    }

    private func generator(_ stream: UInt64) -> SeededGenerator {
        SeededGenerator(seed: UInt64(seed) << 8 | stream)
    }
}
