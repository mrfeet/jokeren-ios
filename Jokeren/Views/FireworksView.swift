import SwiftUI

/// The fireworks when you win the game: which rockets go off when, and where each spark is at that time.
///
/// Everything follows from the elapsed time, so there is no state that is updated per frame.
/// Positions are a fraction of the screen (0...1), distances a fraction of the shortest side.
struct Fireworks {
    /// The kinds of bursts, as in a real show.
    enum Kind: CaseIterable {
        /// A full ball of colored sparks.
        case peony
        /// A ball of which the sparks leave long trails.
        case chrysanthemum
        /// Gold that hangs in the air for a long time and slowly droops.
        case willow
        /// A few thick arms, like the leaves of a palm tree.
        case palm
        /// A tilted ring with a small ball in it.
        case ring
        /// A ball that ends in twinkling silver.
        case glitter
    }

    struct RGB {
        var r: Double, g: Double, b: Double

        static let white = RGB(r: 1, g: 1, b: 1)
        static let silver = RGB(r: 0.88, g: 0.93, b: 1)
        static let gold = RGB(r: 1, g: 0.72, b: 0.28)
        static let ember = RGB(r: 1, g: 0.45, b: 0.12)

        func mixed(with other: RGB, _ part: Double) -> RGB {
            let p = min(1, max(0, part))
            return RGB(r: r + (other.r - r) * p, g: g + (other.g - g) * p, b: b + (other.b - b) * p)
        }

        func color(_ opacity: Double) -> Color { Color(red: r, green: g, blue: b, opacity: opacity) }
    }

    struct Spark {
        /// Where the spark ends up without gravity.
        let reach: CGVector
        /// How long the spark is visible, in seconds.
        let life: Double
        /// Sparks that fly towards you are brighter than those that fly away.
        let brightness: Double
        /// So that the sparks do not all twinkle at the same time.
        let phase: Double
        /// Belongs to the small ball in the middle, which has the second color.
        let isCore: Bool
    }

    /// A glowing bit that falls off the rocket on its way up.
    struct Ember {
        /// Where on the way up it comes loose (0...1).
        let part: Double
        let drift: CGVector
        let life: Double
    }

    struct Rocket: Identifiable {
        let id: Int
        /// Moment of departure, in seconds after the start.
        let launch: Double
        let x: Double
        let y: Double
        /// Rockets do not go up perfectly straight.
        let startX: Double
        let kind: Kind
        let color: RGB
        let second: RGB
        let sparks: [Spark]
        let embers: [Ember]
        /// Part of the quick succession at the end.
        let isFinale: Bool

        var burst: Double { launch + Fireworks.climb }
        var end: Double { burst + (sparks.map(\.life).max() ?? 0) }
    }

    /// How long a rocket is on its way before it bursts.
    static let climb = 0.8
    let rockets: [Rocket]
    let duration: Double

    init() {
        // First alternating left and right, then a finale with rockets in quick succession.
        let show: [Double] = (0..<13).map { 0.4 + Double($0) * 0.6 }
        let finale: [Double] = (0..<8).map { 8.6 + Double($0) * 0.16 }
        // Every kind comes by before one is repeated, in a different order each time.
        var kinds = Kind.allCases.shuffled() + Kind.allCases.shuffled() + [.chrysanthemum]
        // The slow gold is for the very end; the quick kinds lead up to it.
        kinds += [.peony, .ring, .glitter, .peony, .chrysanthemum, .palm].shuffled() + [.willow, .willow]
        let colors = (0..<4).flatMap { _ in Self.palette.shuffled() }
        rockets = (show + finale).enumerated().map { index, launch in
            Self.rocket(index, launch: launch, kind: kinds[index], colors: colors[index], isFinale: index >= show.count)
        }
        duration = rockets.map(\.end).max() ?? 0
    }

