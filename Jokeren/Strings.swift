import Foundation

/// De taal van de app. Te kiezen in de Instellingen-app (Instellingen → Jokeren → Taal):
/// Automatisch (Nederlands als het toestel op Nederlands staat, anders Engels), Nederlands of English.
enum Language: Hashable {
    case dutch, english

    /// Sleutel in UserDefaults; dezelfde als `Key` in Settings.bundle/Root.plist.
    static let settingKey = "language"

    /// De taal die de app gebruikt.
    nonisolated(unsafe) static var current: Language = fromSettings(.standard)

    /// Leest de instelling opnieuw, bijvoorbeeld als de app terugkomt uit de Instellingen-app.
    /// Geeft `true` als de taal veranderd is.
    @discardableResult
    static func reload(_ defaults: UserDefaults = .standard) -> Bool {
        let new = fromSettings(defaults)
        guard new != current else { return false }
        current = new
        return true
    }

    /// De taal volgens de instelling: "nl", "en", of "auto" (of nog niet ingesteld) voor de toesteltaal.
    static func fromSettings(_ defaults: UserDefaults,
                             preferredLanguages: [String] = Locale.preferredLanguages) -> Language {
        switch defaults.string(forKey: settingKey) {
        case "nl": return .dutch
        case "en": return .english
        default: return fromPreferredLanguages(preferredLanguages)
        }
    }

    /// Nederlands als de eerste voorkeurstaal Nederlands is (`nl`, `nl-NL`, `nl-BE`, ...), anders Engels.
    static func fromPreferredLanguages(_ languages: [String]) -> Language {
        guard let first = languages.first?.lowercased() else { return .english }
        return first == "nl" || first.hasPrefix("nl-") || first.hasPrefix("nl_") ? .dutch : .english
    }
}

/// Alle teksten van de app in de huidige taal.
var L: Strings { Strings(language: Language.current) }

/// Alle teksten van de app, in het Nederlands en het Engels.
struct Strings {
    let language: Language

    private var nl: Bool { language == .dutch }
    private func t(_ dutch: String, _ english: String) -> String { nl ? dutch : english }

    // MARK: Kaarten

    /// Kaartnamen: A, B(oer), V(rouw), H(eer) in het Nederlands; A, J, Q, K in het Engels.
    func rank(_ rank: Int) -> String {
        switch rank {
        case 1, 14: return "A"
        case 11: return t("B", "J")
        case 12: return t("V", "Q")
        case 13: return t("H", "K")
        default: return String(rank)
        }
    }

    var aJoker: String { t("een joker", "a joker") }
    var joker: String { "Joker" }
    var jokerLabel: String { "JOKER" }
    func jokerAs(_ card: String) -> String { t("Joker als \(card)", "Joker as \(card)") }
    func meldType(_ type: MeldType) -> String {
        switch type {
        case .set: return "set"
        case .run: return t("rij", "run")
        }
    }

    // MARK: Spelers

    var playerNames: [String] { [t("Jij", "You"), "Anna", "Bram", "Cor"] }
    var you: String { playerNames[0] }

    // MARK: Spelverloop (melding onder je naam)

