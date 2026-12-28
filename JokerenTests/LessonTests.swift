import Foundation
import Testing
@testable import Jokeren

/// The lessons: every step can be done, follows the rules of the game and leads to the next lesson.
@MainActor
@Suite("Lessen", .serialized)
struct LessonTests {
    private func lesson(_ id: LessonID) -> Lesson {
        Language.current = .dutch
        let lesson = Lesson(id)
        lesson.game.aiPauseScale = 0
        lesson.start()
        return lesson
    }

    private func cardIDs(_ lesson: Lesson) -> [Int] { lesson.missingCards.map(\.id) }

    /// Does what the balloon asks.
    private func follow(_ lesson: Lesson, joker option: Int = 0) async {
        let game = lesson.game, before = lesson.index
        for id in cardIDs(lesson) { game.me.hand.first { $0.id == id }.map(game.toggle) }
        guard lesson.index == before else { return }
        switch lesson.step.action {
        case .read: lesson.next()
        case .watch:
            for _ in 0..<2000 where lesson.index == before { try? await Task.sleep(for: .milliseconds(1)) }
        case .sortByRank: game.sortHand(bySuit: false)
        case .draw(let fromDiscard): game.humanDraw(fromDiscard: fromDiscard)
        case .select, .finish: break
        case .layMeld:
            game.humanMeld()
            if let choice = game.jokerChoice { game.resolveJokerChoice(choice, with: choice.options[option]) }
        case .goDown: game.humanOpen()
        case .layOff, .swapJoker:
            for spot in lesson.spots {
                switch spot {
                case .meld(let id): game.tapMeld(id, slot: nil)
                case .joker(let id):
                    if let meld = game.melds.first(where: { $0.cards.contains { $0.id == id } }) {
                        game.tapMeld(meld.id, slot: meld.info.layout.first { $0.card.id == id })
                    }
                default: break
                }
            }
        case .discard: game.humanDiscard()
        }
    }

    private func finish(_ lesson: Lesson, joker: Int = 0) async {
        while lesson.step.action != .finish {
            let before = lesson.index
            await follow(lesson, joker: joker)
            guard lesson.index == before + 1 else {
                Issue.record("\(lesson.id) blijft hangen bij stap \(before + 1): \(lesson.nudge ?? lesson.text)")
                return
            }
            #expect(!lesson.game.warning, "\(lesson.game.message)")
            #expect(Set(lesson.game.allCards.map(\.id)).count == 108 && lesson.game.allCards.count == 108)
        }
    }

    private func names(_ cards: [Card]) -> [String] { cards.map(\.name).sorted() }

    /// Everything on the table, without the ids of the cards.
    private func state(_ game: Game) -> [[String]] {
        [names(game.me.hand), names(game.players[1].hand), game.discard.map(\.name), ["\(game.current)"]]
            + game.melds.map { ["\($0.ownerID)"] + $0.info.layout.map { "\($0.card.name) \($0.rank)" } }
    }

    @Test func plansAreComplete() {
        for id in LessonID.allCases {
            let lesson = lesson(id)
            for language in [Language.dutch, .english] {
                let texts = Strings(language: language).lessonTexts(id)
                #expect(texts.count == lesson.steps.count, "\(id)")
                #expect(texts.allSatisfy { !$0.contains("{") && !$0.contains("}") }, "\(id)")
            }
            #expect(lesson.game.allCards.count == 108)
            #expect(lesson.steps.last?.action == .finish)
        }
    }

    /// Lesson 2 starts exactly where lesson 1 stopped, and lesson 3 where lesson 2 stopped.
    @Test func lessonsAreOneRound() async {
        for id in [LessonID.first, .second] {
            let played = lesson(id)
            await finish(played)
            let next = Lesson(id.next!)
            #expect(state(played.game) == state(next.game), "\(id)")
            let top = min(played.game.stock.count, next.id.plan.stock.split(separator: " ").count)
            #expect(played.game.stock.suffix(top).map(\.name) == next.game.stock.suffix(top).map(\.name))
        }
    }

