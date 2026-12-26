import Foundation

/// The Game Center achievements. Their names, descriptions, points and pictures are in
/// `GameCenter/achievements.json` and in App Store Connect; the app only knows when they are earned.
enum Achievement: String, CaseIterable {
    // To get started
    case wentDown, firstWin, onlineGame
    // Playing cleverly
    case jokerThief, longRun, withoutJoker, highStakes
    // Rare
    case allAtOnce, cleanSlate, threeInARow
    // In the long run, with progress
    case regular, champion
    // Consolation prizes
    case fullHand, falseStart

    static let prefix = "com.mrfeet.jokeren."

    /// The achievement ID in App Store Connect. It can never change once it is there.
    var id: String { Self.prefix + rawValue }

    init?(id: String) {
        guard id.hasPrefix(Self.prefix) else { return nil }
        self.init(rawValue: String(id.dropFirst(Self.prefix.count)))
    }

    /// How many times it has to happen.
    var goal: Int {
        switch self {
        case .regular: return 100
        case .champion: return 50
        default: return 1
        }
    }
}

/// Keeps track of the achievements on this device and passes them on to Game Center. What you earn while you are
/// not signed in or have no connection is kept, and follows at the next sign-in. Knows nothing about GameKit.
@MainActor
final class AchievementTracker {
    private struct Stored: Codable {
        /// The Game Center player this progress belongs to; nil until someone has signed in.
        var player: String?
        var counts: [String: Int] = [:]
        /// The last round of an online game that was counted: after a restart its result can arrive again.
        var onlineRound: String?
    }

    static let key = "achievements"

    private let defaults: UserDefaults
    private var stored: Stored
    /// Sends percentages to Game Center. Nil as long as nobody is signed in.
    private var submit: (([Achievement: Double]) -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        stored = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } ?? Stored()
    }

    func count(_ achievement: Achievement) -> Int { stored.counts[achievement.rawValue] ?? 0 }
    func isEarned(_ achievement: Achievement) -> Bool { count(achievement) >= achievement.goal }
    var earned: Set<Achievement> { Set(Achievement.allCases.filter(isEarned)) }
    var isSignedIn: Bool { submit != nil }

    private func percentage(_ achievement: Achievement) -> Double {
        Double(count(achievement)) / Double(achievement.goal) * 100
    }

    /// It happened (once more).
    func add(_ achievement: Achievement) {
        guard !isEarned(achievement) else { return }
        stored.counts[achievement.rawValue] = count(achievement) + 1
        save()
        submit?([achievement: percentage(achievement)])
    }

    /// Whether this round of an online game still has to be counted.
    func isNewOnlineRound(_ round: String) -> Bool {
        guard stored.onlineRound != round else { return false }
        stored.onlineRound = round
        save()
        return true
    }

    /// Someone signed in to Game Center, where they already have `known` (percentages). The furthest progress counts,
    /// here or there. Another player than before does not get the progress of the previous one.
    func signedIn(as player: String, known: [Achievement: Double], submit: @escaping ([Achievement: Double]) -> Void) {
        if let previous = stored.player, previous != player { stored = Stored() }
        stored.player = player
        for (achievement, percentage) in known {
            let count = Int((percentage / 100 * Double(achievement.goal)).rounded())
            stored.counts[achievement.rawValue] = max(self.count(achievement), min(count, achievement.goal))
        }
        save()
        self.submit = submit
        let missing = Achievement.allCases.filter { percentage($0) > (known[$0] ?? 0) + 0.01 }
        if !missing.isEmpty { submit(Dictionary(uniqueKeysWithValues: missing.map { ($0, percentage($0)) })) }
    }

    func signedOut() { submit = nil }

    private func save() { defaults.set(try? JSONEncoder().encode(stored), forKey: Self.key) }
}

/// What a game remembers for the achievements. Saved with the game.
struct AchievementNotes: Codable, Equatable {
    /// How many rounds in a row you have won, up to and including `round`.
    var wins = 0
    var round = 0
    /// You went down in the current turn.
    var openedThisTurn = false
}

extension Game {
    /// A move of yours that was carried out.
    func noteMove(_ move: GameMove) {
        switch move {
        case .draw:
            achievementNotes.openedThisTurn = false
        case .open(let plans):
            achievementNotes.openedThisTurn = true
            achievements?.add(.wentDown)
            if plans.allSatisfy({ ($0.jokers ?? []).isEmpty }) { achievements?.add(.withoutJoker) }
            if plans.contains(where: \.isLongRun) { achievements?.add(.longRun) }
        case .meld(let plan):
            if plan.isLongRun { achievements?.add(.longRun) }
        case .swap:
            achievements?.add(.jokerThief)
        case .layOff, .undoTake, .undoSwaps, .discard, .ready:
            break
        }
    }

    /// The round has ended with this result, and `players` and `round` still belong to it.
    func noteResult(_ result: RoundResult, online: Bool = false) {
        guard let achievements, let mine = result.rows.first(where: { $0.id == 0 }) else { return }
        // A round this device did not see (online) breaks the row.
        if round == 1 || achievementNotes.round != round - 1 { achievementNotes.wins = 0 }
        achievementNotes.round = round
        achievementNotes.wins = result.winner == 0 ? achievementNotes.wins + 1 : 0

        achievements.add(.regular)
        if result.winner == 0 {
            if achievementNotes.openedThisTurn { achievements.add(.allAtOnce) }
            if achievementNotes.wins >= 3 { achievements.add(.threeInARow) }
        } else if result.winner != nil, !me.opened {
            achievements.add(.fullHand) // without going down no card can have left your hand
        }
        achievementNotes.openedThisTurn = false

        guard result.gameOver else { return }
        if online { achievements.add(.onlineGame) }
        if result.humanWonGame {
            achievements.add(.firstWin)
            achievements.add(.champion)
            if minOpen >= 51 { achievements.add(.highStakes) }
            if round > 1, mine.total == 0 { achievements.add(.cleanSlate) }
        } else if round == 1, endScore == 100, mine.points >= 100 {
            achievements.add(.falseStart)
        }
    }
}

private extension MeldPlan {
    /// A set has at most four cards, so this is always a run.
    var isLongRun: Bool { cards.count >= 7 }
}

extension GameMove {
    /// The cards that leave your hand with a move that counts for the achievements.
    var notedCards: [Int]? {
        switch self {
        case .draw: return []
        case .open(let plans): return plans.flatMap(\.cards)
        case .meld(let plan): return plan.cards
        case .swap(_, _, let card): return [card]
        case .layOff, .undoTake, .undoSwaps, .discard, .ready: return nil
        }
    }
}
