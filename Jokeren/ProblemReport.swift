import AVFoundation
import Foundation
import UIKit

/// What a player sends along with "Report a problem": a readable text file with the versions, the settings and,
/// if it is about a game, the options, the round codes, the table and the whole history of that game. At the end are
/// your exact moves, to replay the game (`ReplayScript`).
///
/// Names of other players in an online game are left out: they are "Player 2", "Player 3" and so on.
/// Other players' cards are not listed either, only how many they have.
@MainActor
struct ProblemReport {
    /// The support address, the same as on the website.
    static let address = "dev@potje-jokeren.nl"

    /// For example "1.0 (3)".
    static var appVersion: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))"
    }

    let text: String
    let subject: String
    var body: String { L.reportBody }
    var fileName: String { L.reportFileName }

    /// Starts with a byte order mark, so that every app shows the suits (♠ ♥) correctly.
    var data: Data { Data("\u{FEFF}\(text)".utf8) }

    init(game: Game?, defaults: UserDefaults = .standard, now: Date = Date()) {
        let app = Self.appVersion
        subject = L.reportSubject(app)

        var sections = [
            ("\(L.appTitle) · \(L.reportProblem)", [
                "\(L.reportDate): \(Self.format(now))",
                "\(L.reportAppVersion): \(app)",
                "iOS: \(UIDevice.current.systemVersion)",
            ]),
            (L.settings, Self.appSettings(defaults)),
            (L.reportNextGame, Self.options(GameSetup.load(defaults))),
        ]
        if let game, game.started { sections += Self.sections(for: game) }
        if let game, let script = ReplayScript(game, app: app) { sections.append((L.reportReplay, script.lines)) }
        text = sections.map { title, lines in ([title.uppercased()] + lines).joined(separator: "\n") }
            .joined(separator: "\n\n") + "\n"
    }

    /// Writes the report to a temporary file, for the share sheet.
    func write() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: - Parts

    private static func format(_ date: Date) -> String {
        date.formatted(.dateTime.day().month().year().hour().minute().second().locale(Language.current.locale))
    }

    /// A new app setting belongs here too.
    private static func appSettings(_ defaults: UserDefaults) -> [String] {
        let size = (defaults.object(forKey: OptionKey.displaySize) as? Int).map(DisplaySize.from) ?? .standard
        let speech = defaults.object(forKey: OptionKey.speechAssistance) as? Bool ?? SpeechAssistance.standard
        let voice = defaults.string(forKey: VoiceChoice.settingKey(Language.current)).flatMap { $0.isEmpty ? nil : $0 }
        let language = defaults.string(forKey: Language.settingKey)
        return [
            "\(L.languageSetting): \(L.reportLanguage(automatic: language != "nl" && language != "en"))",
            "\(L.displaySize): \(L.displaySizeName(size))",
            "\(L.cardAnimations): \(L.cardAnimationName(CardAnimation.from(defaults.string(forKey: OptionKey.cardAnimation))))",
            "\(L.speechAssistance): \(L.onOff(speech))",
            "\(L.voice): \(voice.map { AVSpeechSynthesisVoice(identifier: $0)?.name ?? $0 } ?? L.automaticVoice)",
            "\(L.cardBack): \(L.cardBackName(CardBackStyle.from(defaults.string(forKey: OptionKey.cardBack))))",
        ]
    }

    private static func options(_ setup: GameSetup) -> [String] {
        ["\(L.opponents): \(setup.opponents)", "\(L.difficulty): \(L.difficultyName(setup.difficulty))"] + rules(setup)
    }

    /// A new game option belongs here too.
    private static func rules(_ setup: GameSetup) -> [String] {
        [
            "\(L.openFrom): \(L.points(setup.minOpen))",
            "\(L.gameEndsAt): \(setup.endScore == 0 ? L.oneRound : L.penaltyLimit(setup.endScore))",
            "\(L.jokerToHand): \(L.onOff(setup.jokerToHand))",
            "\(L.exactSetSwap): \(L.onOff(setup.exactSetSwap))",
            "\(L.freeSingleDiscard): \(L.onOff(setup.freeSingleDiscard))",
            "\(L.layOffNextTurn): \(L.onOff(setup.layOffNextTurn))",
            "\(L.hints): \(L.onOff(setup.hints))",
        ]
    }

    private static func sections(for game: Game) -> [(String, [String])] {
        let isOnline = game.remote != nil
        func name(_ seat: Int) -> String {
            isOnline && seat != 0 ? L.reportPlayer(seat + 1) : L.playerNames[seat]
        }
        func list(_ cards: [Card]) -> String {
            cards.isEmpty ? "-" : cards.map { $0.isJoker ? L.joker : $0.name }.joined(separator: " ")
        }
        func show(_ info: MeldInfo) -> String {
            "\(L.meldType(info.type)) " + info.layout.map { slot in
                slot.card.isJoker ? "[\(L.jokerAs(rankLabel(slot.rank) + slot.suit.symbol))]" : slot.card.name
            }.joined(separator: " ")
        }

        let players = game.players.map { player in
            var parts = [L.cardsAndPenalty(player.hand.count, player.score)]
            if player.opened { parts.append(L.openedBadge) }
            if !player.isHuman, !isOnline { parts.append("\(L.computerBadge), \(L.difficultyName(player.difficulty))") }
            switch player.onlineStatus {
            case .away: parts.append(L.awayBadge)
            case .computer, .bot: parts.append(L.computerBadge)
            case .human, nil: break
            }
            return "\(name(player.id)): \(parts.joined(separator: " · "))"
        }
        let about = [
            isOnline ? L.playOnline : L.reportAgainstComputer,
            "\(L.reportStarted): \(format(game.createdAt))",
            "\(L.reportLastPlayed): \(format(game.updatedAt))",
        ] + rules(GameSetup(minOpen: game.minOpen, endScore: game.endScore, jokerToHand: game.jokerToHand,
                            exactSetSwap: game.exactSetSwap, freeSingleDiscard: game.freeSingleDiscard,
                            layOffNextTurn: game.layOffNextTurn, hints: game.hints))

        var codes = game.codesByRound.reversed().map { L.reportCode($0.code.text, round: $0.round) }
        if isOnline {
            codes = [L.reportNoCodesOnline]
        } else if codes.count < game.round {
            codes.insert(L.reportCodesMissing, at: 0)
        }

        let state: String
        switch game.phase {
        case _ where game.finished: state = L.gameOver
        case .roundOver: state = L.roundOver
        case .draw: state = L.reportTurn(name(game.current), drew: false)
        case .play: state = L.reportTurn(name(game.current), drew: true)
        }
        var table = ["\(L.roundLabel(game.round)) · \(state)"] + players
        table.append("\(L.stock): \(L.reportCards(game.stock.count))")
        table.append("\(L.discardPile): \(list(game.discard))")
        table.append("\(L.reportHand): \(list(game.me.hand))")
        table += game.stagedInfo.map { "\(L.reportStaged): \(show($0))" }
        table += game.melds.map { "\(L.reportOnTable) (\(name($0.ownerID))): \(show($0.info))" }

        // Oldest first, so that it reads as a story. Online the lines are made again from the events, without names.
        let history = isOnline ? game.events.map { $0.text(you: 0, name: name) } : game.log
        return [(L.reportThisGame, about), (L.reportCodes, codes), (L.reportTable, table), (L.history, history.reversed())]
    }
}
