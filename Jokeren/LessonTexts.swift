import Foundation

/// The texts of the lessons. In a balloon, {4H} is a card: 4♥, and {JC} is B♣ in Dutch and J♣ in English.
extension Strings {
    private func t(_ dutch: String, _ english: String) -> String { language == .dutch ? dutch : english }

    private func withCards(_ text: String) -> String {
        var result = text
        for (letter, suit) in [("S", Suit.spades), ("H", .hearts), ("D", .diamonds), ("C", .clubs)] {
            for (name, value) in [("A", 1), ("J", 11), ("Q", 12), ("K", 13)] + (2...10).map({ ("\($0)", $0) }) {
                result = result.replacingOccurrences(of: "{\(name)\(letter)}", with: rank(value) + suit.symbol)
            }
        }
        return result
    }

    // MARK: Welcome and overview

    var lessonsWelcomeTitle: String { t("Wil je leren hoe het werkt?", "Would you like to learn how it works?") }
    var readTextsAloud: String { t("Lees de teksten voor", "Read the texts aloud") }
    var readTextsAloudFooter: String {
        t("Je kunt dit later veranderen bij Instellingen.", "You can change this later in Settings.")
    }
    var learnJokeren: String { t("Leer jokeren", "Learn Jokeren") }
    var learnJokerenDetail: String {
        t("Ik ken het spel nog niet. Drie korte lessen.", "I don't know the game yet. Three short lessons.")
    }
    var learnApp: String { t("Leer de app kennen", "Get to know the app") }
    var learnAppDetail: String {
        t("Ik ken Jokeren al. Twee beurten met alle knoppen.", "I already know Jokeren. Two turns with all the buttons.")
    }
    var skipLessons: String { t("Overslaan", "Skip") }
    /// Read aloud right after you turn on the switch, so you hear at once that it works.
    var lessonsWelcomeSpoken: String {
        [lessonsWelcomeTitle, t("Kies uit:", "Choose from:"), "\(learnJokeren).", learnJokerenDetail,
         "\(learnApp).", learnAppDetail, t("Of kies Overslaan.", "Or choose Skip.")].joined(separator: " ")
    }

    var lessonsTitle: String { t("Lessen", "Lessons") }
    func lessonName(_ lesson: LessonID) -> String {
        switch lesson {
        case .first: return t("Les 1: Je eerste combinaties", "Lesson 1: Your first combinations")
        case .second: return t("Les 2: Aanleggen en de aflegstapel", "Lesson 2: Adding and the discard pile")
        case .third: return t("Les 3: Een joker ruilen en uitgaan", "Lesson 3: Swapping a joker and going out")
        case .app: return learnApp
        }
    }
    /// In the bar above the table, instead of the round.
    func lessonLabel(_ lesson: LessonID) -> String {
        switch lesson {
        case .first: return t("les 1", "lesson 1")
        case .second: return t("les 2", "lesson 2")
        case .third: return t("les 3", "lesson 3")
        case .app: return t("les", "lesson")
        }
    }

    var lessonContinue: String { t("Verder", "Continue") }
    var nextLesson: String { t("Volgende les", "Next lesson") }
    var stopLessons: String { t("Stoppen", "Stop") }

    // MARK: Balloons

    /// One text for each step in `LessonPlan`.
    func lessonTexts(_ lesson: LessonID) -> [String] { rawLessonTexts(lesson).map(withCards) }