    var drawEitherPile: String { t("Pak een kaart van de stapel of de aflegstapel.",
                                   "Draw a card from the stock or the discard pile.") }
    func drawToOpen(_ minOpen: Int) -> String {
        t("Pak een kaart. Om uit te komen heb je \(minOpen) punten nodig.",
          "Draw a card. You need \(minOpen) points to go down.")
    }
    var useTakenCard: String { t("Gebruik deze kaart deze beurt in een combinatie.",
                                 "Use this card in a combination this turn.") }
    var playOrDiscard: String { t("Leg combinaties, leg aan of leg een kaart af.",
                                  "Lay down combinations, add to the table or discard a card.") }
    var stageOrDiscard: String { t("Leg combinaties klaar en kom uit, of leg een kaart af.",
                                   "Prepare combinations and go down, or discard a card.") }
    var invalidMeld: String {
        t("Geen geldige combinatie: 3–4 gelijke waarden in verschillende kleuren, of minstens 3 opeenvolgende van één kleur, met minstens 2 echte kaarten.",
          "Not a valid combination: 3–4 of the same rank in different suits, or at least 3 in a row of one suit, with at least 2 real cards.")
    }
    var laidDown: String { t("Gelegd.", "Laid down.") }
    func stagedEnough(_ total: Int) -> String {
        t("Klaargelegd: \(total) punten. Tik op Uitkomen.", "Prepared: \(total) points. Tap Go down.")
    }
    func stagedProgress(_ total: Int, _ minOpen: Int) -> String {
        t("Klaargelegd: \(total) van de \(minOpen) punten.", "Prepared: \(total) of \(minOpen) points.")
    }
    func needPointsToOpen(_ minOpen: Int) -> String {
        t("Je hebt minstens \(minOpen) punten nodig om uit te komen.",
          "You need at least \(minOpen) points to go down.")
    }
    var openedMessage: String { t("Uitgekomen! Je kunt nu ook aanleggen en jokers ruilen.",
                                  "You're down! You can now add to the table and swap jokers.") }
    var cardsTakenBack: String { t("Kaarten teruggenomen.", "Cards taken back.") }
    var selectOneToDiscard: String { t("Selecteer precies één kaart om af te leggen.",
                                       "Select exactly one card to discard.") }
    var mustUseTakenCard: String {
        t("Gebruik eerst de gepakte aflegkaart in een combinatie, of leg hem terug.",
          "First use the card you took from the discard pile in a combination, or put it back.")
    }
    var drawACard: String { t("Pak een kaart.", "Draw a card.") }
    func mustOpenFirst(_ minOpen: Int) -> String {
        t("Je moet eerst uitkomen (\(minOpen) punten) voordat je mag aanleggen.",
          "You have to go down first (\(minOpen) points) before you can add to the table.")
    }
    var selectCardsFirst: String { t("Selecteer eerst kaarten uit je hand.", "Select cards from your hand first.") }
    var jokerSwapped: String { t("Joker geruild! Hij zit nu in je hand.", "Joker swapped! It's in your hand now.") }
    var doesNotFit: String { t("Die kaart(en) passen niet bij deze combinatie.",
                               "Those cards don't fit this combination.") }
    var jokerSwappedMustPlace: String {
        t("Joker geruild! Leg hem deze beurt weer op tafel.", "Joker swapped! Put it back on the table this turn.")
    }
    var mustPlaceSwappedJoker: String {
        t("Leg eerst de geruilde joker weer op tafel, of draai de ruil terug.",
          "First put the swapped joker back on the table, or undo the swap.")
    }
    var addedToTable: String { t("Aangelegd.", "Added.") }

    // MARK: Verloop (log)

