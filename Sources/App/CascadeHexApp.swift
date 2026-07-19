import SwiftUI

@main
struct CascadeHexApp: App {
    @State private var store = GameStore()
    @State private var access = GameAccessStore()
    @State private var gameCenter = GameCenterService()

    var body: some Scene {
        WindowGroup {
            GameScreen(store: store, access: access, gameCenter: gameCenter)
                .preferredColorScheme(.dark)
                .task {
                    _ = SoundManager.shared   // preload effect pools before the first tap
                    MusicManager.shared.start()
                }
        }
    }
}
