import SwiftUI
import UIKit

struct GameScreen: View {
    enum PresentedSheet: String, Identifiable {
        case settings
        case onlineSetup
        case fullGame
        var id: String { rawValue }
    }

    let store: GameStore
    let access: GameAccessStore
    let gameCenter: GameCenterService
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var presentedSheet: PresentedSheet?
    @State private var parallaxMotion = ParallaxMotion()
    @State private var hasActiveGame = false
    @State private var didPrepareAccess = false
    @State private var gameCenterMessage: String?
    @State private var pendingOnline = false
    /// Seat count chosen in the online setup sheet, held across the async authentication
    /// hop so the matchmaker still asks for the right number after a sign-in round trip.
    @State private var pendingOnlinePlayers = 2
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Group {
                if !access.isReady {
                    ProgressView("Preparing hexadot…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if hasActiveGame {
                    GeometryReader { geometry in
                        if geometry.size.width > 760, geometry.size.width > geometry.size.height {
                            landscapeLayout(size: geometry.size)
                        } else {
                            portraitLayout
                        }
                    }
                } else {
                    dailyLimitView
                }
            }
            .background(AppTheme.backgroundGradient.ignoresSafeArea())
            .navigationTitle("HEXADOT")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.panel.opacity(0.92), for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 8) {
                        Text("CHAIN REACTION")
                            .font(.caption2.weight(.bold))
                            .tracking(1.5)
                            .foregroundStyle(AppTheme.muted)
                        Button(action: showFullGame) {
                            Label(
                                access.isUnlocked ? "FULL" : "\(access.gamesRemainingToday) FREE",
                                systemImage: access.isUnlocked ? "checkmark.seal.fill" : "gamecontroller.fill"
                            )
                            .font(.caption2.weight(.bold))
                        }
                        .buttonStyle(.bordered)
                        .tint(access.isUnlocked ? PlayerTheme.all[2].color : PlayerTheme.all[0].color)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        Button(action: showOnlinePlay) {
                            Label("Online", systemImage: access.isUnlocked ? "globe" : "lock.fill")
                        }
                        Button {
                            if store.isOnlineGame {
                                gameCenter.leaveMatch()
                                hasActiveGame = true
                            } else {
                                presentedSheet = .settings
                            }
                        } label: {
                            Label(store.isOnlineGame ? "Close Match" : "New Game", systemImage: store.isOnlineGame ? "rectangle.portrait.and.arrow.right" : "slider.horizontal.3")
                        }
                    }
                }
            }
            .sheet(item: $presentedSheet) { sheet in
                switch sheet {
                case .settings:
                    GameSettingsView(
                        store: store,
                        isFullGameUnlocked: access.isUnlocked,
                        onStart: startLocalGame,
                        onUnlock: showFullGame
                    )
                case .onlineSetup:
                    GameSettingsView(
                        store: store,
                        isFullGameUnlocked: access.isUnlocked,
                        isOnline: true,
                        onStart: startOnlineSearch,
                        onUnlock: showFullGame
                    )
                case .fullGame:
                    FullGameView(access: access, onUnlocked: fullGameUnlocked)
                }
            }
            .alert("Game Center", isPresented: Binding(
                get: { gameCenterMessage != nil },
                set: { if !$0 { gameCenterMessage = nil } }
            )) {
                if !gameCenter.canPlayOnline, let url = URL(string: UIApplication.openSettingsURLString) {
                    Button("Open Settings") { openURL(url) }
                }
                Button("OK", role: .cancel) {}
            } message: {
                Text(gameCenterMessage ?? "")
            }
            .onChange(of: gameCenter.authResolvedToken) {
                resolvePendingOnline()
            }
            .sensoryFeedback(.impact, trigger: store.hapticTrigger)
            .task {
                gameCenter.attach(store: store)
                gameCenter.authenticate()
                await access.start()
                guard !didPrepareAccess else { return }
                didPrepareAccess = true
#if DEBUG
                let arguments = ProcessInfo.processInfo.arguments
                if let flag = arguments.firstIndex(of: "-seed-board"),
                   arguments.indices.contains(flag + 1),
                   let scenario = ScreenshotScenario(rawValue: arguments[flag + 1]) {
                    hasActiveGame = true
                    store.applyScreenshotSeed(ScreenshotSeedBuilder.build(scenario))
                    return
                }
#endif
                if ProcessInfo.processInfo.arguments.contains("-show-paywall") {
                    hasActiveGame = true
                    showFullGame()
                    return
                }
                hasActiveGame = access.claimGame()
                if !hasActiveGame { showFullGame() }
            }
            .onChange(of: gameCenter.activeMatch?.matchID) {
                if gameCenter.activeMatch != nil { hasActiveGame = true }
            }
            .onAppear {
                updateParallax()
            }
            .onChange(of: accessibilityReduceMotion) {
                updateParallax()
            }
            .onChange(of: hasActiveGame) {
                updateParallax()
            }
            .onChange(of: scenePhase) {
                updateParallax()
            }
            .onDisappear {
                parallaxMotion.stop()
            }
        }
    }

    private var portraitLayout: some View {
        ScrollView {
            VStack(spacing: 12) {
                PlayerScoreboard(store: store)
                MomentumBar(store: store)
                boardWithWinner
                    .frame(minHeight: 330)
                TurnStatusView(store: store)
                RulesView()
            }
            .padding(14)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func landscapeLayout(size: CGSize) -> some View {
        HStack(spacing: 16) {
            boardWithWinner
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    PlayerScoreboard(store: store)
                    MomentumBar(store: store)
                    TurnStatusView(store: store)
                    RulesView()
                }
                .padding(.vertical, 14)
            }
            .frame(width: min(390, size.width * 0.38))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    private var boardWithWinner: some View {
        ZStack {
            HexBoardView(store: store, parallaxOffset: parallaxMotion.offset)
            if store.isGameOver, let winner = store.winner {
                VStack(spacing: 12) {
                    Text("\(PlayerTheme.all[winner].name.uppercased()) WINS")
                        .font(.title.bold())
                        .foregroundStyle(PlayerTheme.all[winner].color)
                        .shadow(color: PlayerTheme.all[winner].color, radius: 14)
                    Text("Last color with orbs on the board")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.muted)
                    Button(store.isOnlineGame ? "Close match" : "Play again") {
                        if store.isOnlineGame {
                            gameCenter.leaveMatch()
                            hasActiveGame = true
                        } else {
                            playAgain()
                        }
                    }
                        .buttonStyle(.borderedProminent)
                        .tint(PlayerTheme.all[winner].color)
                    Label("Replaying the winning cascade", systemImage: "arrow.counterclockwise")
                        .font(.caption2)
                        .foregroundStyle(Color(red: 1, green: 0.84, blue: 0.42))
                }
                .padding(22)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(AppTheme.line)
                }
            }
        }
    }

    private var dailyLimitView: some View {
        VStack(spacing: 18) {
            Image(systemName: "clock.badge.exclamationmark")
                .font(.system(size: 48, weight: .bold))
                .foregroundStyle(PlayerTheme.all[2].color)
            Text("TODAY'S FREE GAMES ARE PLAYED")
                .font(.title3.bold())
                .multilineTextAlignment(.center)
            Text("Come back tomorrow for three more, or unlock Full Game for unlimited play, local multiplayer, and Game Center.")
                .foregroundStyle(AppTheme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            Button("Unlock Full Game · \(access.priceText)", action: showFullGame)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(PlayerTheme.all[0].color)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func updateParallax() {
        parallaxMotion.setEnabled(
            scenePhase == .active && hasActiveGame && !accessibilityReduceMotion
        )
    }

    private func startLocalGame(_ settings: GameSettings) -> Bool {
        guard access.claimGame() else {
            hasActiveGame = false
            showFullGame()
            return false
        }
        store.newGame(settings: settings)
        hasActiveGame = true
        return true
    }

    private func playAgain() {
        guard access.claimGame() else {
            hasActiveGame = false
            showFullGame()
            return
        }
        store.newGame()
    }

    private func showFullGame() {
        presentedSheet = nil
        Task { @MainActor in
            await Task.yield()
            presentedSheet = .fullGame
        }
    }

    private func fullGameUnlocked() {
        if !hasActiveGame {
            store.newGame()
            hasActiveGame = true
        }
    }

    /// Step one of online play: choose the seat count and the rules. Nothing touches
    /// GameKit until the player confirms, so an unwanted four-player match is no longer
    /// the only thing on offer.
    private func showOnlinePlay() {
        guard access.isUnlocked else {
            showFullGame()
            return
        }
        presentedSheet = .onlineSetup
    }

    /// Step two: the chosen settings become the store's, so the snapshot this device
    /// writes on the first turn carries them to everyone else. Then authenticate and
    /// hand off to Apple's matchmaker.
    private func startOnlineSearch(_ settings: GameSettings) -> Bool {
        store.settings = settings
        pendingOnlinePlayers = settings.players
        presentMatchmakerOrAuthenticate()
        return true
    }

    private func presentMatchmakerOrAuthenticate() {
        if gameCenter.canPlayOnline {
            gameCenter.presentMatchmaker(players: pendingOnlinePlayers)
            return
        }
        // Not signed in. Kick off (or retry) authentication. GameKit only presents its
        // sign-in UI on the first attempt; re-calling after a failure won't re-invoke the
        // handler, so we must not wait forever on it.
        let alreadyResolved = gameCenter.authResolvedToken > 0
        pendingOnline = true
        gameCenter.authenticate()
        if alreadyResolved {
            // A prior attempt already finished without access — guide the user now
            // instead of hanging on a callback that won't fire again.
            resolvePendingOnline()
        }
        // Otherwise the very first attempt is still in flight; .onChange(authResolvedToken)
        // will present the matchmaker on success or show guidance on failure.
    }

    private func resolvePendingOnline() {
        guard pendingOnline else { return }
        pendingOnline = false
        if gameCenter.canPlayOnline {
            gameCenter.presentMatchmaker(players: pendingOnlinePlayers)
        } else {
            gameCenterMessage = gameCenter.statusMessage
        }
    }
}

#Preview("iPhone") {
    GameScreen(store: GameStore(), access: GameAccessStore(), gameCenter: GameCenterService())
}

#Preview("iPad landscape", traits: .landscapeLeft) {
    GameScreen(store: GameStore(), access: GameAccessStore(), gameCenter: GameCenterService())
}