    func roundStarts(_ round: Int, _ starter: String) -> String {
        t("Ronde \(round) begint. \(starter) begint.", "Round \(round) starts. \(starter) goes first.")
    }
    var reshuffled: String { t("De aflegstapel is geschud en wordt de nieuwe stapel.",
                               "The discard pile has been shuffled into a new stock.") }
    var outOfCards: String { t("De kaarten zijn op.", "The cards have run out.") }
    func wentOutAndWon(_ name: String, round: Int, human: Bool) -> String {
        if nl { return "\(name) gaat uit en wint ronde \(round)." }
        return human ? "You go out and win round \(round)." : "\(name) goes out and wins round \(round)."
    }
    func tookFromDiscard(_ name: String, _ card: String, human: Bool) -> String {
        if nl { return "\(name) pakt \(card) van de aflegstapel." }
        return human ? "You take \(card) from the discard pile." : "\(name) takes \(card) from the discard pile."
    }
    func drewFromStock(_ name: String, human: Bool) -> String {
        if nl { return "\(name) pakt een kaart van de stapel." }
        return human ? "You draw a card from the stock." : "\(name) draws a card from the stock."
    }
    func youLaidMeld(_ type: MeldType, _ value: Int) -> String {
        t("Jij legt een \(meldType(type)) (\(value) punten).", "You lay down a \(meldType(type)) (\(value) points).")
    }
    func wentDown(_ name: String, _ total: Int, human: Bool) -> String {
        if nl { return "\(name) komt uit met \(total) punten." }
        return human ? "You go down with \(total) points." : "\(name) goes down with \(total) points."
    }
    func discarded(_ name: String, _ card: String, human: Bool) -> String {
        if nl { return "\(name) legt \(card) af." }
        return human ? "You discard \(card)." : "\(name) discards \(card)."
    }
    var youPutBack: String { t("Jij legt de aflegkaart terug.", "You put the discard back.") }
    func swappedJoker(_ name: String, human: Bool) -> String {
        if nl { return "\(name) ruilt een joker in." }
        return human ? "You swap a joker." : "\(name) swaps a joker."
    }
    func putJokerBack(_ name: String, human: Bool) -> String {
        if nl { return "\(name) legt de joker terug." }
        return human ? "You put the joker back." : "\(name) puts the joker back."
    }
    func addedCards(_ name: String, _ cards: String, human: Bool) -> String {
        if nl { return "\(name) legt \(cards) aan." }
        return human ? "You add \(cards) to the table." : "\(name) adds \(cards) to the table."
    }
    func laidMelds(_ name: String, _ count: Int) -> String {
        if nl { return "\(name) legt \(count) combinatie\(count > 1 ? "s" : "")." }
        return "\(name) lays down \(count) combination\(count > 1 ? "s" : "")."
    }

    // MARK: Speltafel

    var appTitle: String { "Jokeren" }
    func roundLabel(_ round: Int) -> String { t("ronde \(round)", "round \(round)") }
    var newGame: String { t("Nieuw spel", "New game") }
    var history: String { t("Verloop", "History") }
    var rulesTitle: String { t("Spelregels", "Rules") }
    func cardsAndPenalty(_ cards: Int, _ score: Int) -> String {
        t("\(cards) kaarten · \(score) strafp.", "\(cards) cards · \(score) pen.")
    }
    var openedBadge: String { t("uit", "down") }
    var stock: String { t("Stapel", "Stock") }
    func stockAccessibility(_ count: Int) -> String { t("Stapel, \(count) kaarten", "Stock, \(count) cards") }
    var discardPile: String { t("Aflegstapel", "Discard pile") }
    var noMeldsYet: String { t("Nog geen combinaties op tafel.", "No combinations on the table yet.") }
    var openedInfo: String { t("uitgekomen", "down") }
    func penaltyPoints(_ score: Int) -> String { t("\(score) strafpunten", "\(score) penalty points") }
    func selectionInfo(_ type: MeldType, _ value: Int) -> String {
        t("selectie: \(meldType(type)) van \(value) p.", "selection: \(meldType(type)) worth \(value) pts")
    }
    func stagedTitle(_ value: Int) -> String { t("Klaargelegd · \(value) p.", "Prepared · \(value) pts") }
    func stagedTotal(_ total: Int, _ minOpen: Int) -> String { t("Totaal \(total) / \(minOpen)", "Total \(total) / \(minOpen)") }
    func meldTitle(_ owner: String, _ type: MeldType) -> String { "\(owner) · \(meldType(type))" }

    // MARK: Jokerkeuze

    var chooseJokerTitle: String { t("Welke kaart is de joker?", "Which card is the joker?") }
    func chooseJokersTitle(_ count: Int) -> String {
        count == 1 ? chooseJokerTitle : t("Welke kaarten zijn de jokers?", "Which cards are the jokers?")
    }
    /// Een keuze in de dialoog, bijvoorbeeld "Joker als A♥ · 33 p." of "Jokers als 4♠ en 5♠ · 26 p.".
    func jokerOption(_ cards: [String], value: Int) -> String {
        let list = cards.count <= 1 ? (cards.first ?? "")
            : cards.dropLast().joined(separator: ", ") + t(" en ", " and ") + cards.last!
        let head = cards.count == 1 ? jokerAs(list) : t("Jokers als \(list)", "Jokers as \(list)")
        return head + t(" · \(value) p.", " · \(value) pts")
    }
    var cancel: String { t("Annuleer", "Cancel") }
    func pointsShort(_ value: Int) -> String { t("\(value) p.", "\(value) pts") }

