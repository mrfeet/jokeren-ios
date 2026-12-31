import Foundation

/// The language of the app. Can be chosen in the Settings app (Settings → Potje Jokeren → Language):
/// Automatic (Dutch if the device is set to Dutch, otherwise English), Nederlands or English.
enum Language: Hashable {
    case dutch, english

    /// Key in UserDefaults; the same as `Key` in Settings.bundle/Root.plist.
    static let settingKey = "language"

    /// The language the app uses.
    nonisolated(unsafe) static var current: Language = fromSettings(.standard)

    /// Reads the setting again, for example when the app returns from the Settings app.
    /// Returns `true` if the language has changed.
    @discardableResult
    static func reload(_ defaults: UserDefaults = .standard) -> Bool {
        let new = fromSettings(defaults)
        guard new != current else { return false }
        current = new
        return true
    }

    /// The language according to the setting: "nl", "en", or "auto" (or not set yet) for the device language.
    static func fromSettings(_ defaults: UserDefaults,
                             preferredLanguages: [String] = Locale.preferredLanguages) -> Language {
        switch defaults.string(forKey: settingKey) {
        case "nl": return .dutch
        case "en": return .english
        default: return fromPreferredLanguages(preferredLanguages)
        }
    }

    /// For dates and times in the language of the app.
    var locale: Locale { Locale(identifier: self == .dutch ? "nl_NL" : "en_US") }

    /// The language of the Voice assistance voice.
    var speechCode: String { self == .dutch ? "nl-NL" : "en-US" }

    /// Dutch if the first preferred language is Dutch (`nl`, `nl-NL`, `nl-BE`, ...), otherwise English.
    static func fromPreferredLanguages(_ languages: [String]) -> Language {
        guard let first = languages.first?.lowercased() else { return .english }
        return first == "nl" || first.hasPrefix("nl-") || first.hasPrefix("nl_") ? .dutch : .english
    }
}

/// All texts of the app in the current language.
var L: Strings { Strings(language: Language.current) }

/// All texts of the app, in Dutch and English.
struct Strings {
    let language: Language

    private var nl: Bool { language == .dutch }
    private func t(_ dutch: String, _ english: String) -> String { nl ? dutch : english }

    // MARK: Cards

    /// Card names: A, B(oer), V(rouw), H(eer) in Dutch; A, J, Q, K in English.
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

    // MARK: Players

    var playerNames: [String] { [t("Jij", "You"), "Anna", "Bram", "Cor"] }
    var you: String { playerNames[0] }

    // MARK: Game flow (message under your name)

