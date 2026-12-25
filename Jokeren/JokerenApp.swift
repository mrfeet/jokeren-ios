import SwiftUI

@main
struct JokerenApp: App {
    var body: some Scene {
        WindowGroup {
            Group {
                if let game = TableTrial.game {
                    ContentView(game: game)
                        .frame(maxWidth: TableTrial.width ?? .infinity)
                } else {
                    RootView()
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}