    // MARK: Knoppen

    var layMeld: String { t("Leg combinatie", "Lay down") }
    var goDown: String { t("Uitkomen", "Go down") }
    var takeBack: String { t("Terugnemen", "Take back") }
    var discard: String { t("Afleggen", "Discard") }
    var putDiscardBack: String { t("Aflegkaart terug", "Put card back") }
    var undoSwap: String { t("Ruil terug", "Undo swap") }
    var sort: String { t("Sorteer", "Sort") }
    var bySuit: String { t("Op kleur", "By suit") }
    var byRank: String { t("Op waarde", "By rank") }
    var done: String { t("Klaar", "Done") }
    var languageSetting: String { t("Taal", "Language") }
    var changeLanguageInSettings: String { t("Taal wijzigen in Instellingen", "Change language in Settings") }

    // MARK: Nieuw spel

    var setupIntro: String {
        t("Speel Jokeren tegen de computer. Leg sets en rijen, gebruik de jokers slim en probeer als eerste al je kaarten kwijt te raken.",
          "Play Jokeren against the computer. Lay down sets and runs, use the jokers wisely and try to be the first to get rid of all your cards.")
    }
    var ruleSet: String { t("Regels", "Rules set") }
    var gameSection: String { t("Spel", "Game") }
    var jokerToHand: String { t("Neem joker op hand", "Take joker into hand") }
    var jokerToHandFooter: String {
        t("Aan: een joker die je van tafel ruilt, mag je houden. Uit: je moet hem dezelfde beurt weer op tafel leggen.",
          "On: a joker you swap from the table is yours to keep. Off: you must put it back on the table the same turn.")
    }
    var exactSetSwap: String { t("Zet joker alleen tegen gekozen kleur in", "Use joker only for chosen suit") }
    var exactSetSwapFooter: String {
        t("Aan: een joker in een set ruil je alleen tegen de kaart die hij voorstelt. Uit: elke kleur die nog in de set ontbreekt, mag.",
          "On: a joker in a set can only be swapped for the card it stands for. Off: any suit still missing from the set will do.")
    }
    var savedRuleSets: String { t("Opgeslagen sets", "Saved rule sets") }
    var savedRuleSetsFooter: String {
        t("Tik op een set om die regels te gebruiken. Veeg naar links om een set te verwijderen.",
          "Tap a set to use its rules. Swipe left to delete a set.")
    }
    var saveRuleSet: String { t("Huidige regels opslaan…", "Save current rules…") }
    var saveRuleSetTitle: String { t("Regels opslaan", "Save rules") }
    var saveRuleSetMessage: String {
        t("Geef deze regels een naam. Een set met dezelfde naam wordt vervangen.",
          "Give these rules a name. A set with the same name is replaced.")
    }
    var ruleSetName: String { t("Naam", "Name") }
    var save: String { t("Opslaan", "Save") }
    var appliesNextGame: String {
        t("Deze opties gelden vanaf het volgende spel.", "These options apply from the next game.")
    }
    /// Korte samenvatting onder de knop Regels bij Nieuw spel.
    func optionsSummary(_ setup: GameSetup) -> String {
        let end = setup.endScore == 0 ? oneRound : penaltyLimit(setup.endScore)
        let joker = setup.jokerToHand ? t("joker op hand", "joker into hand") : t("joker terug op tafel", "joker back on table")
        var parts = [t("Uitkomen vanaf \(setup.minOpen)", "Go down from \(setup.minOpen)"), end, joker]
        if setup.exactSetSwap { parts.append(t("joker alleen gekozen kleur", "joker only chosen suit")) }
        return parts.joined(separator: " · ")
    }
    var opponents: String { t("Tegenstanders", "Opponents") }
    var difficulty: String { t("Moeilijkheid", "Difficulty") }
    func difficultyName(_ level: Difficulty) -> String {
        switch level {
        case .easy: return t("Makkelijk", "Easy")
        case .normal: return t("Normaal", "Normal")
        case .hard: return t("Moeilijk", "Hard")
        }
    }
    var openFrom: String { t("Uitkomen vanaf", "Go down from") }
    func points(_ n: Int) -> String { t("\(n) punten", "\(n) points") }
    var gameEndsAt: String { t("Spel eindigt bij", "Game ends at") }
    func penaltyLimit(_ n: Int) -> String { t("\(n) strafpunten", "\(n) penalty points") }
    var oneRound: String { t("1 ronde", "1 round") }
    var start: String { "Start" }
    var display: String { t("Weergave", "Display") }
    var displaySize: String { t("Grootte van kaarten en tekst", "Card and text size") }
    func displaySizeName(_ size: DisplaySize) -> String {
        switch size {
        case .normal: return t("Normaal", "Normal")
        case .large: return t("Groot", "Large")
        case .extraLarge: return t("Extra groot", "Extra large")
        }
    }
    var displaySizeFooter: String {
        t("Maakt de kaarten en teksten groter. Je kunt dit ook midden in een spel aanpassen.",
          "Makes cards and text bigger. You can also change this in the middle of a game.")
    }
    var cardBack: String { t("Achterkant van de kaarten", "Card back") }
    func cardBackName(_ style: CardBackStyle) -> String {
        switch style {
        case .classic: return t("Bordeaux", "Burgundy")
        case .diamonds: return t("Ruitjes", "Diamonds")
        case .jokerStar: return t("Jokerster", "Joker star")
        case .candyStripe: return t("Zuurstok", "Candy stripe")
        case .dots: return t("Stippen", "Dots")
        case .artDeco: return "Art deco"
        case .waves: return t("Golven", "Waves")
        case .starryNight: return t("Sterrennacht", "Starry night")
        }
    }

