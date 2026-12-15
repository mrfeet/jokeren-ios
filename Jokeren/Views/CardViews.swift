import SwiftUI

extension Color {
    static let felt = Color(red: 0.07, green: 0.38, blue: 0.25)
    static let feltDark = Color(red: 0.03, green: 0.22, blue: 0.14)
    static let gold = Color(red: 0.95, green: 0.76, blue: 0.31)
    static let cardFace = Color(red: 1.0, green: 0.99, blue: 0.97)
    static let cardRed = Color(red: 0.75, green: 0.15, blue: 0.18)
    static let jokerPurple = Color(red: 0.42, green: 0.17, blue: 0.71)
    static let cardBack = Color(red: 0.55, green: 0.14, blue: 0.18)
}

struct CardView: View {
    let card: Card
    var width: CGFloat = 52
    /// Voor een joker in een combinatie: welke kaart hij voorstelt.
    var jokerLabel: String?

    private var radius: CGFloat { width * 0.13 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: radius)
                .fill(card.isJoker
                      ? AnyShapeStyle(LinearGradient(colors: [.cardFace, Color(red: 1, green: 0.9, blue: 0.64)],
                                                     startPoint: .top, endPoint: .bottom))
                      : AnyShapeStyle(Color.cardFace))

            if let suit = card.suit {
                VStack(spacing: -2) {
                    Text(rankLabel(card.rank))
                        .font(.system(size: width * 0.32, weight: .bold, design: .rounded))
                    Text(suit.symbol)
                        .font(.system(size: width * 0.26))
                }
                .padding(.leading, width * 0.08)
                .padding(.top, width * 0.05)

                Text(suit.symbol)
                    .font(.system(size: width * 0.55))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(width * 0.08)
            } else {
                Text(L.jokerLabel)
                    .font(.system(size: width * 0.17, weight: .heavy))
                    .foregroundStyle(Color.jokerPurple)
                    .padding(.leading, width * 0.08)
                    .padding(.top, width * 0.07)
                Text("🃏")
                    .font(.system(size: width * 0.5))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let jokerLabel {
                    Text(jokerLabel)
                        .font(.system(size: width * 0.2, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3)
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 3))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(width * 0.06)
                }
            }
        }
        .frame(width: width, height: width * 1.42)
        .foregroundStyle(card.suit?.isRed == true ? Color.cardRed : Color.black)
        .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.black.opacity(0.2), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 1.5, x: 0, y: 1)
        .accessibilityElement()
        .accessibilityLabel(card.isJoker ? (jokerLabel.map { L.jokerAs($0) } ?? L.joker) : card.name)
    }
}

struct CardBack: View {
    var width: CGFloat = 52

    var body: some View {
        let radius = width * 0.13
        RoundedRectangle(cornerRadius: radius)
            .fill(Color.cardBack)
            .overlay(
                RoundedRectangle(cornerRadius: max(radius - 2, 1))
                    .inset(by: width * 0.09)
                    .stroke(Color.white.opacity(0.45), lineWidth: 1)
            )
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.white, lineWidth: max(1, width * 0.04)))
            .frame(width: width, height: width * 1.42)
    }
}

/// Zet kinderen naast elkaar en begint een nieuwe regel als het niet meer past.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct PillButton: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(primary ? Color.gold : Color.cardFace, in: Capsule())
            .foregroundStyle(.black)
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }
}

struct OpenedBadge: View {
    var body: some View {
        Text(L.openedBadge)
            .font(.caption2.bold())
            .padding(.horizontal, 5)
            .background(Color.gold, in: RoundedRectangle(cornerRadius: 4))
            .foregroundStyle(.black)
    }
}

/// Een combinatie: op tafel (tikbaar) of klaargelegd.
struct MeldView: View {
    let title: String
    let info: MeldInfo
    var cardWidth: CGFloat = 40
    var highlight = false
    var swapHighlight = false
    var onTapMeld: (() -> Void)?
    var onTapJoker: ((Slot) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).opacity(0.85)
            HStack(spacing: -cardWidth * 0.4) {
                ForEach(info.layout, id: \.card.id) { slot in
                    if slot.card.isJoker {
                        CardView(card: slot.card, width: cardWidth,
                                 jokerLabel: rankLabel(slot.rank) + slot.suit.symbol)
                            .overlay(RoundedRectangle(cornerRadius: cardWidth * 0.13)
                                .stroke(swapHighlight ? Color.jokerPurple : .clear, lineWidth: 3))
                            .onTapGesture {
                                if let onTapJoker { onTapJoker(slot) } else { onTapMeld?() }
                            }
                    } else {
                        CardView(card: slot.card, width: cardWidth)
                    }
                }
            }
        }
        .padding(6)
        .background(Color.black.opacity(highlight ? 0.3 : 0.15), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(highlight ? Color.gold.opacity(0.8) : .clear, lineWidth: 2))
        .contentShape(Rectangle())
        .onTapGesture { onTapMeld?() }
    }
}
