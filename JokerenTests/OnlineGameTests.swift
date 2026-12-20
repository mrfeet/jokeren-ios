import Foundation
import Testing
@testable import Jokeren

/// Houdt bij welke zetten naar de server zouden gaan.
@MainActor
final class RecordingRemote: GameRemote {
    var calls: [String] = []
    func draw(fromDiscard: Bool) { calls.append("draw \(fromDiscard ? "discard" : "stock")") }
    func undoTake() { calls.append("undoTake") }
    func open(_ melds: [(cards: [Card], info: MeldInfo)]) { calls.append("open \(melds.count)") }
    func meld(_ cards: [Card], info: MeldInfo) { calls.append("meld \(cards.count)") }
    func layOff(_ cards: [Card], meldID: Int, info: MeldInfo?) { calls.append("layoff \(meldID)") }
    func swap(meldID: Int, jokerID: Int, cardID: Int) { calls.append("swap \(meldID) \(jokerID) \(cardID)") }
    func undoSwaps() { calls.append("undoSwaps") }
    func discard(_ card: Card) { calls.append("discard \(card.id)") }
    func ready() { calls.append("ready") }
}

@MainActor
@Suite("Online spelen")
struct OnlineGameTests {
    init() { Language.current = .dutch }

    // MARK: Zetten gaan naar de server

    @Test func drawGoesToServerAndChangesNothingLocally() {
        let game = makeGame(hands: [cards("2C 3D"), cards("5S", from: 50)], stock: cards("HS", from: 100))
        let remote = RecordingRemote()
        game.remote = remote
        game.humanDraw(fromDiscard: false)
        #expect(remote.calls == ["draw stock"])
        #expect(game.players[0].hand.count == 2)
        #expect(game.stock.count == 1)
    }

    @Test func localChecksStillApplyBeforeSending() {
        let game = makeGame(hands: [cards("5H 6H 2C"), cards("5S", from: 50)], discard: cards("7H", from: 100), phase: .play)
        let remote = RecordingRemote()
        game.remote = remote
        game.tookID = 100
        game.players[0].hand.append(cards("7H", from: 100)[0])
        game.select("2C")
        game.humanDiscard()
        #expect(game.warning, "de gepakte aflegkaart moet eerst gebruikt worden")
        #expect(remote.calls.isEmpty)
    }

    @Test func stagingStaysLocalAndOpeningSendsAllMelds() {
        let game = makeGame(hands: [cards("BH VH HH 9S 9D 9C 2C"), cards("5S", from: 50)], phase: .play)
        let remote = RecordingRemote()
        game.remote = remote
        game.select("BH VH HH")
        game.humanMeld()
        game.select("9S 9D 9C")
        game.humanMeld()
        #expect(remote.calls.isEmpty, "klaarleggen gebeurt in de app")
        #expect(game.staged.count == 2)
        game.humanOpen()
        #expect(remote.calls == ["open 2"])
    }

    @Test func discardLayOffSwapAndReadyAreSent() throws {
        let game = makeGame(hands: [cards("8H 6D 2C"), cards("5S", from: 50)],
                            melds: [meld("5H 6H 7H", id: 3), meld("5D * 7D", id: 4, from: 600)],
                            opened: [true], phase: .play)
        let remote = RecordingRemote()
        game.remote = remote
        game.select("8H")
        game.tapMeld(3, slot: nil)
        let joker = try #require(game.melds[1].info.layout.first { $0.card.isJoker })
        game.select("6D")
        game.tapMeld(4, slot: joker)
        game.select("2C")
        game.humanDiscard()
        game.newRound()
        #expect(remote.calls == ["layoff 3", "swap 4 601 1", "discard 2", "ready"])
    }

    // MARK: De toestand van de server

