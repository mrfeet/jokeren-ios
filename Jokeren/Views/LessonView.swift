import SwiftUI

/// The lessons from start to finish: the welcome (if no lesson is chosen yet) and then the lesson at the table.
struct LessonFlow: View {
    /// Whether the lessons have been offered at the first start. Not a setting.
    static let offeredKey = "lessonsOffered"

    @State var lesson: LessonID?
    /// Start a normal game.
    var onNewGame: () -> Void
    /// Back to the overview of games.
    var onClose: () -> Void

    var body: some View {
        if let lesson {
            LessonTable(id: lesson, onNext: { self.lesson = lesson.next }, onNewGame: onNewGame, onClose: onClose)
                .id(lesson)
        } else {
            LessonWelcome(onChoose: { lesson = $0 }, onSkip: onClose)
        }
    }
}

/// One lesson: the normal game table with a balloon.
private struct LessonTable: View {
    @State private var lesson: Lesson
    var onNext: () -> Void
    var onNewGame: () -> Void
    var onClose: () -> Void

    init(id: LessonID, onNext: @escaping () -> Void, onNewGame: @escaping () -> Void, onClose: @escaping () -> Void) {
        _lesson = State(initialValue: Lesson(id))
        self.onNext = onNext
        self.onNewGame = onNewGame
        self.onClose = onClose
    }

    var body: some View {
        ContentView(game: lesson.game, lesson: lesson, onNewGame: { _ in onNewGame() }, onNextLesson: onNext,
                    onShowGames: onClose)
            .onDisappear { lesson.stop() }
    }
}

/// The first screen of the app: which lesson, and whether the texts are read aloud.
private struct LessonWelcome: View {
    var onChoose: (LessonID) -> Void
    var onSkip: () -> Void
    @AppStorage(LessonFlow.offeredKey) private var offered = false
    @AppStorage(SpeechAssistance.settingKey) private var speechOn = SpeechAssistance.standard

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Text(L.appTitle)
                    .font(.system(.largeTitle, design: .serif).bold())
                    .foregroundStyle(Color.gold)
                Text(L.lessonsWelcomeTitle)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)

                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: $speechOn) {
                        Label(L.readTextsAloud, systemImage: "speaker.wave.2.fill").font(.title3.bold())
                    }
                    .tint(Color.gold)
                    Text(L.readTextsAloudFooter).font(.footnote).opacity(0.8)
                }
                .padding(16)
                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 14))

                choice(L.learnJokeren, L.learnJokerenDetail, primary: true) { onChoose(.first) }
                choice(L.learnApp, L.learnAppDetail) { onChoose(.app) }
                choice(L.skipLessons, nil, action: onSkip)
            }
            .padding(20)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .background(
            LinearGradient(colors: [.felt, .feltDark], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
        )
        .foregroundStyle(.white)
        .onChange(of: speechOn) { _, on in
            if on {
                SystemSpeech.shared.speak(L.lessonsWelcomeSpoken, in: Language.current) {}
            } else {
                SystemSpeech.shared.stop()
            }
        }
    }

    private func choice(_ title: String, _ detail: String?, primary: Bool = false,
                        action: @escaping () -> Void) -> some View {
        Button {
            offered = true
            SystemSpeech.shared.stop()
            action()
        } label: {
            VStack(spacing: 3) {
                Text(title).font(.title3.bold())
                if let detail { Text(detail).font(.subheadline).multilineTextAlignment(.center) }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(primary ? Color.gold : Color.cardFace, in: RoundedRectangle(cornerRadius: 16))
            .foregroundStyle(.black)
        }
        .buttonStyle(.plain)
    }
}

/// All lessons, at New game.
struct LessonList: View {
    var onChoose: (LessonID) -> Void

    var body: some View {
        List {
            Section(L.learnJokeren) {
                ForEach(LessonID.allCases.filter { $0 != .app }) { row($0) }
            }
            Section {
                row(.app)
            } footer: {
                Text(L.learnAppDetail)
            }
        }
        .navigationTitle(L.lessonsTitle)
    }

    private func row(_ lesson: LessonID) -> some View {
        Button(L.lessonName(lesson)) { onChoose(lesson) }
    }
}

// MARK: - The balloon