    // MARK: Uitslag

    var gameOver: String { t("Spel voorbij", "Game over") }
    var roundOver: String { t("Ronde voorbij", "Round over") }
    var nextRound: String { t("Volgende ronde", "Next round") }
    var player: String { t("Speler", "Player") }
    var thisRound: String { t("Deze ronde", "This round") }
    var total: String { t("Totaal", "Total") }
    func wentOut(_ name: String, human: Bool) -> String {
        if human { return t("Jij gaat uit!", "You go out!") }
        return t("\(name) gaat uit!", "\(name) goes out!")
    }
    func winsGame(_ names: [String], humanAlone: Bool) -> String {
        if names.count > 1 {
            return t(names.joined(separator: " en ") + " winnen het spel!",
                     names.joined(separator: " and ") + " win the game!")
        }
        if humanAlone { return t("Jij wint het spel!", "You win the game!") }
        return t("\(names.first ?? "") wint het spel!", "\(names.first ?? "") wins the game!")
    }

    // MARK: Online spelen

    var playOnline: String { t("Online spelen", "Play online") }
    var playOnlineFooter: String {
        t("Speel tegelijk aan één tafel met andere spelers. Valt iemand weg, dan speelt de computer zijn plaats verder tot hij terug is.",
          "Play at one table together with other players. If someone drops out, the computer plays for them until they're back.")
    }
    var yourName: String { t("Je naam", "Your name") }
    var serverAddress: String { t("Serveradres", "Server address") }
    var serverFooter: String {
        t("In de simulator: ws://localhost:8080. Op een iPhone: het adres van de computer waarop de server draait, bijvoorbeeld ws://192.168.1.10:8080.",
          "In the simulator: ws://localhost:8080. On an iPhone: the address of the computer running the server, for example ws://192.168.1.10:8080.")
    }
    var createTable: String { t("Tafel maken", "Create table") }
    var createTableFooter: String {
        t("Je krijgt een code van 4 letters die je aan de andere spelers geeft. De regels van dit toestel gelden.",
          "You get a 4-letter code to give to the other players. The rules on this device apply.")
    }
    var joinTable: String { t("Meedoen", "Join") }
    var tableCode: String { t("Code van de tafel", "Table code") }
    func rejoinTable(_ code: String) -> String { t("Terug naar tafel \(code)", "Back to table \(code)") }
    var table: String { t("Tafel", "Table") }
    func tableCodeLabel(_ code: String) -> String { t("Tafel \(code)", "Table \(code)") }
    var shareCodeHint: String {
        t("Geef deze code aan de andere spelers. Zij kiezen Online spelen → Meedoen.",
          "Give this code to the other players. They choose Play online → Join.")
    }
    var playersAtTable: String { t("Spelers aan tafel", "Players at the table") }
    var addComputers: String { t("Computers erbij", "Add computers") }
    func waitingForHost(_ name: String) -> String { t("Wachten tot \(name) het spel start…", "Waiting for \(name) to start the game…") }
    var needTwoPlayers: String { t("Je hebt minstens 2 spelers nodig (mensen of computers).", "You need at least 2 players (people or computers).") }
    var leaveTable: String { t("Tafel verlaten", "Leave table") }
    var connecting: String { t("Verbinden…", "Connecting…") }
    var reconnecting: String { t("Verbinding verbroken. Opnieuw verbinden…", "Connection lost. Reconnecting…") }
    func cannotConnect(_ detail: String) -> String { t("Geen verbinding met de server: \(detail)", "Can't reach the server: \(detail)") }
    var hostBadge: String { t("start het spel", "starts the game") }
    var computerBadge: String { t("computer", "computer") }
    var awayBadge: String { t("verbinding weg…", "connection lost…") }
    func computerPlaysFor(_ name: String) -> String { t("Computer speelt voor \(name)", "Computer plays for \(name)") }
    var computerFinishesYourTurn: String {
        t("Welkom terug! De computer maakt je beurt af; daarna speel je weer zelf.",
          "Welcome back! The computer finishes your turn; then it's yours again.")
    }
    func turnOf(_ name: String) -> String { t("\(name) is aan de beurt.", "It's \(name)'s turn.") }
    var waitingForOthers: String { t("Wachten op de andere spelers…", "Waiting for the other players…") }

