import SwiftUI

/// De achterkanten waaruit de speler kan kiezen bij Nieuw spel.
enum CardBackStyle: String, CaseIterable, Identifiable {
    case classic, diamonds, jokerStar, candyStripe, dots, artDeco, waves, starryNight

    var id: String { rawValue }

    /// Sleutel in UserDefaults.
    static let settingKey = "cardBack"
    static let standard: CardBackStyle = .classic

    /// De gekozen stijl; een onbekende of lege waarde wordt de standaard.
    static func from(_ raw: String?) -> CardBackStyle {
        raw.flatMap(CardBackStyle.init(rawValue:)) ?? standard
    }

    var background: Color {
        switch self {
        case .classic: return .cardBack
        case .diamonds: return Color(hex: 0x1E3A6E)
        case .jokerStar: return Color(hex: 0x4B1D8C)
        case .candyStripe: return Color(hex: 0xB3262E)
        case .dots: return Color(hex: 0x0F6B6B)
        case .artDeco: return Color(hex: 0x151515)
        case .waves: return Color(hex: 0x1D5FA8)
        case .starryNight: return Color(hex: 0x0E1A3A)
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

struct CardBack: View {
    var width: CGFloat = 52
    /// Een vaste stijl (voor de keuzelijst); zonder stijl de gekozen achterkant.
    var style: CardBackStyle?

    @AppStorage(CardBackStyle.settingKey) private var chosen = CardBackStyle.standard.rawValue

    var body: some View {
        let radius = width * 0.13
        let current = style ?? CardBackStyle.from(chosen)
        CardBackPattern(style: current)
            .background(current.background)
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.white, lineWidth: max(1, width * 0.04)))
            .frame(width: width, height: width * 1.42)
            .accessibilityHidden(true)
    }
}

/// Tekent het patroon in een raster van 100 × 142, geschaald naar de kaart.
private struct CardBackPattern: View {
    let style: CardBackStyle

    private static let gold = Color(hex: 0xF2C24F)
    private static let cream = Color(hex: 0xF4EBDD)
    private static let decoGold = Color(hex: 0xD9B45A)

    var body: some View {
        Canvas { context, size in
            let scale = size.width / 100
            context.scaleBy(x: scale, y: size.height / 142)
            // Lijnen nooit dunner dan een halve punt op het scherm.
            draw(in: &context, minLine: 0.5 / scale)
        }
    }

