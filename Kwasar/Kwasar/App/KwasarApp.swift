import SpriteKit
import SwiftUI

@main
struct KwasarApp: App {
    var body: some Scene {
        WindowGroup { GameView() }
    }
}

struct GameView: View {
    @State private var scene = GameScene()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geometry in
            SpriteView(scene: scene, preferredFramesPerSecond: 120, options: [.ignoresSiblingOrder])
                .ignoresSafeArea()
                .onChange(of: geometry.safeAreaInsets, initial: true) { _, insets in
                    scene.setInsets(left: insets.leading, right: insets.trailing)
                }
        }
        .background(.black)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        // A drag near the edge flies the ship; it takes a second swipe to leave the game.
        .defersSystemGestures(on: .all)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { scene.sound.resume() } else { scene.session.pause() }
        }
    }
}