    // Verloop van een online spel
    func joinedTable(_ name: String, human: Bool) -> String {
        if nl { return "\(name) \(human ? "zit" : "komt") aan tafel." }
        return human ? "You join the table." : "\(name) joins the table."
    }
    func lostConnection(_ name: String) -> String {
        t("\(name) heeft geen verbinding meer.", "\(name) lost the connection.")
    }
    func computerTakesOver(_ name: String) -> String {
        t("De computer speelt voor \(name) tot die terug is.", "The computer plays for \(name) until they're back.")
    }
    func playerIsBack(_ name: String, human: Bool) -> String {
        if nl { return "\(name) \(human ? "bent" : "is") weer terug." }
        return human ? "You're back." : "\(name) is back."
    }
    func laidMeld(_ name: String, _ type: MeldType, _ value: Int) -> String {
        t("\(name) legt een \(meldType(type)) (\(value) punten).", "\(name) lays down a \(meldType(type)) (\(value) points).")
    }
    func putDiscardBackLog(_ name: String) -> String {
        t("\(name) legt de aflegkaart terug.", "\(name) puts the discard back.")
    }

    /// Een foutcode van de server als tekst.
    func onlineError(_ code: String, minOpen: Int) -> String {
        switch code {
        case "invalidMeld": return invalidMeld
        case "needPointsToOpen": return needPointsToOpen(minOpen)
        case "mustUseTakenCard": return mustUseTakenCard
        case "mustOpenFirst": return mustOpenFirst(minOpen)
        case "doesNotFit": return doesNotFit
        case "mustPlaceSwappedJoker": return mustPlaceSwappedJoker
        case "selectCardsFirst": return selectCardsFirst
        case "notYourTurn": return t("Je bent niet aan de beurt.", "It's not your turn.")
        case "roomNotFound": return t("Geen tafel met deze code.", "No table with this code.")
        case "roomFull": return t("Deze tafel is vol (4 spelers).", "This table is full (4 players).")
        case "gameStarted": return t("Het spel aan deze tafel is al begonnen.", "The game at this table has already started.")
        case "badToken": return t("Je plaats aan deze tafel bestaat niet meer.", "Your seat at this table no longer exists.")
        case "needTwoPlayers": return needTwoPlayers
        case "computerPlaying": return computerFinishesYourTurn
        default: return t("Dat kan nu niet (\(code)).", "You can't do that now (\(code)).")
        }
    }

