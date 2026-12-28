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

            if let target {
                // On the side with the most room, and not over the part it points to.
                let above = target.minY > geo.size.height - target.maxY
                let left = min(max(target.midX - width / 2, 12), geo.size.width - width - 12)
                let tip = min(max(target.midX - left - Self.arrow.width / 2, 16), width - Self.arrow.width - 16)
                let height = above ? target.minY - Self.gap : geo.size.height - target.maxY - Self.gap
                VStack(alignment: .leading, spacing: 0) {
                    if !above { arrow(up: true).padding(.leading, tip) }
                    balloon
                    if above { arrow(up: false).padding(.leading, tip) }
                }
                .frame(width: width)
                .frame(height: max(height, 0), alignment: above ? .bottom : .top)
                .offset(x: left, y: above ? 0 : target.maxY + Self.gap)
            } else {
                balloon
                    .frame(width: width)
                    .position(x: geo.size.width / 2, y: geo.size.height * 0.4)
            }
        }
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
            Text(lesson.text)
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
        .background(Color.cardFace, in: RoundedRectangle(cornerRadius: 16))
        .foregroundStyle(.black)
        .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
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
