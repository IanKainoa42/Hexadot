import SwiftUI

enum AppTab: Hashable {
    case play
    case myGames
    case settings
}

/// App root: three persistent tabs replacing the old single sheet-driven
/// `GameScreen`. Owns exactly the two pieces of state another tab needs to
/// affect — `selectedTab` and `hasActiveGame` — mirroring how `GameScreen`
/// used to own `hasActiveGame` directly. Everything else stays local to
/// whichever tab it belongs to.
struct RootTabView: View {
    let store: GameStore
    let access: GameAccessStore
    let gameCenter: GameCenterService
    let preferences: AppPreferencesStore

    @State private var selectedTab: AppTab = .play
    @State private var hasActiveGame = false

    var body: some View {
        Group {
            if !access.isReady {
                ProgressView("Preparing hexadot…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppTheme.backgroundGradient.ignoresSafeArea())
            } else {
                TabView(selection: $selectedTab) {
                    PlayTabView(
                        store: store,
                        access: access,
                        gameCenter: gameCenter,
                        preferences: preferences,
                        hasActiveGame: $hasActiveGame,
                        selectedTab: $selectedTab
                    )
                    .tabItem { Label("Play", systemImage: "hexagon.fill") }
                    .tag(AppTab.play)

                    MyGamesTabView(
                        gameCenter: gameCenter,
                        access: access,
                        preferences: preferences,
                        onOpenMatch: openOnlineMatch,
                        onInviteSent: {}
                    )
                    .tabItem { Label("My Games", systemImage: "person.2.fill") }
                    .tag(AppTab.myGames)

                    SettingsTabView(preferences: preferences)
                        .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                        .tag(AppTab.settings)
                }
            }
        }
        .task {
            gameCenter.attach(store: store)
            gameCenter.authenticate()
            await access.start()
        }
        .onChange(of: gameCenter.activeMatch?.matchID) { _, newValue in
            // Catches a match opening out-of-band — a GameKit turn notification tapped
            // while backgrounded, handled by GameCenterService without any button tap
            // in this session. A row tap in My Games already switches tabs itself via
            // openOnlineMatch below; this is the safety net for everything else.
            if newValue != nil {
                hasActiveGame = true
                selectedTab = .play
            }
        }
    }

    private func openOnlineMatch(_ matchID: String) async {
        await gameCenter.open(matchID: matchID)
        if gameCenter.activeMatch?.matchID == matchID {
            hasActiveGame = true
            selectedTab = .play
        }
    }
}

#Preview {
    RootTabView(
        store: GameStore(),
        access: GameAccessStore(),
        gameCenter: GameCenterService(),
        preferences: AppPreferencesStore()
    )
    .preferredColorScheme(.dark)
}
