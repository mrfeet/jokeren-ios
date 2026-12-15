import Testing
@testable import Jokeren

@Suite("Combinaties controleren")
struct AnalyzeTests {
    // MARK: Sets

    @Test func setOfThree() throws {
        let info = try #require(analyze(cards("9S 9H 9D")))
        #expect(info.type == .set)
        #expect(info.value == 27)
    }

    @Test func setOfFour() throws {
        let info = try #require(analyze(cards("BS BH BD BC")))
        #expect(info.value == 40)
    }

    @Test func setOfAcesCountsEleven() throws {
        let info = try #require(analyze(cards("AS AH AD")))
        #expect(info.value == 33)
    }

    @Test func setWithDuplicateSuitIsInvalid() {
        #expect(analyze(cards("9S 9S 9H")) == nil)
    }

    @Test func setOfFiveIsInvalid() {
        #expect(analyze(cards("9S 9H 9D 9C *")) == nil)
    }

    @Test func setWithJokerTakesMissingSuit() throws {
        let info = try #require(analyze(cards("7S 7H *")))
        #expect(info.type == .set)
        #expect(info.value == 21)
        let jokerSlot = try #require(info.layout.first { $0.card.isJoker })
        #expect(jokerSlot.rank == 7)
        #expect(jokerSlot.suit != .spades && jokerSlot.suit != .hearts)
    }

    // MARK: Rijen

    @Test func simpleRun() throws {
        let info = try #require(analyze(cards("5H 6H 7H")))
        #expect(info.type == .run)
        #expect(info.value == 18)
        #expect(info.layout.map(\.rank) == [5, 6, 7])
    }

    @Test func runOrderDoesNotMatter() throws {
        let info = try #require(analyze(cards("7H 5H 6H")))
        #expect(info.layout.map(\.rank) == [5, 6, 7])
    }

    @Test func runWithFaceCards() throws {
        let info = try #require(analyze(cards("10C BC VC HC")))
        #expect(info.value == 40)
    }

    @Test func aceLowRun() throws {
        let info = try #require(analyze(cards("AD 2D 3D")))
        #expect(info.value == 6)
        #expect(info.layout.map(\.rank) == [1, 2, 3])
    }

    @Test func aceHighRun() throws {
        let info = try #require(analyze(cards("VS HS AS")))
        #expect(info.value == 31)
        #expect(info.layout.map(\.rank) == [12, 13, 14])
    }

    @Test func runCannotWrapAround() {
        #expect(analyze(cards("HS AS 2S")) == nil)
    }

    @Test func mixedSuitsAreNotARun() {
        #expect(analyze(cards("5H 6S 7H")) == nil)
    }

    @Test func runWithGapIsInvalid() {
        #expect(analyze(cards("5H 6H 8H")) == nil)
    }

    @Test func jokerFillsGap() throws {
        let info = try #require(analyze(cards("5H * 7H")))
        #expect(info.layout.map(\.rank) == [5, 6, 7])
        #expect(info.layout[1].card.isJoker)
        #expect(info.value == 18)
    }

    @Test func jokerExtendsRunUpwards() throws {
        let info = try #require(analyze(cards("BC VC HC *")))
        #expect(info.layout.map(\.rank) == [11, 12, 13, 14])
        #expect(info.value == 41)
    }

    @Test func jokerExtendsDownwardsWhenTopIsAce() throws {
        let info = try #require(analyze(cards("VC HC AC *")))
        #expect(info.layout.map(\.rank) == [11, 12, 13, 14])
    }

    @Test func twoJokersFillTwoGaps() throws {
        let info = try #require(analyze(cards("3S * * 6S")))
        #expect(info.layout.map(\.rank) == [3, 4, 5, 6])
    }

    @Test func fullRunOfThirteen() throws {
        let info = try #require(analyze(cards("AH 2H 3H 4H 5H 6H 7H 8H 9H 10H BH VH HH")))
        #expect(info.layout.count == 13)
    }

    // MARK: Algemene regels

    @Test func needsAtLeastThreeCards() {
        #expect(analyze(cards("5H 6H")) == nil)
        #expect(analyze([]) == nil)
    }

    @Test func needsAtLeastTwoNaturalCards() {
        #expect(analyze(cards("5H * *")) == nil)
        #expect(analyze(cards("* * *")) == nil)
    }
}
