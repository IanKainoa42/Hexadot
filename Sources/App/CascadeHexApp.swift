import SwiftUI

@main
struct CascadeHexApp: App {
    @State private var preferences: AppPreferencesStore
    @State private var store: GameStore
    @State private var access = GameAccessStore()
    @State private var gameCenter = GameCenterService()

    init() {
        let prefs = AppPreferencesStore()
        let gameStore = GameStore()
        // GameStore.applyOnline treats hintsEnabled as a personal pace preference and
        // stamps it from the local store onto every incoming online snapshot. Prime it
        // here so a launch that joins an online match before ever starting a local one
        // still reflects the player's persisted preference instead of GameSettings()'s
        // hardcoded default. Synchronous, before RootTabView exists — no race against
        // gameCenter.authenticate() potentially auto-opening a match.
        gameStore.settings.hintsEnabled = prefs.hintsEnabled
        _preferences = State(initialValue: prefs)
        _store = State(initialValue: gameStore)
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(store: store, access: access, gameCenter: gameCenter, preferences: preferences)
                .preferredColorScheme(.dark)
                .task {
                    _ = SoundManager.shared   // preload effect pools before the first tap
                    MusicManager.shared.start()
                }
        }
    }
}