    /// Toestand zoals de server hem stuurt, voor speler 1 (Mathieu) aan een tafel van 3.
    private func stateJSON(phase: String = "draw", current: Int = 2, annaStatus: String = "computer",
                           result: String = "null") -> String {
        """
        {"type":"state","code":"ABCD","you":1,"host":0,"phase":"\(phase)",
         "options":{"minOpen":40,"endScore":100,"jokerToHand":false,"exactSetSwap":true},
         "round":2,"current":\(current),
         "players":[
           {"seat":0,"name":"Anna","status":"\(annaStatus)","cards":11,"opened":true,"score":12,"ready":false},
           {"seat":1,"name":"Mathieu","status":"human","cards":3,"opened":false,"score":5,"ready":false},
           {"seat":2,"name":"Bram","status":"bot","cards":13,"opened":false,"score":0,"ready":true}],
         "hand":[{"id":1,"suit":1,"rank":5},{"id":2,"suit":null,"rank":0},{"id":3,"suit":0,"rank":13}],
         "stock":60,"discard":[{"id":9,"suit":2,"rank":4}],
         "melds":[{"id":7,"owner":0,"type":"run","value":18,
                   "layout":[{"card":{"id":20,"suit":3,"rank":5},"rank":5,"suit":3},
                             {"card":{"id":21,"suit":null,"rank":0},"rank":6,"suit":3},
                             {"card":{"id":22,"suit":3,"rank":7},"rank":7,"suit":3}]}],
         "tookID":null,"newID":null,"swaps":[],
         "log":[{"t":"computerTakesOver","p":0},{"t":"disconnected","p":0},{"t":"drewFromStock","p":1}],
         "result":\(result)}
        """
    }

    @Test func stateIsShownWithYouAsPlayerZero() throws {
        let online = try OnlineGame(server: "ws://localhost:8080", name: "Mathieu")
        online.handle(stateJSON())
        let g = online.game
        #expect(g.started)
        #expect(g.players.map(\.name) == ["Jij", "Bram", "Anna"], "na jou komt de volgende stoel")
        #expect(g.players[0].hand.map(\.id).sorted() == [1, 2, 3])
        #expect(g.players[2].hand.count == 11)
        #expect(g.players[2].onlineStatus == .computer)
        #expect(g.players[1].onlineStatus == .bot)
        #expect(g.current == 1, "Bram (stoel 2) is aan de beurt")
        #expect(g.stock.count == 60)
        #expect(g.minOpen == 40 && !g.jokerToHand && g.exactSetSwap)
        #expect(g.melds.first?.owner == "Anna")
        #expect(g.melds.first?.ownerID == 2)
        #expect(g.log == ["De computer speelt voor Anna tot die terug is.",
                          "Anna heeft geen verbinding meer.",
                          "Jij pakt een kaart van de stapel."])
        #expect(g.message == "Bram is aan de beurt.")
    }

    @Test func handKeepsYourOwnOrder() throws {
        let online = try OnlineGame(server: "ws://localhost:8080", name: "Mathieu")
        online.handle(stateJSON())
        online.game.sortHand(bySuit: false)
        let order = online.game.players[0].hand.map(\.id)
        online.handle(stateJSON(current: 1))
        #expect(online.game.players[0].hand.map(\.id) == order)
    }

    @Test func statusChangeShowsNotice() throws {
        let online = try OnlineGame(server: "ws://localhost:8080", name: "Mathieu")
        online.handle(stateJSON(annaStatus: "human"))
        #expect(online.notice == nil)
        online.handle(stateJSON(annaStatus: "computer"))
        #expect(online.notice == "De computer speelt voor Anna tot die terug is.")
        online.handle(stateJSON(annaStatus: "human"))
        #expect(online.notice == "Anna is weer terug.")
    }

    @Test func roundResultAppearsOnce() throws {
        let online = try OnlineGame(server: "ws://localhost:8080", name: "Mathieu")
        let result = #"{"round":2,"winner":1,"rows":[{"p":0,"points":30,"total":42},{"p":1,"points":0,"total":5},{"p":2,"points":8,"total":8}],"gameOver":false,"champions":[]}"#
        online.handle(stateJSON(phase: "roundOver", result: result))
        let shown = try #require(online.game.roundResult)
        #expect(shown.humanWon)
        #expect(shown.rows.map(\.name) == ["Jij", "Bram", "Anna"])
        online.game.newRound() // Volgende ronde: klaar melden
        #expect(online.game.roundResult == nil)
        online.handle(stateJSON(phase: "roundOver", result: result))
        #expect(online.game.roundResult == nil, "na Volgende ronde niet opnieuw tonen")
    }

    @Test func badServerAddressIsRefused() {
        #expect(throws: (any Error).self) { try OnlineGame(server: "http://example.com", name: "X") }
    }
}