    /// Colors that go well together: the outside and the core, or the start and the end.
    private static let palette: [(RGB, RGB)] = [
        (RGB(r: 1, g: 0.2, b: 0.2), .gold),
        (RGB(r: 0.25, g: 0.5, b: 1), .silver),
        (RGB(r: 0.25, g: 1, b: 0.4), RGB(r: 0.8, g: 0.35, b: 1)),
        (RGB(r: 0.75, g: 0.3, b: 1), RGB(r: 0.3, g: 0.95, b: 1)),
        (RGB(r: 1, g: 0.35, b: 0.7), .silver),
        (RGB(r: 0.2, g: 0.9, b: 1), RGB(r: 1, g: 0.4, b: 0.7)),
        (RGB(r: 1, g: 0.55, b: 0.15), RGB(r: 0.3, g: 0.55, b: 1)),
    ]

    private static func rocket(_ index: Int, launch: Double, kind: Kind, colors: (RGB, RGB), isFinale: Bool) -> Rocket {
        let x: Double = index.isMultiple(of: 2) ? .random(in: 0.14...0.46) : .random(in: 0.54...0.86)
        // Usually above the result, sometimes below it.
        let y: Double = index % 4 == 3 && kind != .willow ? .random(in: 0.7...0.82) : .random(in: 0.1...0.32)
        let size = Double.random(in: 0.85...1.15)
        let color: RGB = kind == .willow || kind == .palm ? .gold : colors.0
        let embers = (0..<26).map { ember in
            Ember(part: (Double(ember) + .random(in: 0...1)) / 26,
                  drift: CGVector(dx: .random(in: -0.05...0.05), dy: .random(in: 0.02...0.1)),
                  life: .random(in: 0.25...0.55))
        }
        return Rocket(id: index, launch: launch, x: x, y: y, startX: x + .random(in: -0.08...0.08), kind: kind,
                      color: color, second: kind == .palm ? colors.0 : colors.1,
                      sparks: sparks(kind, size: size, isFinale: isFinale), embers: embers, isFinale: isFinale)
    }

    private static func sparks(_ kind: Kind, size: Double, isFinale: Bool) -> [Spark] {
        switch kind {
        case .peony: return ball(110, reach: 0.36 * size, life: 1.2...1.9) + ball(36, reach: 0.16 * size, life: 1...1.5, isCore: true)
        case .chrysanthemum: return ball(80, reach: 0.42 * size, life: 1.4...2)
        case .glitter: return ball(110, reach: 0.38 * size, life: 1.4...2)
        // At the end of the show the sky has to be empty when the tune is over.
        case .willow: return ball(80, reach: 0.4 * size, life: isFinale ? 1.7...2.2 : 2...2.9)
        case .palm:
            let turn = Double.random(in: 0...1)
            return (0..<14).flatMap { arm -> [Spark] in
                let angle = (Double(arm) + turn + .random(in: -0.2...0.2)) / 14 * 2 * .pi
                let reach = 0.42 * size * .random(in: 0.8...1.05)
                // Sparks close together make one feathery arm.
                return (0..<7).map { _ in
                    let own = angle + .random(in: -0.05...0.05), far = reach * .random(in: 0.65...1)
                    return spark(cos(own) * far, sin(own) * far, life: .random(in: 1.3...1.9))
                }
            }
        case .ring:
            let tilt = Double.random(in: 0.25...0.8), turn = Double.random(in: 0...(.pi))
            let reach = 0.4 * size
            let ring = (0..<56).map { step -> Spark in
                let angle = Double(step) / 56 * 2 * .pi
                let across = cos(angle) * reach, up = sin(angle) * tilt * reach
                return spark(across * cos(turn) - up * sin(turn), across * sin(turn) + up * cos(turn),
                             life: .random(in: 1.4...1.7))
            }
            return ring + ball(50, reach: 0.17 * size, life: 1.1...1.6, isCore: true)
        }
    }

