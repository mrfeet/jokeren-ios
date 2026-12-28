import Foundation

/// The app setting Voice assistance: the phone reads aloud whose turn it is and the text above your hand.
/// Available in the settings inside the app and in the Settings app (Settings.bundle uses the same key).
enum SpeechAssistance {
    /// Key in UserDefaults.
    static let settingKey = "speechAssistance"
    /// Off: the app only talks when asked to.
    static let standard = false
}

/// What there is to say about the table: whose turn it is and the text above your hand (`Game.message`).
/// A new text in that place is included automatically; nothing needs to be added here.
struct TableSpeech: Equatable {
    struct Turn: Equatable {
        let round: Int
        /// 0 = you; opponents count from left to right.
        let seat: Int
    }
    enum Line: Equatable {
        case turn(seat: Int)
        case message(String)

        func text(_ strings: Strings) -> String {
            switch self {
            case .turn(let seat): return strings.spokenTurn(seat: seat)
            case .message(let text): return strings.spoken(text)
            }
        }
    }

    var game: UUID
    /// Nil when it is nobody's turn, such as after a round.
    var turn: Turn?
    var message: String
    /// Counts the messages, so the same message is spoken again when it reappears.
    var messageCount: Int

    /// What is new since `old`, in speaking order. Nil: say everything.
    func lines(since old: TableSpeech?) -> [Line] {
        let old = old?.game == game ? old : nil
        var lines: [Line] = []
        if messageCount != old?.messageCount, !message.isEmpty { lines.append(.message(message)) }
        if let turn, turn != old?.turn {
            // On your turn: first that it is your turn, then what you can do. On someone else's turn the message
            // still belongs to your previous turn, so it goes first.
            lines.insert(.turn(seat: turn.seat), at: turn.seat == 0 ? 0 : lines.count)
        }
        return lines
    }
}

extension Game {
    /// What Voice assistance can say right now.
    var speech: TableSpeech {
        // In a lesson the balloon explains everything, including whose turn it is.
        if let guide {
            return TableSpeech(game: id, turn: nil, message: L.spokenCards(guide.spokenText), messageCount: guide.textCount)
        }
        var turn: TableSpeech.Turn?
        var text = message
        if started, phase != .roundOver, players.indices.contains(current) {
            let player = players[current]
            // If the computer finishes your turn online, it is not really your turn; the message explains that.
            if current != 0 || player.onlineStatus != .computer {
                turn = .init(round: round, seat: current)
            }
            // Online this shows who is playing, by name. The sentence about the turn already says that.
            if current != 0, [L.turnOf(player.name), L.computerPlaysFor(player.name)].contains(text) { text = "" }
        }
        return TableSpeech(game: id, turn: turn, message: text, messageCount: messageCount)
    }
}