    private func draw(in context: inout GraphicsContext, minLine: CGFloat) {
        func line(_ width: CGFloat) -> CGFloat { max(width, minLine) }
        func frame(_ color: Color, _ opacity: Double, inset: CGFloat, width: CGFloat, radius: CGFloat = 7) {
            let rect = CGRect(x: inset, y: inset, width: 100 - 2 * inset, height: 142 - 2 * inset)
            context.stroke(Path(roundedRect: rect, cornerRadius: radius),
                           with: .color(color.opacity(opacity)), lineWidth: line(width))
        }
        func diagonals(spacing: CGFloat, color: Color, width: CGFloat) {
            var path = Path()
            for k in stride(from: CGFloat(-150), through: 260, by: spacing) {
                path.move(to: CGPoint(x: k, y: 0)); path.addLine(to: CGPoint(x: k + 142, y: 142))
                path.move(to: CGPoint(x: k, y: 142)); path.addLine(to: CGPoint(x: k + 142, y: 0))
            }
            context.stroke(path, with: .color(color), lineWidth: line(width))
        }

        switch style {
        case .classic:
            frame(.white, 0.45, inset: 9, width: 1)

        case .diamonds:
            diagonals(spacing: 10, color: .white.opacity(0.28), width: 0.8)
            frame(.white, 0.7, inset: 7, width: 1.2)
            let diamond = Path { p in
                p.addLines([CGPoint(x: 50, y: 52), CGPoint(x: 66, y: 71), CGPoint(x: 50, y: 90), CGPoint(x: 34, y: 71)])
                p.closeSubpath()
            }
            context.fill(diamond, with: .color(style.background))
            context.stroke(diamond, with: .color(.white), lineWidth: line(1.4))

        case .jokerStar:
            for (row, y) in stride(from: CGFloat(8), to: 142, by: 16).enumerated() {
                for x in stride(from: row % 2 == 0 ? CGFloat(8) : 16, to: 100, by: 16) {
                    context.fill(Self.star(center: CGPoint(x: x, y: y), outer: 3, inner: 1.3),
                                 with: .color(Self.gold.opacity(0.35)))
                }
            }
            let circle = Path(ellipseIn: CGRect(x: 26, y: 47, width: 48, height: 48))
            context.fill(circle, with: .color(Color(hex: 0x3A1470)))
            context.stroke(circle, with: .color(Self.gold), lineWidth: line(1.5))
            context.fill(Self.star(center: CGPoint(x: 50, y: 72), outer: 17, inner: 7), with: .color(Self.gold))
            frame(Self.gold, 0.9, inset: 7, width: 1.2)

        case .candyStripe:
            var stripes = Path()
            for k in stride(from: CGFloat(-150), to: 120, by: 9) {
                stripes.addLines([CGPoint(x: k, y: 0), CGPoint(x: k + 4.5, y: 0),
                                  CGPoint(x: k + 146.5, y: 142), CGPoint(x: k + 142, y: 142)])
                stripes.closeSubpath()
            }
            context.fill(stripes, with: .color(Self.cream))
            context.stroke(Path(roundedRect: CGRect(x: 12, y: 12, width: 76, height: 118), cornerRadius: 6),
                           with: .color(Self.cream), lineWidth: line(3))

        case .dots:
            var dots = Path()
            for (row, y) in stride(from: CGFloat(0), to: 150, by: 10).enumerated() {
                for x in stride(from: row % 2 == 0 ? CGFloat(0) : 5, to: 105, by: 10) {
                    dots.addEllipse(in: CGRect(x: x - 2, y: y - 2, width: 4, height: 4))
                }
            }
            context.fill(dots, with: .color(Self.cream.opacity(0.55)))
            frame(Self.cream, 0.9, inset: 7, width: 1.2)

        case .artDeco:
            let base = CGPoint(x: 50, y: 128)
            var rays = Path()
            for i in 0...12 {
                let angle = CGFloat.pi + CGFloat(i) * CGFloat.pi / 12
                rays.move(to: base)
                rays.addLine(to: CGPoint(x: 50 + 120 * cos(angle), y: 128 + 120 * sin(angle)))
            }
            context.stroke(rays, with: .color(Self.decoGold.opacity(0.55)), lineWidth: line(0.7))
            var arcs = Path()
            for r in [CGFloat(22), 34, 46] {
                arcs.move(to: CGPoint(x: 50 - r, y: 128))
                arcs.addArc(center: base, radius: r, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            }
            context.stroke(arcs, with: .color(Self.decoGold), lineWidth: line(1))
            frame(Self.decoGold, 1, inset: 6, width: 1.2, radius: 4)
            frame(Self.decoGold, 0.7, inset: 9.5, width: 0.6, radius: 2)
            context.stroke(Self.diamond(center: CGPoint(x: 50, y: 34), dx: 8, dy: 12),
                           with: .color(Self.decoGold), lineWidth: line(1.2))
            context.fill(Self.diamond(center: CGPoint(x: 50, y: 34), dx: 4, dy: 6), with: .color(Self.decoGold))

        case .waves:
            var waves = Path()
            for y in stride(from: CGFloat(6), to: 150, by: 9) {
                waves.move(to: CGPoint(x: -10, y: y))
                for x in stride(from: CGFloat(-10), to: 110, by: 20) {
                    waves.addQuadCurve(to: CGPoint(x: x + 10, y: y), control: CGPoint(x: x + 5, y: y - 5))
                    waves.addQuadCurve(to: CGPoint(x: x + 20, y: y), control: CGPoint(x: x + 15, y: y + 5))
                }
            }
            context.stroke(waves, with: .color(.white.opacity(0.4)), lineWidth: line(1.2))
            frame(.white, 0.85, inset: 7, width: 1.2)

        case .starryNight:
            var random = SeededRandom(seed: 7)
            for _ in 0..<55 {
                let x = 4 + 92 * random.next(), y = 4 + 134 * random.next()
                let r: CGFloat = [0.5, 0.6, 0.8, 1.1][Int(random.next() * 4) % 4]
                let opacity: Double = [0.5, 0.7, 0.9][Int(random.next() * 3) % 3]
                context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                             with: .color(.white.opacity(opacity)))
            }
            context.fill(Path(ellipseIn: CGRect(x: 38, y: 48, width: 32, height: 32)), with: .color(Self.gold))
            context.fill(Path(ellipseIn: CGRect(x: 47, y: 45, width: 28, height: 28)), with: .color(style.background))
            context.fill(Self.star(center: CGPoint(x: 38, y: 92), outer: 4, inner: 1.7), with: .color(Self.gold))
            frame(.white, 0.6, inset: 7, width: 1)
        }
    }

    private static func star(center: CGPoint, outer: CGFloat, inner: CGFloat) -> Path {
        Path { p in
            for i in 0..<10 {
                let angle = -CGFloat.pi / 2 + CGFloat(i) * CGFloat.pi / 5
                let r = i.isMultiple(of: 2) ? outer : inner
                let point = CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
                if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
            p.closeSubpath()
        }
    }

    private static func diamond(center c: CGPoint, dx: CGFloat, dy: CGFloat) -> Path {
        Path { p in
            p.addLines([CGPoint(x: c.x, y: c.y - dy), CGPoint(x: c.x + dx, y: c.y),
                        CGPoint(x: c.x, y: c.y + dy), CGPoint(x: c.x - dx, y: c.y)])
            p.closeSubpath()
        }
    }
}

/// Vaste reeks "willekeurige" getallen, zodat de sterrenhemel altijd hetzelfde is.
private struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    /// Een getal van 0 tot 1.
    mutating func next() -> CGFloat {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat(state >> 11) / CGFloat(1 << 53)
    }
}

/// De keuze van de achterkant bij Spelopties.
struct CardBackPicker: View {
    @Binding var selection: String
    private let width: CGFloat = 44

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(CardBackStyle.allCases) { style in
                    let selected = CardBackStyle.from(selection) == style
                    Button { selection = style.rawValue } label: {
                        VStack(spacing: 6) {
                            CardBack(width: width, style: style)
                                .shadow(color: .black.opacity(0.25), radius: 1.5, x: 0, y: 1)
                                .padding(4)
                                .overlay(RoundedRectangle(cornerRadius: width * 0.13 + 4)
                                    .stroke(selected ? Color.accentColor : .clear, lineWidth: 2.5))
                            Text(L.cardBackName(style))
                                .font(.caption2)
                                .foregroundStyle(selected ? Color.primary : Color.secondary)
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L.cardBackName(style))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }
    }
}
