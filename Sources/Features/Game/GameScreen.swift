import SwiftUI

struct GameScreen: View {
    enum PresentedSheet: String, Identifiable {
        case settings
        var id: String { rawValue }
    }

    let store: GameStore
    @State private var presentedSheet: PresentedSheet?

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                if geometry.size.width > 760, geometry.size.width > geometry.size.height {
                    landscapeLayout(size: geometry.size)
                } else {
                    portraitLayout
                }
            }
            .background(AppTheme.backgroundGradient.ignoresSafeArea())
            .navigationTitle("HEXADOT")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(AppTheme.panel.opacity(0.92), for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text("CHAIN REACTION")
                        .font(.caption2.weight(.bold))
                        .tracking(1.5)
                        .foregroundStyle(AppTheme.muted)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        presentedSheet = .settings
                    } label: {
                        Label("New Game", systemImage: "slider.horizontal.3")
                    }
                }
            }
            .sheet(item: $presentedSheet) { sheet in
                switch sheet {
                case .settings:
                    GameSettingsView(store: store)
                }
            }
            .sensoryFeedback(.impact, trigger: store.hapticTrigger)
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
            HexBoardView(store: store)
            if store.isGameOver, let winner = store.winner {
                VStack(spacing: 12) {
                    Text("\(PlayerTheme.all[winner].name.uppercased()) WINS")
                        .font(.title.bold())
                        .foregroundStyle(PlayerTheme.all[winner].color)
                        .shadow(color: PlayerTheme.all[winner].color, radius: 14)
                    Text("Last color with orbs on the board")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.muted)
                    Button("Play again") { store.newGame() }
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
}

#Preview("iPhone") {
    GameScreen(store: GameStore())
}

#Preview("iPad landscape", traits: .landscapeLeft) {
    GameScreen(store: GameStore())
}