    var drawEitherPile: String { t("Pak een kaart van de stapel of de aflegstapel.",
                                   "Draw a card from the stock or the discard pile.") }
    func drawToOpen(_ minOpen: Int) -> String {
        t("Pak een kaart. Om uit te komen heb je \(minOpen) punten nodig.",
          "Draw a card. You need \(minOpen) points to go down.")
    }
    /// Short: on a phone with large cards only two lines fit above your hand.
    var drawFreeDiscard: String { t("Pak een kaart. De losse aflegkaart mag je houden.",
                                    "Draw a card. You may keep the single discard.") }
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
    /// Like every message: at most two lines on a phone with large cards.
    func openedMessage(layOffNextTurn: Bool) -> String {
        layOffNextTurn
            ? t("Uitgekomen! Aanleggen bij anderen en hun jokers ruilen mag vanaf je volgende beurt.",
                "You're down! Add to others' combinations and swap their jokers from your next turn.")
            : t("Uitgekomen! Je kunt nu ook aanleggen en jokers ruilen.",
                "You're down! You can now add to the table and swap jokers.")
    }
    var cardsTakenBack: String { t("Kaarten teruggenomen.", "Cards taken back.") }
    var discardedWithoutOpening: String {
        t("Je bent niet uitgekomen. Je klaargelegde kaarten zitten weer in je hand.",
          "You didn't go down. Your prepared cards are back in your hand.")
    }
    var openFirstTitle: String { t("Je bent nog niet uitgekomen", "You haven't gone down yet") }
    func openFirstMessage(_ total: Int) -> String {
        t("Je hebt \(total) punten klaarliggen, genoeg om uit te komen. Leg je nu af, dan gaan die kaarten terug naar je hand.",
          "You have \(total) points prepared, enough to go down. If you discard now, those cards go back to your hand.")
    }
    var discardAnyway: String { t("Toch afleggen", "Discard anyway") }
    var selectOneToDiscard: String { t("Selecteer precies één kaart om af te leggen.",
                                       "Select exactly one card to discard.") }
    var mustUseTakenCard: String {
        t("Gebruik eerst de gepakte aflegkaart in een combinatie, of leg hem terug.",
          "First use the card you took from the discard pile in a combination, or put it back.")
    }
    var mustDiscardOther: String {
        t("Je pakte deze kaart net van de aflegstapel. Leg een andere kaart af, of leg hem terug.",
          "You just took this card from the discard pile. Discard another card, or put it back.")
    }
    var mustKeepCard: String {
        t("Houd één kaart over: je wint de ronde door je laatste kaart af te leggen.",
          "Keep one card: you win the round by discarding your last card.")
    }
    var waitForFirstTurns: String {
        t("Houd twee kaarten over: je mag pas winnen als iedereen aan de beurt is geweest.",
          "Keep two cards: you can't win until everyone has had a turn.")
    }
    var drawACard: String { t("Pak een kaart.", "Draw a card.") }
    func mustOpenFirst(_ minOpen: Int) -> String {
        t("Je moet eerst uitkomen (\(minOpen) punten) voordat je mag aanleggen.",
          "You have to go down first (\(minOpen) points) before you can add to the table.")
    }
    var waitToLayOff: String {
        t("Je bent net uitgekomen. Aanleggen bij anderen mag vanaf je volgende beurt.",
          "You just went down. You can add to others' combinations from your next turn.")
    }
    var waitToSwap: String {
        t("Je bent net uitgekomen. Jokers van anderen ruilen mag vanaf je volgende beurt.",
          "You just went down. You can swap others' jokers from your next turn.")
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

    // MARK: History (log)

    func roundStarts(_ round: Int, _ starter: String) -> String {
        t("Ronde \(round) begint. \(starter) begint.", "Round \(round) starts. \(starter) goes first.")
    }
    var reshuffled: String { t("De aflegstapel is geschud en wordt de nieuwe stapel.",
                               "The discard pile has been shuffled into a new stock.") }
    var outOfCards: String { t("De kaarten zijn op.", "The cards have run out.") }
    var stuck: String { t("Niemand kan nog uitgaan.", "No one can go out anymore.") }
    var stuckExplanation: String {
        t("Iedereen heeft nog maar één of twee kaarten en er past niets meer op tafel. Wat je nog in je hand hebt, telt als strafpunten.",
          "Everyone has only one or two cards left and nothing fits on the table anymore. What is still in your hand counts as penalty points.")
    }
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

    // MARK: Game table

    var appTitle: String { "Potje Jokeren" }
    func roundLabel(_ round: Int) -> String { t("ronde \(round)", "round \(round)") }
    var newGame: String { t("Nieuw spel", "New game") }
    var history: String { t("Verloop", "History") }
    var rulesTitle: String { t("Spelregels", "Rules") }
    func cardsAndPenalty(_ cards: Int, _ score: Int) -> String {
        t("\(cards) kaarten · \(score) strafp.", "\(cards) cards · \(score) pen.")
    }
    var openedBadge: String { t("uitgekomen", "down") }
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

    // MARK: Joker choice

    var chooseJokerTitle: String { t("Welke kaart is de joker?", "Which card is the joker?") }
    func chooseJokersTitle(_ count: Int) -> String {
        count == 1 ? chooseJokerTitle : t("Welke kaarten zijn de jokers?", "Which cards are the jokers?")
    }
    /// A choice in the dialog, for example "Joker as A♥ · 33 p." or "Jokers as 4♠ and 5♠ · 26 p.".
    func jokerOption(_ cards: [String], value: Int) -> String {
        let list = cards.count <= 1 ? (cards.first ?? "")
            : cards.dropLast().joined(separator: ", ") + t(" en ", " and ") + cards.last!
        let head = cards.count == 1 ? jokerAs(list) : t("Jokers als \(list)", "Jokers as \(list)")
        return head + t(" · \(value) p.", " · \(value) pts")
    }
    var cancel: String { t("Annuleer", "Cancel") }
    func pointsShort(_ value: Int) -> String { t("\(value) p.", "\(value) pts") }

    // MARK: Buttons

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

    // MARK: Overview of games

    var gamesTitle: String { t("Spellen", "Games") }
    var runningGames: String { t("Lopende spellen", "Games in progress") }
    var finishedGames: String { t("Afgelopen spellen", "Finished games") }
    var noGamesYet: String {
        t("Je hebt nog geen spellen. Begin een nieuw spel tegen de computer of speel online.",
          "You don't have any games yet. Start a new game against the computer or play online.")
    }
    var yourTurn: String { t("Jij bent aan de beurt", "Your turn") }
    func waitingFor(_ name: String) -> String { t("\(name) is aan de beurt", "\(name)'s turn") }
    var youWon: String { t("Gewonnen", "Won") }
    var youLost: String { t("Verloren", "Lost") }
    /// "Tegen Anna en Bram" / "Against Anna and Bram".
    func against(_ names: [String]) -> String {
        let list = nameList(names)
        return t("Tegen \(list)", "Against \(list)")
    }
    /// "Anna, Bram en Cas" / "Anna, Bram and Cas".
    private func nameList(_ names: [String]) -> String {
        names.count <= 1 ? (names.first ?? "")
            : names.dropLast().joined(separator: ", ") + t(" en ", " and ") + names.last!
    }
    func startedOn(_ date: String) -> String { t("begonnen \(date)", "started \(date)") }
    var delete: String { t("Verwijder", "Delete") }
    var backToGames: String { t("Naar overzicht", "All games") }
    var finalStandings: String { t("Eindstand", "Final standings") }
    var penaltyPointsHeader: String { t("Strafpunten", "Penalty points") }
    var finishedGameFooter: String {
        t("Dit spel is afgelopen en kan niet verder gespeeld worden.", "This game is over and can't be continued.")
    }

    // MARK: New game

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
    var freeSingleDiscard: String { t("Losse aflegkaart vrij pakken", "Take single discard freely") }
    var freeSingleDiscardFooter: String {
        t("Aan: zolang er één kaart op de aflegstapel ligt, mag je die pakken zonder hem te gebruiken. Dat vervalt voor iedereen zodra iemand een kaart van de stapel pakt, tot de volgende ronde. Uit: een aflegkaart moet je altijd meteen gebruiken.",
          "On: while there is a single card on the discard pile, you may take it without using it. This ends for everyone once someone draws from the stock, until the next round. Off: a card from the discard pile must always be used right away.")
    }
    var layOffNextTurn: String { t("Bij anderen aanleggen en ruilen vanaf volgende beurt",
                                  "Add to and swap with others from next turn") }
    var hints: String { t("Hints", "Hints") }
    var hintsFooter: String {
        t("Aan: alleen combinaties waar je gekozen kaart bij past lichten op, en doe je 20 seconden niets, dan wiebelt wat je kunt doen. Uit: alle combinaties lichten op.",
          "On: only combinations your selected card fits light up, and if you do nothing for 20 seconds, whatever you can do wiggles. Off: all combinations light up.")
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
    /// Short summary under the Rules set button on New game.
    func optionsSummary(_ setup: GameSetup) -> String {
        let end = setup.endScore == 0 ? oneRound : penaltyLimit(setup.endScore)
        let joker = setup.jokerToHand ? t("joker op hand", "joker into hand") : t("joker terug op tafel", "joker back on table")
        var parts = [t("Uitkomen vanaf \(setup.minOpen)", "Go down from \(setup.minOpen)"), end, joker]
        if setup.exactSetSwap { parts.append(t("joker alleen gekozen kleur", "joker only chosen suit")) }
        if setup.freeSingleDiscard { parts.append(t("losse aflegkaart vrij", "single discard free")) }
        if !setup.layOffNextTurn { parts.append(t("direct aanleggen en ruilen", "add and swap right away")) }
        if !setup.hints { parts.append(t("zonder hints", "no hints")) }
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
    var moreOptions: String { t("Meer opties", "More options") }
    var display: String { t("Weergave", "Display") }
    var settings: String { t("Instellingen", "Settings") }
    var displaySize: String { t("Grootte van kaarten en tekst", "Card and text size") }
    func displaySizeName(_ size: DisplaySize) -> String {
        switch size {
        case .normal: return t("Normaal", "Normal")
        case .large: return t("Groot", "Large")
        case .extraLarge: return t("Extra groot", "Extra large")
        }
    }
    var displaySizeFooter: String {
        t("Maakt de kaarten en teksten groter. Geldt voor alle spellen; je kunt het ook midden in een spel aanpassen.",
          "Makes cards and text bigger. Applies to all games; you can also change it in the middle of a game.")
    }
    var cardAnimations: String { t("Kaartanimaties", "Card animations") }
    func cardAnimationName(_ speed: CardAnimation) -> String {
        switch speed {
        case .none: return t("Geen", "None")
        case .slow: return t("Langzaam", "Slow")
        case .fast: return t("Snel", "Fast")
        }
    }
    var cardAnimationsFooter: String {
        t("Laat zien hoe kaarten van en naar de stapels, de tafel en de handen gaan. Staat Verminder beweging van iOS aan, dan bewegen de kaarten niet.",
          "Shows cards moving to and from the piles, the table and the hands. Cards don't move when Reduce Motion is on in iOS.")
    }
    var speechAssistance: String { t("Spraakassistentie", "Voice assistance") }
    var speechAssistanceFooter: String {
        t("Leest voor wie er aan de beurt is en wat er boven je kaarten staat, ook als je telefoon op stil staat.",
          "Reads aloud whose turn it is and the text above your cards, even when your phone is on silent.")
    }
    var voice: String { t("Stem", "Voice") }
    var automaticVoice: String { t("Automatisch", "Automatic") }
    /// For example "Nederlands (België) · vrouw · verbeterd".
    func voiceDetail(_ voice: VoiceChoice) -> String {
        var parts = [language.locale.localizedString(forIdentifier: voice.region) ?? voice.region]
        switch voice.gender {
        case .male: parts.append(t("man", "male"))
        case .female: parts.append(t("vrouw", "female"))
        default: break
        }
        switch voice.quality {
        case .enhanced: parts.append(t("verbeterd", "enhanced"))
        case .premium: parts.append("premium")
        default: break
        }
        return parts.joined(separator: " · ")
    }
    var voiceFooter: String {
        t("Tik op een stem om hem te kiezen en te horen. De stem die je in iOS zelf kiest, geldt niet voor deze app.\n\nMeer of betere stemmen download je in de Instellingen-app: Toegankelijkheid → \(voiceMenu) → Stemmen. Zie je Stemmen niet, zet daar dan eerst Spreek selectie uit aan. Daarna staan ze in deze lijst. Siri-stemmen geeft iOS niet vrij voor apps.",
          "Tap a voice to choose and hear it. The voice you choose in iOS itself doesn't apply to this app.\n\nTo download more or better voices, open the Settings app: Accessibility → \(voiceMenu) → Voices. If you don't see Voices, turn on Speak Selection there first. They then appear in this list. iOS doesn't make Siri voices available to apps.")
    }
    /// Where iOS keeps the voices; the menu has a different name since iOS 26.
    private var voiceMenu: String {
        if #available(iOS 26, *) { return t("Lezen en spreken", "Read & Speak") }
        return t("Gesproken materiaal", "Spoken Content")
    }

    // MARK: Voice assistance

    /// Without names: you, or the number of the opponent (from left to right).
    func spokenTurn(seat: Int) -> String {
        guard seat > 0 else { return t("Jij bent aan de beurt.", "It's your turn.") }
        let dutchNumbers = ["één", "twee", "drie"], englishNumbers = ["one", "two", "three"]
        let number = dutchNumbers.indices.contains(seat - 1) ? t(dutchNumbers[seat - 1], englishNumbers[seat - 1]) : "\(seat)"
        return t("Speler \(number) is aan de beurt.", "It's player \(number)'s turn.")
    }
    /// A text from the screen the way you say it: "3–4" becomes "3 tot 4" and "kaart(en)" becomes "kaarten".
    func spoken(_ text: String) -> String {
        text.replacingOccurrences(of: "(\\d)–(\\d)", with: t("$1 tot $2", "$1 to $2"), options: .regularExpression)
            .replacingOccurrences(of: "(\\p{L})\\((\\p{L}+)\\)", with: "$1$2", options: .regularExpression)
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

    #if DEBUG
    // MARK: Round code (only in debug builds)

    func roundCode(_ code: String) -> String { "Code \(code)" }
    func roundCode(_ code: String, round: Int) -> String { t("Ronde \(round): \(code)", "Round \(round): \(code)") }
    var copyCode: String { t("Kopieer de code", "Copy the code") }
    var copied: String { t("Gekopieerd", "Copied") }
    var codeSection: String { t("Code (alleen debug)", "Code (debug only)") }
    var codePlaceholder: String { t("Leeg = willekeurig", "Empty = random") }
    var codeFooter: String {
        t("Vul de code van een ronde in om met dezelfde geschudde kaarten te spelen.",
          "Enter the code of a round to play with the same shuffled cards.")
    }
    var codeInvalid: String {
        t("Deze code klopt niet. Een code ziet eruit als K7F2QX-3-1.",
          "This code is not valid. A code looks like K7F2QX-3-1.")
    }
    func codeValid(players: Int, starter: Int) -> String {
        let you = starter == 0
        return t("\(players) spelers, \(you ? "jij begint" : playerNames[starter] + " begint"). De code bepaalt het aantal tegenstanders.",
                 "\(players) players, \(you ? "you go" : playerNames[starter] + " goes") first. The code sets the number of opponents.")
    }

    // MARK: Replaying a report (only in debug builds)

    var replayReport: String { t("Melding naspelen…", "Replay a report…") }
    var replayFooter: String {
        t("Kies het tekstbestand van Probleem melden om dat spel zet voor zet na te spelen.",
          "Choose the text file from Report a problem to replay that game move by move.")
    }
    var replayNothing: String {
        t("In dit bestand staan geen zetten om na te spelen.", "This file has no moves to replay.")
    }
    func replayPosition(_ step: Int, of count: Int) -> String { t("Zet \(step) van \(count)", "Move \(step) of \(count)") }
    func replayNext(_ move: String) -> String { t("Hierna: \(move)", "Next: \(move)") }
    var replayComputers: String { t("De computer speelt…", "The computer is playing…") }
    func replayDone(checked: Bool) -> String {
        checked ? t("Einde: de stand is dezelfde als in de melding.", "End: the state is the same as in the report.")
            : t("Einde van de zetten in de melding.", "End of the moves in the report.")
    }
    func replayDiffers(_ step: Int) -> String {
        t("Loopt vanaf zet \(step) anders dan in de melding.", "Differs from the report from move \(step).")
    }
    func replayStopped(_ step: Int) -> String {
        t("Zet \(step) kan hier niet, dus het naspelen stopt.", "Move \(step) isn't possible here, so the replay stops.")
    }
    func replayVersion(_ report: String, here: String) -> String {
        t("De melding komt uit versie \(report); dit is \(here).", "The report is from version \(report); this is \(here).")
    }
    var replayBack: String { t("Zet terug", "Move back") }
    var replayForward: String { t("Volgende zet", "Next move") }
    var replayPlay: String { t("Afspelen", "Play") }
    var replayPause: String { t("Pauze", "Pause") }
    var replayPreviousRound: String { t("Vorige ronde", "Previous round") }
    var replayNextRound: String { t("Volgende ronde", "Next round") }
    var close: String { t("Sluiten", "Close") }
    #endif

    // MARK: Report a problem

    var reportProblem: String { t("Probleem melden", "Report a problem") }
    func reportFooter(hasGame: Bool, isOnline: Bool, hasMail: Bool, address: String) -> String {
        var parts = [hasMail
            ? t("Opent een mail aan \(address).", "Opens an email to \(address).")
            : t("Mail is op dit toestel niet ingesteld. Kies daarom een andere app en stuur de melding naar \(address).",
                "Mail isn't set up on this device. Choose another app instead and send the report to \(address).")]
        if hasGame {
            parts.append(t("In de bijlage staan het hele verloop en de stand van dit spel, de spelcodes, alle opties en de versies van de app en iOS.",
                           "The attachment has the full history and state of this game, the game codes, all options and the app and iOS versions."))
        } else {
            parts.append(t("In de bijlage staan alle opties en de versies van de app en iOS. Gaat het over een spel? Open dan eerst dat spel, dan gaat ook het verloop mee.",
                           "The attachment has all options and the app and iOS versions. Is it about a game? Open that game first, so its history is included."))
        }
        if isOnline { parts.append(t("Namen van andere spelers gaan niet mee.", "Names of other players are not included.")) }
        parts.append(t("Je verstuurt de melding zelf.", "Nothing is sent until you send it yourself."))
        return parts.joined(separator: " ")
    }
    func reportSubject(_ version: String) -> String {
        t("Probleem met Potje Jokeren \(version)", "Problem with Potje Jokeren \(version)")
    }
    var reportBody: String { t("Wat ging er mis?\n\n", "What went wrong?\n\n") }
    func reportShareText(_ address: String) -> String { t("Stuur naar: \(address)", "Send to: \(address)") }
    var reportFileName: String { t("potje-jokeren-melding.txt", "potje-jokeren-report.txt") }
    var reportDate: String { t("Gemeld op", "Reported on") }
    var reportAppVersion: String { t("Versie van de app", "App version") }
    func reportLanguage(automatic: Bool) -> String {
        let name = nl ? "Nederlands" : "English"
        return automatic ? "\(automaticVoice) (\(name))" : name
    }
    func onOff(_ on: Bool) -> String { on ? t("aan", "on") : t("uit", "off") }
    var reportNextGame: String { t("Opties voor een nieuw spel", "Options for a new game") }
    var reportThisGame: String { t("Dit spel", "This game") }
    var reportAgainstComputer: String { t("Tegen de computer", "Against the computer") }
    var reportStarted: String { t("Begonnen", "Started") }
    var reportLastPlayed: String { t("Laatst gespeeld", "Last played") }
    /// Instead of the name of another player; 1 is yourself.
    func reportPlayer(_ number: Int) -> String { t("Speler \(number)", "Player \(number)") }
    var reportCodes: String { t("Spelcodes", "Game codes") }
    func reportCode(_ code: String, round: Int) -> String { t("Ronde \(round): \(code)", "Round \(round): \(code)") }
    var reportNoCodesOnline: String { t("Een online spel heeft geen codes.", "An online game has no codes.") }
    var reportCodesMissing: String {
        t("De codes van eerdere rondes zijn niet bewaard.", "The codes of earlier rounds were not kept.")
    }
    var reportTable: String { t("Stand op dit moment", "Current state") }
    func reportTurn(_ name: String, drew: Bool) -> String {
        t("aan de beurt: \(name), \(drew ? "heeft gepakt" : "moet nog pakken")",
          "turn: \(name), \(drew ? "has drawn" : "has yet to draw")")
    }
    func reportCards(_ count: Int) -> String { t("\(count) kaarten", "\(count) cards") }
    var reportReplay: String { t("Zetten om na te spelen", "Moves for replaying") }
    var reportHand: String { t("Jouw hand", "Your hand") }
    var reportStaged: String { t("Klaargelegd", "Prepared") }
    var reportOnTable: String { t("Op tafel", "On the table") }

    // MARK: Result

    var gameOver: String { t("Spel voorbij", "Game over") }
    var roundOver: String { t("Ronde voorbij", "Round over") }
    var nextRound: String { t("Volgende ronde", "Next round") }
    var player: String { t("Speler", "Player") }
    var thisRound: String { t("Deze ronde", "This round") }
    var total: String { t("Totaal", "Total") }
    func winsRound(_ name: String, human: Bool) -> String {
        if human { return t("Jij wint de ronde!", "You win the round!") }
        return t("\(name) wint de ronde!", "\(name) wins the round!")
    }
    func winsGame(_ names: [String], humanAlone: Bool) -> String {
        if names.count > 1 {
            return t(names.joined(separator: " en ") + " winnen het spel!",
                     names.joined(separator: " and ") + " win the game!")
        }
        if humanAlone { return t("Jij wint het spel!", "You win the game!") }
        return t("\(names.first ?? "") wint het spel!", "\(names.first ?? "") wins the game!")
    }

    // MARK: Online play

    var playOnline: String { t("Online spelen", "Play online") }
    var playOnlineFooter: String {
        t("Speel met 2 tot 4 mensen tegelijk aan één tafel, via Game Center. Valt iemand weg, dan speelt de computer die plaats verder tot die speler terug is.",
          "Play at one table with 2 to 4 people, through Game Center. If someone drops out, the computer plays for them until they're back.")
    }
    var findPlayers: String { t("Spelers uitnodigen of zoeken", "Invite or find players") }
    var findPlayersFooter: String {
        t("Is iedereen er, dan is één toestel de gastheer. Die speler kiest de regels en kan lege stoelen met computerspelers vullen.",
          "Once everyone is here, one device is the host. That player picks the rules and can fill empty seats with computer players.")
    }
    var backToTable: String { t("Terug naar tafel", "Back to the table") }
    var backToTableFooter: String {
        t("Je was weggevallen bij een spel dat misschien nog loopt. Je kunt ook de nieuwe uitnodiging van Game Center aannemen.",
          "You dropped out of a game that may still be going. You can also accept the new Game Center invitation.")
    }
    var searchingTable: String { t("De tafel zoeken…", "Looking for the table…") }
    var gameCenterChecking: String { t("Aanmelden bij Game Center…", "Signing in to Game Center…") }
    var notSignedInTitle: String { t("Niet ingelogd bij Game Center", "Not signed in to Game Center") }
    var notSignedIn: String {
        t("Voor online spelen heb je Game Center nodig. Log in via de app Instellingen → Game Center en kom dan hier terug. Tegen de computer spelen kan altijd, ook zonder in te loggen.",
          "You need Game Center to play online. Sign in via the Settings app → Game Center and come back here. You can always play against the computer without signing in.")
    }
    var signIn: String { t("Inloggen bij Game Center", "Sign in to Game Center") }
    var restrictedTitle: String { t("Online spelen staat uit", "Online play is turned off") }
    var restricted: String {
        t("Spelen met anderen is op dit toestel niet toegestaan (Schermtijd → Beperkingen → Game Center).",
          "Playing with others isn't allowed on this device (Screen Time → Restrictions → Game Center).")
    }
    var notInBuildTitle: String { t("Niet beschikbaar in deze versie", "Not available in this version") }
    var notInBuild: String {
        t("Deze versie van de app is gemaakt zonder Game Center. Daar is een betaald Apple Developer-account voor nodig; zie de README.",
          "This version of the app was built without Game Center. That needs a paid Apple Developer account; see the README.")
    }
    var inviteMessage: String { t("Doe je mee met een potje Jokeren?", "Fancy a game of Jokeren?") }
    var comeBackInvite: String { t("Kom terug aan tafel, het spel loopt nog!", "Come back to the table, the game is still on!") }
    var noMatch: String { t("Er kon geen verbinding met de andere spelers gemaakt worden.", "Couldn't connect to the other players.") }
    var playersDontMatch: String {
        t("Game Center herkent de spelers niet op alle toestellen. Log opnieuw in bij Game Center en probeer het nog eens.",
          "Game Center doesn't recognise the players on every device. Sign in to Game Center again and retry.")
    }
    var outdated: String {
        t("Jouw versie van Potje Jokeren is te oud om met deze spelers te spelen. Werk de app bij in de App Store en probeer het daarna opnieuw.",
          "Your version of Potje Jokeren is too old to play with these players. Update the app in the App Store and then try again.")
    }
    var openAppStore: String { t("Open de App Store", "Open the App Store") }
    /// Names the players who have to update.
    func othersOutdated(_ names: [String]) -> String {
        let list = nameList(names)
        if names.count == 1 {
            return t("\(list) heeft een oudere versie van Potje Jokeren en moet de app eerst bijwerken. Begin daarna opnieuw een online spel.",
                     "\(list) has an older version of Potje Jokeren and needs to update the app first. Then start a new online game.")
        }
        return t("\(list) hebben een oudere versie van Potje Jokeren en moeten de app eerst bijwerken. Begin daarna opnieuw een online spel.",
                 "\(list) have an older version of Potje Jokeren and need to update the app first. Then start a new online game.")
    }
    var unknownPlayer: String { t("Een andere speler", "Another player") }
    var connecting: String { t("Verbinden met de andere spelers…", "Connecting to the other players…") }
    var playersAtTable: String { t("Spelers aan tafel", "Players at the table") }
    var hostBadge: String { t("gastheer", "host") }
    var addComputers: String { t("Computers erbij", "Add computers") }
    var hostRulesFooter: String { t("Jouw regels gelden voor iedereen aan tafel.", "Your rules apply to everyone at the table.") }
    func waitingForHost(_ name: String) -> String {
        t("Wachten tot \(name) het spel start…", "Waiting for \(name) to start the game…")
    }
    var leaveTable: String { t("Tafel verlaten", "Leave table") }
    var leaveTableQuestion: String { t("De computer speelt dan voor jou verder.", "The computer will play on for you.") }
    var onlineTable: String { t("Online tafel", "Online table") }
    var computerBadge: String { t("computer", "computer") }
    var awayBadge: String { t("verbinding weg…", "connection lost…") }
    var youAreOffline: String {
        t("Je hebt geen verbinding met de andere spelers. De computer speelt voor jou tot je terug bent.",
          "You're not connected to the other players. The computer plays for you until you're back.")
    }
    var hostLost: String {
        t("De gastheer is weg. Een ander toestel neemt het spel over…", "The host is gone. Another device is taking over…")
    }
    var hostPaused: String {
        t("De verbinding van de gastheer hapert. Het spel staat even stil.", "The host's connection is unstable. The game is paused.")
    }
    var notConnectedNow: String { t("Dat kan nu niet: er is geen verbinding.", "You can't do that now: there's no connection.") }
    func computerPlaysFor(_ name: String) -> String { t("Computer speelt voor \(name)", "Computer plays for \(name)") }
    var computerFinishesYourTurn: String {
        t("Welkom terug! De computer maakt je beurt af; daarna speel je weer zelf.",
          "Welcome back! The computer finishes your turn; then it's yours again.")
    }
    func turnOf(_ name: String) -> String { t("\(name) is aan de beurt.", "It's \(name)'s turn.") }
    var waitingForOthers: String { t("Wachten op de andere spelers…", "Waiting for the other players…") }

    // History of an online game
    func lostConnection(_ name: String, human: Bool) -> String {
        if nl { return "\(name) \(human ? "hebt" : "heeft") geen verbinding meer." }
        return human ? "You lost the connection." : "\(name) lost the connection."
    }
    func computerTakesOver(_ name: String, human: Bool) -> String {
        if human { return t("De computer speelt voor jou.", "The computer plays for you.") }
        return t("De computer speelt voor \(name).", "The computer plays for \(name).")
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

    /// Why a move is not allowed.
    func moveError(_ error: MoveError, minOpen: Int) -> String {
        switch error {
        case .invalidMeld: return invalidMeld
        case .needPointsToOpen: return needPointsToOpen(minOpen)
        case .mustUseTakenCard: return mustUseTakenCard
        case .mustDiscardOther: return mustDiscardOther
        case .mustKeepCard: return mustKeepCard
        case .waitForFirstTurns: return waitForFirstTurns
        case .waitToLayOff: return waitToLayOff
        case .waitToSwap: return waitToSwap
        case .mustOpenFirst: return mustOpenFirst(minOpen)
        case .doesNotFit: return doesNotFit
        case .mustPlaceSwappedJoker: return mustPlaceSwappedJoker
        case .selectCardsFirst: return selectCardsFirst
        case .notYourTurn: return t("Je bent niet aan de beurt.", "It's not your turn.")
        case .computerPlaying: return computerFinishesYourTurn
        case .paused: return hostPaused
        case .gameStarted: return t("Dit spel is al begonnen zonder jou.", "This game has already started without you.")
        case .version:
            return t("Niet iedereen heeft dezelfde versie van Potje Jokeren. Werk de app overal bij.",
                     "Not everyone has the same version of Potje Jokeren. Update the app on every device.")
        case .roundOver, .alreadyDrew, .drawFirst, .discardEmpty, .unknownCard, .unknownMeld, .alreadyOpened,
             .cannotSwap, .nothingToUndo, .notRoundOver:
            return t("Dat kan nu niet.", "You can't do that now.")
        }
    }

    // MARK: Game rules

    /// The link on New game. Not "Spelregels", because the Regels button (the options) is on the same screen.
    var howToPlay: String { t("Hoe werkt het spel?", "How to play") }
    var exampleSet: String { t("Set", "Set") }
    var exampleRun: String { t("Rij", "Run") }
    var exampleAroundCorner: String { t("Mag niet: de aas gaat niet rond", "Not allowed: the ace doesn't wrap around") }
    var exampleSameSuit: String { t("Mag niet: twee keer dezelfde kleur", "Not allowed: the same suit twice") }
    var exampleJoker: String { t("De joker is hier \(rank(10))♣", "The joker is \(rank(10))♣ here") }
    func exampleOpening(_ values: [Int]) -> String {
        let sum = values.map(String.init).joined(separator: " + ")
        return "\(sum) = \(points(values.reduce(0, +)))"
    }
    var exampleAdd: String { t("Aanleggen: 8♥ past achter de rij", "Adding: 8♥ fits at the end of the run") }
    var exampleSwap: String { t("Ruilen: 10♣ voor de joker", "Swapping: 10♣ for the joker") }
    var examplePenalty: String { t("Strafpunten per kaart", "Penalty points per card") }

    func rules(minOpen: Int, jokerToHand: Bool = true, exactSetSwap: Bool = false,
               freeSingleDiscard: Bool = false, layOffNextTurn: Bool = true) -> [(topic: RuleTopic, title: String, text: String)] {
        var keepNL = jokerToHand ? "De joker neem je op hand." : "De joker moet je nog dezelfde beurt weer op tafel leggen."
        var keepEN = jokerToHand ? "The joker goes into your hand." : "You must put the joker back on the table the same turn."
        keepNL += exactSetSwap ? " Een joker in een set ruil je alleen tegen de kleur die hij voorstelt."
            : " Een joker in een set ruil je tegen elke kleur die nog in de set ontbreekt."
        keepEN += exactSetSwap ? " A joker in a set can only be swapped for the suit it stands for."
            : " A joker in a set can be swapped for any suit still missing from the set."
        let freeNL = freeSingleDiscard ? " Uitzondering: zolang er één kaart op de aflegstapel ligt en nog niemand deze ronde van de stapel pakte, mag je die kaart pakken zonder hem te gebruiken." : ""
        let freeEN = freeSingleDiscard ? " Exception: while there is a single card on the discard pile and nobody has drawn from the stock this round, you may take that card without using it." : ""
        let waitNL = layOffNextTurn ? " In de beurt waarin je uitkomt, mag je nog niet aanleggen bij combinaties van anderen en ook hun jokers nog niet ruilen. Dat mag vanaf je volgende beurt." : ""
        let waitEN = layOffNextTurn ? " In the turn in which you go down, you can't add cards to other players' combinations or swap their jokers yet. You can from your next turn." : ""
        return nl ? [
            (.cards, "Kaarten", "Twee spellen van 52 kaarten plus 4 jokers (108 kaarten). Iedere speler krijgt 13 kaarten; één kaart gaat open op de aflegstapel."),
            (.turn, "Je beurt", "Pak de bovenste kaart van de stapel óf de bovenste aflegkaart. Een aflegkaart moet je in dezelfde beurt in een combinatie gebruiken.\(freeNL) Daarna mag je kaarten uitleggen en tot slot leg je één kaart af."),
            (.combinations, "Combinaties", "Een set: 3 of 4 kaarten van dezelfde waarde in verschillende kleuren. Een rij: minstens 3 opeenvolgende kaarten van dezelfde kleur. De aas telt laag (A-2-3) of hoog (V-H-A), niet rond."),
            (.jokers, "Jokers", "Een joker vervangt elke kaart. Elke combinatie bevat minstens twee echte kaarten."),
            (.goingDown, "Uitkomen", "De eerste keer dat je uitlegt, moeten je combinaties samen minstens \(minOpen) punten waard zijn. Aas 11 (1 in A-2-3), plaatjes 10, overige de kaartwaarde, joker de waarde van de kaart die hij vervangt. Leg elke combinatie klaar met ‘\(layMeld)’ en tik daarna op ‘\(goDown)’."),
            (.adding, "Aanleggen en ruilen", "Ben je uitgekomen, dan mag je aanleggen bij alle combinaties op tafel, en een joker ruilen tegen de echte kaart die hij voorstelt: selecteer de kaart en tik op de joker. \(keepNL)\(waitNL)"),
            (.scoring, "Punten", "Wie als eerste zijn laatste kaart op de aflegstapel legt, wint de ronde. Je laatste kaart mag je dus niet op tafel leggen. Een ronde winnen mag pas als iedereen in die ronde een keer aan de beurt is geweest. De anderen krijgen strafpunten voor hun hand: joker 25, aas 11, plaatjes 10, overige de kaartwaarde. Heeft iedereen nog maar één of twee kaarten en past er niets meer op tafel, dan stopt de ronde zonder winnaar en krijgt iedereen strafpunten voor zijn hand. Wie aan het eind de minste strafpunten heeft, wint."),
        ] : [
            (.cards, "Cards", "Two decks of 52 cards plus 4 jokers (108 cards). Each player gets 13 cards; one card is turned face up on the discard pile."),
            (.turn, "Your turn", "Draw the top card of the stock or the top card of the discard pile. A card from the discard pile must be used in a combination the same turn.\(freeEN) Then you may lay down cards, and finally you discard one card."),
            (.combinations, "Combinations", "A set: 3 or 4 cards of the same rank in different suits. A run: at least 3 consecutive cards of the same suit. The ace counts low (A-2-3) or high (Q-K-A), but not around the corner."),
            (.jokers, "Jokers", "A joker can replace any card. Every combination contains at least two real cards."),
            (.goingDown, "Going down", "The first time you lay down, your combinations together must be worth at least \(minOpen) points. Ace 11 (1 in A-2-3), face cards 10, other cards their number, a joker the value of the card it replaces. Prepare each combination with ‘\(layMeld)’, then tap ‘\(goDown)’."),
            (.adding, "Adding and swapping", "Once you are down, you may add cards to any combination on the table, and swap a joker for the real card it stands for: select the card and tap the joker. \(keepEN)\(waitEN)"),
            (.scoring, "Scoring", "The first player to put their last card on the discard pile wins the round. So you can't lay your last card on the table. A round can only be won once everyone has had a turn in that round. The others get penalty points for their hand: joker 25, ace 11, face cards 10, other cards their number. If everyone has only one or two cards left and nothing fits on the table anymore, the round ends without a winner and everyone gets penalty points for their hand. The player with the fewest penalty points at the end wins."),
        ]
    }
}