    @Test func lastLessonIsWonByDiscarding() async {
        let lesson = lesson(.third)
        await finish(lesson)
        let result = lesson.game.roundResult
        #expect(result?.humanWon == true && result?.gameOver == false)
        // The points in the balloon.
        #expect(result?.rows.map(\.points) == [0, 62])
        #expect(lesson.game.players[1].hand.count == 9)
        #expect(lesson.game.discard.last?.name == "8♥")
    }

    @Test(arguments: [0, 1]) func appLessonWorksWithBothJokers(option: Int) async {
        let lesson = lesson(.app)
        await finish(lesson, joker: option)
        #expect(lesson.step.action == .finish && lesson.game.me.hand.count == 4)
    }

    /// Before every step: any other tap changes nothing and says what to do.
    @Test func otherTapsChangeNothing() async {
        for id in LessonID.allCases {
            let lesson = lesson(id), game = lesson.game
            while lesson.step.action != .finish {
                let step = lesson.step, before = state(game), index = lesson.index, selected = game.selected
                if step.action != .watch {
                    if step.action != .draw(fromDiscard: false) { game.humanDraw(fromDiscard: false) }
                    if step.action != .draw(fromDiscard: true) { game.humanDraw(fromDiscard: true) }
                    if step.action != .goDown { game.humanOpen() }
                    if step.action != .layMeld { game.humanMeld() }
                    if step.action != .discard { game.humanDiscard() }
                    game.undoTake()
                    game.unstage()
                    let missing = Set(cardIDs(lesson))
                    for card in game.me.hand where !missing.contains(card.id) && !selected.contains(card.id) { game.toggle(card) }
                    if step.action != .layOff && step.action != .swapJoker {
                        for meld in game.melds { meld.info.layout.forEach { game.tapMeld(meld.id, slot: $0) } }
                    }
                    #expect(state(game) == before && lesson.index == index && game.selected == selected, "\(id) \(index)")
                    if game.phase != .roundOver { #expect(lesson.nudge?.isEmpty == false, "\(id) \(index)") }
                }
                await follow(lesson)
                guard lesson.index == index + 1 else { Issue.record("\(id) \(index)"); return }
                #expect(lesson.nudge == nil)
            }
        }
    }

    /// Next to the joker, its own card could also be added to the run. In the lesson that must not happen.
    @Test func swappingNeedsTheJokerItself() async {
        let lesson = lesson(.third), game = lesson.game
        while lesson.step.action != .swapJoker { await follow(lesson) }
        let meld = game.melds[2]
        #expect(meld.info.layout.filter(\.card.isJoker).count == 1)
        game.tapMeld(meld.id, slot: nil)
        #expect(lesson.nudge != nil && game.melds[2].cards.count == 4)
        await follow(lesson)
        #expect(game.me.hand.contains { $0.isJoker })
    }

    @Test func everyStepPointsSomewhere() async {
        for id in LessonID.allCases {
            let lesson = lesson(id)
            while lesson.step.action != .finish {
                if lesson.step.action != .read || lesson.step.subject != nil {
                    #expect(!lesson.spots.isEmpty, "\(id) \(lesson.index)")
                }
                let before = lesson.index
                await follow(lesson)
                guard lesson.index > before else { Issue.record("\(id) \(before)"); return }
            }
        }
    }

    @Test func balloonIsReadAloud() async {
        let lesson = lesson(.first)
        while lesson.step.action != .select { await follow(lesson) }
        let speech = lesson.game.speech
        #expect(speech.turn == nil && speech.message.hasPrefix("Mooi, harten zes! Met harten vier en harten vijf"))
        lesson.game.humanDiscard()
        #expect(lesson.game.speech.message == "Nog niet. Tik eerst op harten vier, harten vijf en harten zes.")
        #expect(lesson.game.speech.messageCount > speech.messageCount)
        #expect(Strings(language: .english).spokenCards("10♥, J♣, A♠") == "ten of hearts, jack of clubs, ace of spades")
    }
}