    /// Sparks evenly in all directions in space, seen from the front.
    private static func ball(_ count: Int, reach: Double, life: ClosedRange<Double>, isCore: Bool = false) -> [Spark] {
        (0..<count).map { index in
            let depth = 1 - 2 * (Double(index) + 0.5) / Double(count)
            // The golden angle spreads the sparks without visible rows.
            let angle = Double(index) * 2.39996 + .random(in: -0.2...0.2)
            let radius = (1 - depth * depth).squareRoot() * reach * .random(in: 0.92...1.04)
            return spark(cos(angle) * radius, sin(angle) * radius, life: .random(in: life),
                         brightness: 0.8 + 0.2 * depth, isCore: isCore)
        }
    }

    private static func spark(_ dx: Double, _ dy: Double, life: Double, brightness: Double = 1,
                              isCore: Bool = false) -> Spark {
        Spark(reach: CGVector(dx: dx, dy: dy), life: life, brightness: brightness,
              phase: .random(in: 0...(2 * .pi)), isCore: isCore)
    }
}

// MARK: - Motion

extension Fireworks.Kind {
    /// How strongly the air slows the sparks down.
    fileprivate var drag: Double { self == .willow ? 2.2 : self == .palm ? 2.6 : 3.4 }
    /// The speed at which the sparks fall in the end.
    fileprivate var fall: Double { self == .willow ? 0.17 : self == .palm ? 0.2 : 0.1 }
    /// How long a trail stays visible, in seconds.
    fileprivate var trail: Double {
        switch self {
        case .peony, .ring: 0.12
        case .glitter: 0.16
        case .chrysanthemum: 0.42
        case .palm: 0.55
        case .willow: 0.75
        }
    }
    fileprivate var width: Double { self == .palm || self == .willow ? 2 : 2.6 }
}

extension Fireworks {
    /// Where a spark is `age` seconds after the bang: first quickly outwards, then slowly down.
    static func offset(of spark: Spark, kind: Kind, age: Double) -> CGVector {
        let slowed = 1 - exp(-kind.drag * age)
        return CGVector(dx: spark.reach.dx * slowed,
                        dy: spark.reach.dy * slowed + kind.fall * (age - slowed / kind.drag))
    }

    /// How bright a spark is (0...1). Most kinds twinkle before they go out.
    static func glow(of spark: Spark, kind: Kind, age: Double) -> Double {
        guard age < spark.life else { return 0 }
        let part = age / spark.life
        let fade = (1 - pow(part, 3)) * spark.brightness
        let start = kind == .glitter ? 0.35 : 0.6
        guard kind != .palm, part > start else { return fade }
        let depth = min(1, (part - start) * 5) * (kind == .glitter ? 0.95 : 0.55)
        return fade * (1 - depth * (0.5 + 0.5 * sin(age * 34 + spark.phase)))
    }

    /// Where the rocket is on its way up.
    private static func climbing(_ rocket: Rocket, _ part: Double) -> CGPoint {
        let eased = 1 - pow(1 - min(1, max(0, part)), 2)
        return CGPoint(x: rocket.startX + (rocket.x - rocket.startX) * eased, y: 1.02 + (rocket.y - 1.02) * eased)
    }
}

// MARK: - Drawing

extension Fireworks {
    func draw(in context: GraphicsContext, size: CGSize, at time: Double) {
        var context = context
        // Light adds up: where sparks cross, it gets brighter.
        context.blendMode = .plusLighter
        for rocket in rockets where time >= rocket.launch && time < rocket.end {
            drawClimb(of: rocket, time: time - rocket.launch, in: context, size: size)
            if time >= rocket.burst {
                drawGlow(of: rocket, age: time - rocket.burst, in: context, size: size)
                drawSparks(of: rocket, age: time - rocket.burst, in: context, size: size)
            }
        }
    }