    private func rawLessonTexts(_ lesson: LessonID) -> [String] {
        switch lesson {
        case .first:
            return [
                t("Welkom! Je speelt tegen Anna. Wie als eerste al zijn kaarten kwijt is, wint de ronde.",
                  "Welcome! You're playing against Anna. The first to get rid of all their cards wins the round."),
                t("Dit zijn jouw 13 kaarten. Ze liggen op kleur: schoppen, harten, klaveren en ruiten.",
                  "These are your 13 cards. They are sorted by suit: spades, hearts, clubs and diamonds."),
                t("Een beurt begint altijd met een kaart pakken. Tik op de stapel.",
                  "A turn always starts with drawing a card. Tap the stock."),
                t("Mooi, {6H}! Met {4H} en {5H} is dat een rij: minstens drie kaarten op volgorde, in dezelfde kleur. Tik op {4H}, {5H} en {6H}.",
                  "Nice, {6H}! With {4H} and {5H} that makes a run: at least three cards in order, in the same suit. Tap {4H}, {5H} and {6H}."),
                t("Tik op ‘\(layMeld)’.", "Tap ‘\(layMeld)’."),
                t("De eerste keer dat je kaarten op tafel legt, heet uitkomen. Daar heb je minstens 30 punten voor nodig. Je hebt er nu 15.",
                  "Laying cards on the table for the first time is called going down. You need at least 30 points for it. You have 15 now."),
                t("Drie zevens in verschillende kleuren zijn een set. Tik op {7S}, {7C} en {7D}.",
                  "Three sevens in different suits are a set. Tap {7S}, {7C} and {7D}."),
                t("Tik weer op ‘\(layMeld)’.", "Tap ‘\(layMeld)’ again."),
                t("15 + 21 = 36 punten. Dat is genoeg! Tik op ‘\(goDown)’.",
                  "15 + 21 = 36 points. That's enough! Tap ‘\(goDown)’."),
                t("Je sluit je beurt af door één kaart af te leggen. Kies er een waar je weinig aan hebt. Een hoge kaart kost veel strafpunten als je hem overhoudt. Tik op {KH}.",
                  "You end your turn by discarding one card. Choose one that is of little use. A high card costs many penalty points if you are left with it. Tap {KH}."),
                t("Tik op ‘\(discard)’.", "Tap ‘\(discard)’."),
                t("Goed gedaan! Je kunt nu pakken, uitkomen en afleggen.",
                  "Well done! You can now draw, go down and discard."),
            ]
        case .second:
            return [
                t("Anna is aan de beurt. Kijk maar mee.", "It's Anna's turn. Just watch."),
                t("Anna heeft een joker gebruikt. Een joker vervangt elke kaart die je wilt. Hier is hij {JC}.",
                  "Anna used a joker. A joker replaces any card you like. Here it is {JC}."),
                t("Jij bent weer aan de beurt. Aan {8S} heb je niets, dus pak een kaart van de stapel.",
                  "It's your turn again. {8S} is no use to you, so draw a card from the stock."),
                t("Kijk eens naar Anna's rij: jouw {9C} past vóór {10C}. Je bent in je vorige beurt uitgekomen. Vanaf nu mag je kaarten aanleggen bij elke combinatie op tafel. Tik op {9C}.",
                  "Look at Anna's run: your {9C} fits before {10C}. You went down in your last turn. From now on you may add cards to any combination on the table. Tap {9C}."),
                t("Een gouden rand betekent: hier past je kaart. Tik op Anna's rij.",
                  "A gold border means: your card fits here. Tap Anna's run."),
                t("Aan {QH} heb je nu niets. Tik erop en tik dan op ‘\(discard)’.",
                  "{QH} is no use to you now. Tap it, then tap ‘\(discard)’."),
                t("Anna is aan de beurt.", "It's Anna's turn."),
                t("Anna legde {3H} aan bij jouw rij. Dat mag zij ook, want ze is een beurt eerder uitgekomen.",
                  "Anna added {3H} to your run. She may do that too, because she went down a turn earlier."),
                t("Anna legde {3D} af. Die kun jij gebruiken, bij {AD} en {2D}! Tik op de aflegstapel.",
                  "Anna discarded {3D}. You can use it, with {AD} and {2D}! Tap the discard pile."),
                t("Let op: een kaart van de aflegstapel moet je in dezelfde beurt gebruiken. Tik op {AD}, {2D} en {3D}.",
                  "Note: you must use a card from the discard pile in the same turn. Tap {AD}, {2D} and {3D}."),
                t("De aas is hier de laagste kaart. Hij mag ook de hoogste zijn, na de heer. Tik op ‘\(layMeld)’.",
                  "The ace is the lowest card here. It can also be the highest, after the king. Tap ‘\(layMeld)’."),
                t("Sluit je beurt af: tik op {10D} en dan op ‘\(discard)’.",
                  "End your turn: tap {10D}, then ‘\(discard)’."),
                t("Knap! Je kunt nu aanleggen en de aflegstapel gebruiken.",
                  "Great! You can now add cards and use the discard pile."),
            ]
        case .third:
            return [
                t("Anna is aan de beurt.", "It's Anna's turn."),
                t("Jij hebt nog 3 kaarten. Aan {9S} heb je niets. Pak een kaart van de stapel.",
                  "You have 3 cards left. {9S} is no use to you. Draw a card from the stock."),
                t("{JC}! Precies de kaart die de joker in Anna's rij voorstelt. Dan mag je ze ruilen. Tik op {JC}.",
                  "{JC}! Exactly the card that the joker in Anna's run stands for. That means you may swap them. Tap {JC}."),
                t("Tik nu op de joker zelf.", "Now tap the joker itself."),
                t("De joker is nu van jou. Hij kan {4S} zijn, tussen {3S} en {5S}. Tik op de joker, {3S} en {5S}.",
                  "The joker is yours now. It can be {4S}, between {3S} and {5S}. Tap the joker, {3S} and {5S}."),
                t("Tik op ‘\(layMeld)’.", "Tap ‘\(layMeld)’."),
                t("Nog één kaart! Je gaat uit door je laatste kaart op de aflegstapel te leggen. Tik op {8H} en dan op ‘\(discard)’.",
                  "One card left! You go out by putting your last card on the discard pile. Tap {8H}, then ‘\(discard)’."),
                t("Jij wint! Anna krijgt strafpunten voor de 9 kaarten die ze nog heeft: 62. Een aas telt 11, een plaatje 10, een joker 25 en elke andere kaart zijn eigen waarde.",
                  "You win! Anna gets penalty points for the 9 cards she still has: 62. An ace counts 11, a face card 10, a joker 25 and any other card its own number."),
                t("Je speelt door tot iemand 100 strafpunten heeft. Wie er dan de minste heeft, wint het spel. Je bent er klaar voor!",
                  "You play on until someone has 100 penalty points. Whoever has the fewest then wins the game. You're ready!"),
            ]
        case .app:
            return [
                t("Je kent Jokeren al, dus we laten alleen zien waar alles zit. Tik op ‘\(sort)’ en kies ‘\(byRank)’.",
                  "You already know Jokeren, so we'll only show where everything is. Tap ‘\(sort)’ and choose ‘\(byRank)’."),
                t("Pakken doe je door op een stapel te tikken. Neem {5S} van de aflegstapel.",
                  "You draw by tapping a pile. Take {5S} from the discard pile."),
                t("In een spel leg je een gepakte kaart terug met ‘\(putDiscardBack)’. Nu gebruiken we hem: tik op de drie vijven en op ‘\(layMeld)’.",
                  "In a game, ‘\(putDiscardBack)’ returns the card you took. Now we'll use it: tap the three fives, then ‘\(layMeld)’."),
                t("Tik op {8H}, {9H} en de joker, en weer op ‘\(layMeld)’.",
                  "Tap {8H}, {9H} and the joker, then ‘\(layMeld)’ again."),
                t("Je combinaties liggen klaar, maar nog niet op tafel. In een spel haal je ze terug met ‘\(takeBack)’. Je hebt genoeg punten: tik op ‘\(goDown)’.",
                  "Your combinations are prepared, but not on the table yet. In a game, ‘\(takeBack)’ returns them to your hand. You have enough points: tap ‘\(goDown)’."),
                t("Afleggen: tik op {KS} en dan op ‘\(discard)’. Op de aflegstapel tikken kan ook.",
                  "Discarding: tap {KS}, then ‘\(discard)’. Tapping the discard pile works too."),
                t("Anna is aan de beurt.", "It's Anna's turn."),
                t("Jij bent weer aan de beurt. Pak een kaart van de stapel.", "It's your turn again. Draw a card from the stock."),
                t("Aanleggen bij een ander of zijn joker ruilen mag pas vanaf de beurt na het uitkomen, dus nu wel. Tik op {10D} en dan op Anna's rij met de gouden rand.",
                  "You may only add to someone else's combination or swap their joker from the turn after going down, so now you can. Tap {10D}, then Anna's run with the gold border."),
                t("Een joker ruilen: tik op {QD} en dan op de joker met de paarse rand.",
                  "Swapping a joker: tap {QD}, then the joker with the purple border."),
                t("De joker zit nu in je hand. Tik op de joker, {7S} en {9S}, en op ‘\(layMeld)’. Na het uitkomen gaat een combinatie meteen op tafel.",
                  "The joker is now in your hand. Tap the joker, {7S} and {9S}, then ‘\(layMeld)’. Once you're down, a combination goes straight to the table."),
                t("Bovenaan vind je het verloop, de spelregels en de instellingen. Weet je in een spel even niet verder? Wacht 20 seconden, dan wiebelt wat je kunt doen.",
                  "At the top you'll find the history, the rules and the settings. Stuck during a game? Wait 20 seconds and whatever you can do will wiggle."),
                t("Dat was alles. Veel plezier!", "That's all. Have fun!"),
            ]
        }
    }

