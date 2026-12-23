import SwiftUI

/// Een blok in de uitleg van de spelregels (`Strings.rules`).
enum RuleTopic: Hashable {
    case cards, turn, combinations, jokers, goingDown, adding, scoring
}

/// De spelregels als los scherm, geopend vanaf de speeltafel.
struct RulesView: View {
    let minOpen: Int
    var jokerToHand = true
    var exactSetSwap = false
    var freeSingleDiscard = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            RulesList(minOpen: minOpen, jokerToHand: jokerToHand, exactSetSwap: exactSetSwap,
                      freeSingleDiscard: freeSingleDiscard)
                .toolbar { Button(L.done) { dismiss() } }
        }
    }
}

/// De spelregels met kaartvoorbeelden, voor de gegeven spelopties.
struct RulesList: View {
    let minOpen: Int
    var jokerToHand = true
    var exactSetSwap = false
    var freeSingleDiscard = false

    var body: some View {
        List(L.rules(minOpen: minOpen, jokerToHand: jokerToHand, exactSetSwap: exactSetSwap,
                     freeSingleDiscard: freeSingleDiscard), id: \.topic) { rule in
            VStack(alignment: .leading, spacing: 4) {
                Text(rule.title).font(.headline)
                Text(rule.text)
                RuleExamples(topic: rule.topic, minOpen: minOpen)
            }
            .padding(.vertical, 4)
        }
        .navigationTitle(L.rulesTitle)
    }
}

/// De kaarten in de voorbeelden.
enum RuleExample {
    static let set = cards([(8, .spades), (8, .hearts), (8, .diamonds)])
    static let run = cards([(5, .hearts), (6, .hearts), (7, .hearts)])
    static let aroundCorner = cards([(13, .spades), (1, .spades), (2, .spades)])
    static let sameSuit = cards([(8, .spades), (8, .spades), (8, .diamonds)])
    static let withJoker = cards([(9, .clubs), nil, (11, .clubs)])
    static let addToRun = cards([(8, .hearts)])
    static let swapForJoker = cards([(10, .clubs)])
    static let penalties = cards([nil, (1, .hearts), (13, .spades), (7, .diamonds)])

    /// Van weinig naar veel punten: 33, 42 en 52.
    private static let openings = [
        [set, cards([(2, .clubs), (3, .clubs), (4, .clubs)])],
        [cards([(10, .spades), (10, .hearts), (10, .diamonds)]), cards([(3, .clubs), (4, .clubs), (5, .clubs)])],
        [cards([(12, .spades), (12, .hearts), (12, .diamonds), (12, .clubs)]),
         cards([(3, .hearts), (4, .hearts), (5, .hearts)])],
    ]

    /// Combinaties die samen net genoeg zijn om uit te komen; nil als geen voorbeeld genoeg punten heeft.
    static func opening(minOpen: Int) -> [MeldInfo]? {
        openings.map { $0.compactMap { analyze($0) } }
            .first { $0.reduce(0) { $0 + $1.value } >= minOpen }
    }

    private static func cards(_ list: [(Int, Suit)?]) -> [Card] {
        list.enumerated().map { Card(id: $0.offset, suit: $0.element?.1, rank: $0.element?.0 ?? 0) }
    }
}

private struct RuleExamples: View {
    let topic: RuleTopic
    let minOpen: Int
    @AppStorage(DisplaySize.settingKey) private var displaySizeRaw = DisplaySize.standard.rawValue

    private var cardWidth: CGFloat { 38 * DisplaySize.from(displaySizeRaw).cardScale }

    var body: some View {
        switch topic {
        case .cards, .turn:
            EmptyView()
        case .combinations:
            FlowLayout(spacing: 16) {
                example(L.exampleSet, valid: true) { row(RuleExample.set) }
                example(L.exampleRun, valid: true) { row(RuleExample.run) }
            }
            example(L.exampleSameSuit, valid: false) { row(RuleExample.sameSuit) }
            example(L.exampleAroundCorner, valid: false) { row(RuleExample.aroundCorner) }
        case .jokers:
            example(L.exampleJoker) { row(RuleExample.withJoker) }
        case .goingDown:
            if let melds = RuleExample.opening(minOpen: minOpen) {
                example(L.exampleOpening(melds.map(\.value))) {
                    FlowLayout(spacing: 12) {
                        ForEach(melds.indices, id: \.self) { row(melds[$0].layout.map(\.card)) }
                    }
                }
            }
        case .adding:
            example(L.exampleAdd) { move(RuleExample.addToRun, to: RuleExample.run) }
            example(L.exampleSwap) { move(RuleExample.swapForJoker, to: RuleExample.withJoker) }
        case .scoring:
            example(L.examplePenalty) {
                HStack(spacing: 10) {
                    ForEach(RuleExample.penalties) { card in
                        VStack(spacing: 2) {
                            CardView(card: card, width: cardWidth)
                            Text("\(card.penalty)").font(.caption.bold())
                        }
                    }
                }
            }
        }
    }

    /// Een voorbeeld met een regel uitleg eronder. `valid` zet er een vinkje of kruisje bij.
    private func example(_ caption: String, valid: Bool? = nil, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            content()
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let valid {
                    Image(systemName: valid ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(valid ? .green : .red)
                        .accessibilityHidden(true)
                }
                Text(caption).foregroundStyle(.secondary)
            }
            .font(.footnote)
        }
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }

    /// Een kaart uit de hand met een pijl naar de combinatie op tafel.
    private func move(_ hand: [Card], to meld: [Card]) -> some View {
        HStack(spacing: 8) {
            row(hand)
            Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
            row(meld)
        }
    }

    private func row(_ cards: [Card]) -> some View {
        let jokers = analyze(cards)?.layout.filter(\.card.isJoker) ?? []
        return HStack(spacing: -cardWidth * 0.4) {
            ForEach(cards) { card in
                CardView(card: card, width: cardWidth,
                         jokerLabel: jokers.first { $0.card == card }.map { rankLabel($0.rank) + $0.suit.symbol })
            }
        }
    }
}
