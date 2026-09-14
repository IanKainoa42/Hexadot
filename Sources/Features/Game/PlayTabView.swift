import SwiftUI
import UIKit

/// The Play tab: renders the active board, or an empty state when there's none.
/// Cold launch no longer auto-claims a daily free game or auto-starts a board —
/// that only happens once the player explicitly taps New Game and hits Start,
/// inside `NewGameFlowView`.
struct PlayTabView: View {
    let store: GameStore
    let access: GameAccessStore
    let gameCenter: GameCenterService
    let preferences: AppPreferencesStore
    @Binding var hasActiveGame: Bool
    @Binding var selectedTab: AppTab

    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var presentedFullGame = false
    @State private var presentedNewGame = false
    @State private var parallaxMotion = ParallaxMotion()
    @State private var didPrepareDebugState = false
    @State private var gameCenterMessage: String?
    @State private var chatDestination: ChatDestination?
    @State private var isConfirmingActiveResign = false

    private struct ChatDestination: Identifiable {
        let matchID: String
        let title: String
        var id: String { matchID }
    }

    var body: some View {
        NavigationStack {
            Group {
                if hasActiveGame {
                    GeometryReader { geometry in
                        if geometry.size.width > 760, geometry.size.width > geometry.size.height {
                            landscapeLayout(size: geometry.size)
                        } else {
                            portraitLayout
                        }
                    }
                } else if !access.isUnlocked && access.gamesRemainingToday == 0 {
                    dailyLimitView
                } else {
                    noActiveGameView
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
                        // Full Game is a one-time unlock — once bought, there's nothing left
                        // to tap this badge for, so it goes away rather than sticking around
                        // as a dead "FULL" pill.
                        if !access.isUnlocked {
                            Button {
                                presentedFullGame = true
                            } label: {
                                Label("\(access.gamesRemainingToday) FREE", systemImage: "gamecontroller.fill")
                                    .font(.caption2.weight(.bold))
                            }
                            .buttonStyle(.bordered)
                            .tint(PlayerTheme.all[0].color)
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if store.isOnlineGame {
                        Menu {
                            Button("Back to My Games", systemImage: "rectangle.portrait.and.arrow.right") {
                                backToMyGames()
                            }
                            Button("Resign Game", systemImage: "flag.fill", role: .destructive) {
                                isConfirmingActiveResign = true
                            }
                        } label: {
                            Label("Match actions", systemImage: "ellipsis.circle")
                        }
                    } else {
                        Button {
                            presentedNewGame = true
                        } label: {
                            Label("New Game", systemImage: "plus.circle")
                        }
                        .accessibilityIdentifier("new-game-button")
                    }
                }
            }
            .sheet(isPresented: $presentedFullGame) {
                FullGameView(access: access, onUnlocked: {})
            }
            .sheet(isPresented: $presentedNewGame) {
                NewGameFlowView(
                    store: store,
                    access: access,
                    gameCenter: gameCenter,
                    preferences: preferences,
                    onStart: startLocalGame,
                    onInvitePlayers: inviteOnlinePlayers,
                    onOnlineInvitesSent: { selectedTab = .myGames }
                )
            }
            .sheet(item: $chatDestination) { destination in
                NavigationStack {
                    MatchChatView(
                        gameCenter: gameCenter,
                        matchID: destination.matchID,
                        matchTitle: destination.title
                    )
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { chatDestination = nil }
                        }
                    }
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
            .confirmationDialog(
                "Resign this game?",
                isPresented: $isConfirmingActiveResign,
                titleVisibility: .visible
            ) {
                Button("Resign Game", role: .destructive, action: resignActiveMatch)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This counts as a loss and removes you from active play.")
            }
            .sensoryFeedback(.impact, trigger: store.hapticTrigger)
            .task {
                guard !didPrepareDebugState else { return }
                didPrepareDebugState = true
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
                    presentedFullGame = true
                    return
                }
                if ProcessInfo.processInfo.arguments.contains("-preview-online-seats") {
                    hasActiveGame = true
                    store.startOnlineMatch(
                        players: 4,
                        localSeat: 0,
                        currentPlayer: 1,
                        seatNames: ["You", "Jamie", "Morgan", "Sam"]
                    )
                    return
                }
                if ProcessInfo.processInfo.arguments.contains("-preview-multiplayer-hub") {
                    hasActiveGame = true
                    selectedTab = .myGames
                    return
                }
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
            .onChange(of: scenePhase) { _, newPhase in
                updateParallax()
                if newPhase == .active {
                    Task { await access.refreshEntitlement() }
                }
            }
            .onDisappear {
                parallaxMotion.stop()
            }
        }
    }

    private var portraitLayout: some View {
        ScrollView {
            VStack(spacing: 12) {
                onlineMatchHeader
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
                    onlineMatchHeader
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

    @ViewBuilder
    private var onlineMatchHeader: some View {
        if store.isOnlineGame,
           let matchID = gameCenter.activeMatch?.matchID {
            let summary = gameCenter.summary(for: matchID)
            HStack(spacing: 10) {
                Circle()
                    .fill(summary?.opponents.contains(where: \.isActiveNow) == true ? Color.green : Color.gray)
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary?.title ?? "Online match")
                        .font(.subheadline.bold())
                    Text(
                        summary?.opponents.contains(where: \.isActiveNow) == true
                            ? "Active in your game now"
                            : gameCenter.statusMessage
                    )
                        .font(.caption)
                        .foregroundStyle(AppTheme.muted)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    chatDestination = ChatDestination(matchID: matchID, title: summary?.title ?? "Match Chat")
                } label: {
                    Label("Chat", systemImage: "bubble.left.and.bubble.right.fill")
                }
                .buttonStyle(.bordered)
                .tint(PlayerTheme.all[0].color)
            }
            .padding(12)
            .panelStyle()
        }
    }

    private var boardWithWinner: some View {
        ZStack {
            HexBoardView(store: store, parallaxOffset: parallaxMotion.offset)
            if store.isGameOver, let winner = store.winner {
                VStack(spacing: 12) {
                    Text("\(store.playerDisplayName(winner).uppercased()) WINS")
                        .font(.title.bold())
                        .foregroundStyle(PlayerTheme.all[winner].color)
                        .shadow(color: PlayerTheme.all[winner].color, radius: 14)
                    Text("Last color with orbs on the board")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.muted)
                    Button(store.isOnlineGame ? "Back to My Games" : "Play again") {
                        if store.isOnlineGame {
                            backToMyGames()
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

    private var noActiveGameView: some View {
        VStack(spacing: 18) {
            Image(systemName: "hexagon.fill")
                .font(.system(size: 48, weight: .black))
                .foregroundStyle(PlayerTheme.all[0].color)
                .shadow(color: PlayerTheme.all[0].color.opacity(0.6), radius: 16)
            Text("NO ACTIVE GAME")
                .font(.title3.bold())
                .multilineTextAlignment(.center)
            Text("Start a local pass-and-play game, or invite people you know on Game Center.")
                .foregroundStyle(AppTheme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            Button("New Game") {
                presentedNewGame = true
            }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(PlayerTheme.all[0].color)
                .accessibilityIdentifier("new-game-empty-state-button")
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            Button("Unlock Full Game · \(access.priceText)") {
                presentedFullGame = true
            }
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
        guard access.claimGame() else { return false }
        store.newGame(settings: settings)
        hasActiveGame = true
        return true
    }

    private func playAgain() {
        guard access.claimGame() else {
            hasActiveGame = false
            presentedFullGame = true
            return
        }
        store.newGame()
    }

    private func inviteOnlinePlayers(_ settings: GameSettings, recipientIDs: [String]) async throws {
        store.settings = settings
        try await gameCenter.invitePlayers(recipientIDs: recipientIDs, settings: settings)
    }

    private func backToMyGames() {
        gameCenter.leaveMatch()
        hasActiveGame = false
        selectedTab = .myGames
    }

    private func resignActiveMatch() {
        guard let matchID = gameCenter.activeMatch?.matchID else { return }
        Task {
            do {
                try await gameCenter.resign(matchID: matchID)
                backToMyGames()
            } catch {
                gameCenterMessage = error.localizedDescription
            }
        }
    }
}

#Preview("iPhone") {
    PlayTabView(
        store: GameStore(),
        access: GameAccessStore(),
        gameCenter: GameCenterService(),
        preferences: AppPreferencesStore(),
        hasActiveGame: .constant(true),
        selectedTab: .constant(.play)
    )
}

#Preview("iPad landscape", traits: .landscapeLeft) {
    PlayTabView(
        store: GameStore(),
        access: GameAccessStore(),
        gameCenter: GameCenterService(),
        preferences: AppPreferencesStore(),
        hasActiveGame: .constant(true),
        selectedTab: .constant(.play)
    )
}
