import SwiftUI

/// Het vuurwerk als je het spel wint: welke pijlen er wanneer afgaan, en waar elke vonk dan is.
///
/// Alles volgt uit de verstreken tijd, dus er is geen toestand die per beeld bijgewerkt wordt.
/// Posities zijn een deel van het scherm (0...1), afstanden een deel van de kortste zijde.
struct Fireworks {
    struct Spark {
        let angle: Double
        let reach: Double
        /// Hoe lang de vonk te zien is, in seconden.
        let life: Double
    }

    struct Rocket: Identifiable {
        let id: Int
        /// Moment van vertrek, in seconden na het begin.
        let launch: Double
        let x: Double
        let y: Double
        let hue: Double
        let sparks: [Spark]

        var burst: Double { launch + Fireworks.climb }
        var end: Double { burst + (sparks.map(\.life).max() ?? 0) }
    }

    /// Zo lang is een pijl onderweg voordat hij uit elkaar spat.
    static let climb = 0.8
    let rockets: [Rocket]
    var duration: Double { rockets.map(\.end).max() ?? 0 }

    init() {
        // Eerst om en om links en rechts, daarna een finale met pijlen vlak na elkaar.
        let show: [Double] = (0..<13).map { 0.4 + Double($0) * 0.6 }
        let finale: [Double] = (0..<8).map { 8.6 + Double($0) * 0.16 }
        let launches = show + finale
        rockets = launches.enumerated().map { Self.rocket($0.offset, launch: $0.element) }
    }

    private static func rocket(_ index: Int, launch: Double) -> Rocket {
        let x: Double = index.isMultiple(of: 2) ? .random(in: 0.12...0.48) : .random(in: 0.52...0.88)
        // Meestal boven de uitslag, soms eronder.
        let y: Double = index % 4 == 3 ? .random(in: 0.72...0.82) : .random(in: 0.1...0.34)
        let reach = Double.random(in: 0.24...0.4)
        let count = 56
        let sparks = (0..<count).map { spark -> Spark in
            let turn = (Double(spark) + Double.random(in: -0.3...0.3)) / Double(count)
            let part: Double = spark.isMultiple(of: 3) ? .random(in: 0.35...0.6) : .random(in: 0.85...1)
            return Spark(angle: turn * 2 * Double.pi, reach: reach * part, life: .random(in: 1.3...2))
        }
        return Rocket(id: index, launch: launch, x: x, y: y, hue: .random(in: 0..<1), sparks: sparks)
    }

    /// Waar een vonk `age` seconden na de knal is: eerst snel naar buiten, daarna langzaam omlaag.
    static func offset(of spark: Spark, age: Double) -> CGVector {
        let out = spark.reach * (1 - exp(-3 * age))
        return CGVector(dx: cos(spark.angle) * out, dy: sin(spark.angle) * out + 0.05 * age * age)
    }

    func draw(in context: GraphicsContext, size: CGSize, at time: Double) {
        for rocket in rockets where time >= rocket.launch && time < rocket.end {
            let center = CGPoint(x: rocket.x * size.width, y: rocket.y * size.height)
            if time < rocket.burst {
                drawClimb(to: center, progress: (time - rocket.launch) / Self.climb, in: context, size: size)
            } else {
                drawBurst(rocket, at: center, age: time - rocket.burst, in: context, size: size)
            }
        }
    }

    private func drawClimb(to center: CGPoint, progress: Double, in context: GraphicsContext, size: CGSize) {
        func height(_ p: Double) -> CGFloat {
            let eased = 1 - pow(1 - max(0, p), 2)
            return size.height + (center.y - size.height) * eased
        }
        var trail = Path()
        trail.move(to: CGPoint(x: center.x, y: height(progress - 0.12)))
        trail.addLine(to: CGPoint(x: center.x, y: height(progress)))
        context.stroke(trail, with: .color(.gold.opacity(0.9)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
    }

    private func drawBurst(_ rocket: Rocket, at center: CGPoint, age: Double, in context: GraphicsContext, size: CGSize) {
        let unit = min(size.width, size.height)
        func point(_ spark: Spark, _ age: Double) -> CGPoint {
            let offset = Self.offset(of: spark, age: max(0, age))
            return CGPoint(x: center.x + offset.dx * unit, y: center.y + offset.dy * unit)
        }
        for (index, spark) in rocket.sparks.enumerated() where age < spark.life {
            // De binnenste vonken zijn goud, de buitenste hebben de kleur van de pijl.
            let color = index.isMultiple(of: 3) ? Color.gold : Color(hue: rocket.hue, saturation: 0.65, brightness: 1)
            let fade = 1 - pow(age / spark.life, 2)
            var trail = Path()
            trail.move(to: point(spark, age - 0.09))
            trail.addLine(to: point(spark, age))
            context.stroke(trail, with: .color(color.opacity(fade)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
    }
}

/// Plays the fireworks once, with the victory tune. With Reduce Motion there is a still image, also with the tune.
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
            start = .now
            music.play()
            guard (try? await Task.sleep(for: .seconds(fireworks.duration))) != nil else { return }
            isDone = true
        }
        .onChange(of: scenePhase) { _, phase in if phase == .background { music.stop() } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