/// Where the parts of the table are that a balloon can point to.
struct LessonSpots: PreferenceKey {
    static var defaultValue: [LessonSpot: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [LessonSpot: Anchor<CGRect>], nextValue: () -> [LessonSpot: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Lets a balloon in a lesson point to this view.
    func lessonSpot(_ spot: LessonSpot) -> some View {
        // Not `anchorPreference`: that would drop the spots inside this view, such as a joker in a meld.
        transformAnchorPreference(key: LessonSpots.self, value: .bounds) { $0[spot] = $1 }
    }
}

/// The balloon of a lesson, with a ring around the parts of the table it is about.
struct LessonBalloon: View {
    let lesson: Lesson
    let spots: [LessonSpot: Anchor<CGRect>]
    var onNext: () -> Void
    var onNewGame: () -> Void
    var onStop: () -> Void

    private static let arrow = CGSize(width: 24, height: 12)
    private static let gap: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            let bounds = CGRect(origin: .zero, size: geo.size)
            let rects = lesson.spots.compactMap { spots[$0] }.map { geo[$0] }.filter { $0.intersects(bounds) }
            let target = rects.isEmpty ? nil : rects.reduce(CGRect.null) { $0.union($1) }
            let width = min(geo.size.width - 24, 380)

            ForEach(rects.indices, id: \.self) { i in
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.cyan, lineWidth: 3)
                    .frame(width: rects[i].width + 8, height: rects[i].height + 8)
                    .position(x: rects[i].midX, y: rects[i].midY)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            if let target, lesson.step.action != .watch {
                // On the side with the most room, and not over the part it points to.
                let clear = keepClear(target, in: geo)
                let above = clear.minY > geo.size.height - clear.maxY
                // Further away the ring is enough: an arrow would point to something else.
                let points = above ? clear.minY == target.minY : clear.maxY == target.maxY
                let left = min(max(target.midX - width / 2, 12), geo.size.width - width - 12)
                let pointed = Self.pointed(rects, above: above, near: target.midX)
                let tip = min(max(pointed - left - Self.arrow.width / 2, 16), width - Self.arrow.width - 16)
                let height = above ? clear.minY - Self.gap : geo.size.height - clear.maxY - Self.gap
                VStack(alignment: .leading, spacing: 0) {
                    if !above { arrow(up: true).padding(.leading, tip).opacity(points ? 1 : 0) }
                    balloon
                    if above { arrow(up: false).padding(.leading, tip).opacity(points ? 1 : 0) }
                }
                .frame(width: width)
                .frame(height: max(height, 0), alignment: above ? .bottom : .top)
                .offset(x: left, y: above ? 0 : clear.maxY + Self.gap)
            } else {
                // Right above your hand, so that the piles and the melds stay visible while Anna plays.
                let hand = spots.filter { if case .hand = $0.key { true } else { false } }.map { geo[$0.value].minY }.min()
                balloon
                    .frame(width: width)
                    .frame(height: max((hand ?? geo.size.height * 0.85) - Self.gap, 0), alignment: .bottom)
                    .offset(x: (geo.size.width - width) / 2)
            }
        }
    }

    /// What the balloon must not cover. When you draw a card, that is both piles: the text can be about the top discard.
    private func keepClear(_ target: CGRect, in geo: GeometryProxy) -> CGRect {
        guard case .draw = lesson.step.action else { return target }
        return [LessonSpot.stock, .discard].compactMap { spots[$0] }.reduce(target) { $0.union(geo[$1]) }
    }

    /// Where the arrow points: the middle of a part next to the balloon, never the space between two parts.
    private static func pointed(_ rects: [CGRect], above: Bool, near x: CGFloat) -> CGFloat {
        let edge = above ? rects.map(\.minY).min() : rects.map(\.maxY).max()
        let row = rects.filter { abs((above ? $0.minY : $0.maxY) - (edge ?? 0)) < $0.height / 2 }
        return row.map(\.midX).min { abs($0 - x) < abs($1 - x) } ?? x
    }

    /// Hearts and diamonds in red, as on the cards.
    private static func colored(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        for suit in [Suit.hearts, .diamonds] {
            var rest = result.startIndex
            while let range = result[rest...].range(of: suit.symbol) {
                result[range].foregroundColor = .cardRed
                rest = range.upperBound
            }
        }
        return result
    }

    private func arrow(up: Bool) -> some View {
        BalloonArrow()
            .fill(Color.cardFace)
            .frame(width: Self.arrow.width, height: Self.arrow.height)
            .rotationEffect(.degrees(up ? 0 : 180))
            .accessibilityHidden(true)
    }

    private var balloon: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(Self.colored(lesson.text))
                .font(.body.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            if let nudge = lesson.nudge {
                Text(nudge)
                    .font(.callout.bold())
                    .foregroundStyle(Color.cardRed)
                    .fixedSize(horizontal: false, vertical: true)
            }
            buttons
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The shadow belongs to the background only: otherwise the letters get one too.
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.cardFace).shadow(color: .black.opacity(0.4), radius: 8, y: 3))
        .foregroundStyle(.black)
    }

    @ViewBuilder private var buttons: some View {
        switch lesson.step.action {
        case .read:
            HStack {
                Spacer()
                button(L.lessonContinue, primary: true) { lesson.next() }
            }
        case .finish:
            HStack {
                Spacer()
                if lesson.id.next != nil {
                    button(L.stopLessons, action: onStop)
                    button(L.nextLesson, primary: true, action: onNext)
                } else {
                    button(L.backToGames, action: onStop)
                    button(L.newGame, primary: true, action: onNewGame)
                }
            }
        default:
            EmptyView()
        }
    }

    private func button(_ title: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(PillButton(primary: primary))
            .overlay(Capsule().stroke(Color.black.opacity(primary ? 0 : 0.25), lineWidth: 1))
    }
}

/// The point of the balloon, upward.
private struct BalloonArrow: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}