    // MARK: Spelregels

    func rules(minOpen: Int, jokerToHand: Bool = true, exactSetSwap: Bool = false) -> [(title: String, text: String)] {
        var keepNL = jokerToHand ? "De joker neem je op hand." : "De joker moet je nog dezelfde beurt weer op tafel leggen."
        var keepEN = jokerToHand ? "The joker goes into your hand." : "You must put the joker back on the table the same turn."
        keepNL += exactSetSwap ? " Een joker in een set ruil je alleen tegen de kleur die hij voorstelt."
            : " Een joker in een set ruil je tegen elke kleur die nog in de set ontbreekt."
        keepEN += exactSetSwap ? " A joker in a set can only be swapped for the suit it stands for."
            : " A joker in a set can be swapped for any suit still missing from the set."
        return nl ? [
            ("Kaarten", "Twee spellen van 52 kaarten plus 4 jokers (108 kaarten). Iedere speler krijgt 13 kaarten; één kaart gaat open op de aflegstapel."),
            ("Je beurt", "Pak de bovenste kaart van de stapel óf de bovenste aflegkaart. Een aflegkaart moet je in dezelfde beurt in een combinatie gebruiken. Daarna mag je kaarten uitleggen en tot slot leg je één kaart af."),
            ("Combinaties", "Een set: 3 of 4 kaarten van dezelfde waarde in verschillende kleuren. Een rij: minstens 3 opeenvolgende kaarten van dezelfde kleur. De aas telt laag (A-2-3) of hoog (V-H-A), niet rond."),
            ("Jokers", "Een joker vervangt elke kaart. Elke combinatie bevat minstens twee echte kaarten."),
            ("Uitkomen", "De eerste keer dat je uitlegt, moeten je combinaties samen minstens \(minOpen) punten waard zijn. Aas 11 (1 in A-2-3), plaatjes 10, overige de kaartwaarde, joker de waarde van de kaart die hij vervangt."),
            ("Aanleggen en ruilen", "Ben je uitgekomen, dan mag je aanleggen bij alle combinaties op tafel, en een joker ruilen tegen de echte kaart die hij voorstelt: selecteer de kaart en tik op de joker. \(keepNL)"),
            ("Punten", "Wie als eerste geen kaarten meer heeft, wint de ronde. De anderen krijgen strafpunten voor hun hand: joker 25, aas 11, plaatjes 10, overige de kaartwaarde. Wie aan het eind de minste strafpunten heeft, wint."),
        ] : [
            ("Cards", "Two decks of 52 cards plus 4 jokers (108 cards). Each player gets 13 cards; one card is turned face up on the discard pile."),
            ("Your turn", "Draw the top card of the stock or the top card of the discard pile. A card from the discard pile must be used in a combination the same turn. Then you may lay down cards, and finally you discard one card."),
            ("Combinations", "A set: 3 or 4 cards of the same rank in different suits. A run: at least 3 consecutive cards of the same suit. The ace counts low (A-2-3) or high (Q-K-A), but not around the corner."),
            ("Jokers", "A joker can replace any card. Every combination contains at least two real cards."),
            ("Going down", "The first time you lay down, your combinations together must be worth at least \(minOpen) points. Ace 11 (1 in A-2-3), face cards 10, other cards their number, a joker the value of the card it replaces."),
            ("Adding and swapping", "Once you are down, you may add cards to any combination on the table, and swap a joker for the real card it stands for: select the card and tap the joker. \(keepEN)"),
            ("Scoring", "The first player with no cards left wins the round. The others get penalty points for their hand: joker 25, ace 11, face cards 10, other cards their number. The player with the fewest penalty points at the end wins."),
        ]
    }
}