    private func drawClimb(of rocket: Rocket, time: Double, in context: GraphicsContext, size: CGSize) {
        guard time < Self.climb + 0.55 else { return }
        let unit = min(size.width, size.height)
        func point(_ part: Double) -> CGPoint {
            let place = Self.climbing(rocket, part)
            return CGPoint(x: place.x * size.width, y: place.y * size.height)
        }
        var levels = [Path](repeating: Path(), count: 3)
        for ember in rocket.embers {
            let age = time - ember.part * Self.climb
            guard age >= 0, age < ember.life else { continue }
            let from = point(ember.part)
            let place = CGPoint(x: from.x + ember.drift.dx * age * unit,
                                y: from.y + (ember.drift.dy * age + 0.15 * age * age) * unit)
            let radius = 1.5 * (1 - 0.5 * age / ember.life)
            levels[min(2, Int(age / ember.life * 3))]
                .addEllipse(in: CGRect(x: place.x - radius, y: place.y - radius, width: 2 * radius, height: 2 * radius))
        }
        for (level, path) in levels.enumerated() where !path.isEmpty {
            context.fill(path, with: .color(RGB.gold.mixed(with: .ember, Double(level) / 2).color(0.9 - 0.3 * Double(level))))
        }
        guard time < Self.climb else { return }
        let part = time / Self.climb
        func tail(_ length: Double) -> Path {
            Path { $0.move(to: point(part - length)); $0.addLine(to: point(part)) }
        }
        // The rocket burns out just before it bursts.
        let power = min(1, (1 - part) * 5)
        // Bright at the front, fading towards the back.
        context.stroke(tail(0.07), with: .color(RGB.ember.color(0.35 * power)), style: Self.round(1.4))
        context.stroke(tail(0.035), with: .color(RGB.gold.color(0.7 * power)), style: Self.round(2))
        context.stroke(tail(0.01), with: .color(RGB.gold.color(0.25 * power)), style: Self.round(8))
        context.stroke(tail(0.01), with: .color(RGB.white.color(0.9 * power)), style: Self.round(2.4))
    }

    /// The flash of the bang, and the light that hangs in the smoke afterwards.
    /// The flash stays small, because in the finale the bangs follow each other quickly.
    private func drawGlow(of rocket: Rocket, age: Double, in context: GraphicsContext, size: CGSize) {
        let unit = min(size.width, size.height)
        let center = CGPoint(x: rocket.x * size.width, y: rocket.y * size.height)
        func light(_ colors: [Color], radius: Double) {
            let area = CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
            context.fill(Path(ellipseIn: area), with: .radialGradient(Gradient(colors: colors), center: center,
                                                                      startRadius: 0, endRadius: radius))
        }
        let flash = exp(-9 * age)
        if flash > 0.02 {
            light([RGB.white.color(0.9 * flash), rocket.color.color(0.45 * flash), rocket.color.color(0)], radius: 0.15 * unit)
        }
        let haze = 0.2 * exp(-2.2 * age)
        if haze > 0.01 {
            light([rocket.color.color(haze), rocket.color.color(0.4 * haze), rocket.color.color(0)],
                  radius: (0.25 + 0.2 * (1 - exp(-3 * age))) * unit)
        }
    }