    /// At the question which card the joker is.
    var lessonJokerChoice: String {
        withCards(t("Past een joker op meer plekken, dan kies jij. {7H} en {10H} zijn hier allebei goed.",
                    "If a joker fits in more than one place, you choose. {7H} and {10H} are both fine here."))
    }

    // MARK: After another tap

    @MainActor
    func lessonNudge(_ lesson: Lesson) -> String {
        let cards = lesson.missingCards
        if !cards.isEmpty {
            let names = cards.map { $0.isJoker ? t("de joker", "the joker") : rank($0.rank) + ($0.suit?.symbol ?? "") }
            let list = names.count == 1 ? names[0]
                : names.dropLast().joined(separator: ", ") + t(" en ", " and ") + names.last!
            return t("Nog niet. Tik eerst op \(list).", "Not yet. Tap \(list) first.")
        }
        func tapButton(_ name: String) -> String { t("Nog niet. Tik eerst op ‘\(name)’.", "Not yet. Tap ‘\(name)’ first.") }
        switch lesson.step.action {
        case .read: return tapButton(lessonContinue)
        case .watch: return t("Wacht even, Anna is aan de beurt.", "Wait a moment, it's Anna's turn.")
        case .sortByRank: return t("Tik op ‘\(sort)’ en kies ‘\(byRank)’.", "Tap ‘\(sort)’ and choose ‘\(byRank)’.")
        case .draw(let fromDiscard):
            return fromDiscard ? t("Nog niet. Tik eerst op de aflegstapel.", "Not yet. Tap the discard pile first.")
                : t("Nog niet. Tik eerst op de stapel.", "Not yet. Tap the stock first.")
        case .select, .layMeld: return tapButton(layMeld)
        case .goDown: return tapButton(goDown)
        case .layOff: return t("Tik op Anna's rij met de gouden rand.", "Tap Anna's run with the gold border.")
        case .swapJoker: return t("Tik precies op de joker, met de paarse rand.", "Tap right on the joker, with the purple border.")
        case .discard: return tapButton(discard)
        case .finish: return t("De les is klaar. Kies een knop in het ballonnetje.", "The lesson is over. Choose a button in the balloon.")
        }
    }

    /// Cards the way you say them: "4♥" becomes "harten vier" or "four of hearts".
    func spokenCards(_ text: String) -> String {
        let ranks = language == .dutch
            ? ["A": "aas", "B": "boer", "V": "vrouw", "H": "heer", "2": "twee", "3": "drie", "4": "vier", "5": "vijf",
               "6": "zes", "7": "zeven", "8": "acht", "9": "negen", "10": "tien"]
            : ["A": "ace", "J": "jack", "Q": "queen", "K": "king", "2": "two", "3": "three", "4": "four", "5": "five",
               "6": "six", "7": "seven", "8": "eight", "9": "nine", "10": "ten"]
        let suits = [(Suit.spades, t("schoppen", "spades")), (.hearts, t("harten", "hearts")),
                     (.diamonds, t("ruiten", "diamonds")), (.clubs, t("klaveren", "clubs"))]
        var result = text
        for (suit, suitName) in suits {
            for (rank, name) in ranks {
                result = result.replacingOccurrences(of: rank + suit.symbol, with: t("\(suitName) \(name)", "\(name) of \(suitName)"))
            }
        }
        return result
    }
}
