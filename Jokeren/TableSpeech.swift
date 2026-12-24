import Foundation

/// De app-instelling Spraakassistentie: de telefoon leest voor wie er aan de beurt is en wat er boven je hand staat.
/// Te kiezen bij Instellingen in de app en in de Instellingen-app (Settings.bundle gebruikt dezelfde sleutel).
enum SpeechAssistance {
    /// Sleutel in UserDefaults.
    static let settingKey = "speechAssistance"
    /// Uit: de app praat pas als je daarom vraagt.
    static let standard = false
}

/// Wat er op tafel te zeggen valt: wie er aan de beurt is en de tekst boven je hand (`Game.message`).
/// Een nieuwe tekst op die plek gaat vanzelf mee; hier hoeft niets bij.
struct TableSpeech: Equatable {
    struct Turn: Equatable {
        let round: Int
        /// 0 = jij; de tegenstanders tellen van links naar rechts.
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
    /// Nil als er niemand aan de beurt is, zoals na een ronde.
    var turn: Turn?
    var message: String
    /// Telt de meldingen, zodat dezelfde melding nog een keer klinkt als hij opnieuw verschijnt.
    var messageCount: Int

    /// Wat er nieuw is sinds `old`, in de volgorde waarin het klinkt. Nil: vertel alles.
    func lines(since old: TableSpeech?) -> [Line] {
        let old = old?.game == game ? old : nil
        var lines: [Line] = []
        if messageCount != old?.messageCount, !message.isEmpty { lines.append(.message(message)) }
        if let turn, turn != old?.turn {
            // Bij jouw beurt eerst dat je aan de beurt bent en dan wat je kunt doen. Bij een ander hoort de melding
            // nog bij jouw vorige beurt, dus die gaat voor.
            lines.insert(.turn(seat: turn.seat), at: turn.seat == 0 ? 0 : lines.count)
        }
        return lines
    }
}

extension Game {
    /// Wat Spraakassistentie nu kan vertellen.
    var speech: TableSpeech {
        var turn: TableSpeech.Turn?
        var text = message
        if started, phase != .roundOver, players.indices.contains(current) {
            let player = players[current]
            // Maakt de computer online jouw beurt af, dan ben jij niet echt aan de beurt; de melding legt dat uit.
            if current != 0 || player.onlineStatus != .computer {
                turn = .init(round: round, seat: current)
            }
            // Online staat hier wie er speelt, met naam. Dat zegt de zin over de beurt al.
            if current != 0, [L.turnOf(player.name), L.computerPlaysFor(player.name)].contains(text) { text = "" }
        }
        return TableSpeech(game: id, turn: turn, message: text, messageCount: messageCount)
    }
}