    /// All sparks with about the same brightness are drawn in one go, which is much faster than one by one.
    private func drawSparks(of rocket: Rocket, age: Double, in context: GraphicsContext, size: CGSize) {
        let unit = min(size.width, size.height)
        let kind = rocket.kind
        let center = CGPoint(x: rocket.x * size.width, y: rocket.y * size.height)
        func point(_ spark: Spark, _ age: Double) -> CGPoint {
            let offset = Self.offset(of: spark, kind: kind, age: max(0, age))
            return CGPoint(x: center.x + offset.dx * unit, y: center.y + offset.dy * unit)
        }
        /// The trail in three pieces, from the spark backwards, each fainter than the one before.
        let pieces = [(from: 0.0, to: 0.2, opacity: 1.0), (from: 0.2, to: 0.55, opacity: 0.45), (from: 0.55, to: 1, opacity: 0.18)]
        let levels = 5
        // On a large screen the sparks are thicker as well.
        let width = kind.width * max(1, unit / 500)

        for isCore in [false, true] {
            var paths = [[Path]](repeating: [Path](repeating: Path(), count: pieces.count), count: levels)
            for spark in rocket.sparks where spark.isCore == isCore {
                let glow = Self.glow(of: spark, kind: kind, age: age)
                guard glow > 0.03 else { continue }
                let level = min(levels - 1, Int(glow * Double(levels)))
                for (index, piece) in pieces.enumerated() where age > piece.from * kind.trail {
                    paths[level][index].move(to: point(spark, age - piece.from * kind.trail))
                    paths[level][index].addLine(to: point(spark, age - (piece.from + piece.to) / 2 * kind.trail))
                    paths[level][index].addLine(to: point(spark, age - piece.to * kind.trail))
                }
            }
            let (head, tail) = colors(of: rocket, isCore: isCore, age: age)
            for level in 0..<levels where !paths[level][0].isEmpty {
                let glow = (Double(level) + 0.5) / Double(levels)
                for (index, piece) in pieces.enumerated().reversed() {
                    context.stroke(paths[level][index], with: .color((index == 0 ? head : tail).color(glow * piece.opacity)),
                                   style: Self.round(width * (1 - 0.25 * Double(index))))
                }
                // A soft halo around the spark and a white-hot center make it look like light instead of paint.
                context.stroke(paths[level][0], with: .color(head.color(0.16 * glow)), style: Self.round(width * 3.5))
                context.stroke(paths[level][0], with: .color(RGB.white.color(0.65 * glow)), style: Self.round(width * 0.4))
            }
        }
    }

    /// Sparks start white-hot, then get their color; some kinds change color on the way.
    private func colors(of rocket: Rocket, isCore: Bool, age: Double) -> (head: RGB, tail: RGB) {
        let late = (age - 0.7) / 0.5
        var head = isCore ? rocket.second : rocket.color
        var tail = head
        switch rocket.kind {
        case .chrysanthemum:
            head = head.mixed(with: rocket.second, late)
            tail = .gold
        case .glitter:
            head = head.mixed(with: .silver, late)
            tail = head
        case .palm:
            head = rocket.second
            tail = .gold
        case .willow:
            tail = RGB.gold.mixed(with: .ember, late)
        case .peony, .ring:
            break
        }
        let heat = exp(-7 * age)
        return (head.mixed(with: .white, heat), tail.mixed(with: .white, heat))
    }

    private static func round(_ width: Double) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }
}

/// Plays the fireworks once, with the victory tune and a tap on the iPhone for each bang.
/// With Reduce Motion there is a still image, also with the tune and the taps.
struct FireworksView: View {
    @State private var fireworks = Fireworks()
    @State private var music = VictoryMusic()
    /// Nil until the sound is ready, so the bursts are on the beat.
    @State private var start: Date?
    @State private var isDone = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if reduceMotion {
                // In the middle of the finale, when there is a lot to see at once.
                Canvas { context, size in fireworks.draw(in: context, size: size, at: 10.2) }
            } else if !isDone {
                TimelineView(.animation) { timeline in
                    Canvas { context, size in
                        guard let start else { return }
                        fireworks.draw(in: context, size: size, at: timeline.date.timeIntervalSince(start))
                    }
                }
            }
        }
        .task {
            await music.prepare()
            // Also when the player has already moved on: `stop` then releases the audio again.
            defer { music.stop() }
            guard !Task.isCancelled else { return }
            let began = ContinuousClock.now
            start = .now
            music.play()
            await VictoryHaptics().play(fireworks.taps, from: began)
            guard (try? await Task.sleep(until: began + .seconds(fireworks.duration), clock: .continuous)) != nil
            else { return }
            isDone = true
        }
        .onChange(of: scenePhase) { _, phase in if phase == .background { music.stop() } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
