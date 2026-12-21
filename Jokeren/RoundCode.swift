import Foundation

/// De code van een ronde, bijvoorbeeld `K7F2QX-3-1`: de seed waarmee geschud is, het aantal spelers
/// en wie er begint (1 = jij). Begin je een nieuw spel met deze code, dan krijgt iedereen dezelfde
/// kaarten, ligt de stapel hetzelfde en begint dezelfde speler.
///
/// De spelregels, de moeilijkheid en de stand zitten er niet in. Alleen debug-builds tonen de code
/// en laten je er een invoeren.
struct RoundCode: Equatable, Codable {
    /// 30 bits: zes tekens van elk 5 bits.
    let seed: UInt32
    let players: Int
    /// Index van de speler die begint (0 = jij).
    let starter: Int

    /// De 32 tekens van een code (Crockford base32): zonder I, L, O en U, die op andere tekens lijken.
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    private static let seedLength = 6

    init(seed: UInt32, players: Int, starter: Int) {
        self.seed = seed & 0x3FFF_FFFF
        self.players = players
        self.starter = starter
    }

    /// Leest een ingetypte code; `nil` als die niet klopt. Hoofdletters, spaties en streepjes maken
    /// niet uit, en een O telt als 0 en een I of L als 1.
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

    // Elk doel heeft een eigen reeks, zodat de keuzes van de computer het schudden niet beïnvloeden.

    /// Voor het schudden van de kaarten en het opnieuw schudden van de aflegstapel.
    var cardGenerator: SeededGenerator { generator(0) }
    /// Voor de willekeurige keuzes van de makkelijke computer.
    var computerGenerator: SeededGenerator { generator(1) }
    /// De seed van de volgende ronde. Die volgt uit deze, zodat ook de rest van het spel te herhalen is.
    var nextSeed: UInt32 {
        var generator = generator(2)
        return UInt32(truncatingIfNeeded: generator.next() >> 34)
    }

    private func generator(_ stream: UInt64) -> SeededGenerator {
        SeededGenerator(seed: UInt64(seed) << 8 | stream)
    }
}
