import SwiftUI

struct PlayerScoreboard: View {
    let store: GameStore

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(0..<store.settings.players, id: \.self) { player in
                let theme = PlayerTheme.all[player]
                HStack(spacing: 9) {
                    Circle()
                        .fill(theme.color)
                        .frame(width: 11, height: 11)
                        .shadow(color: theme.color, radius: 4)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(store.playerDisplayName(player))
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(seatDetail(player))
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(theme.color)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(store.displayedScore(player))
                        .font(.headline.monospacedDigit().weight(.black))
                        .foregroundStyle(theme.color)
                        .accessibilityIdentifier("score-\(player)")
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .background(theme.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(
                            theme.color.opacity(player == store.currentPlayer && !store.isGameOver ? 0.95 : 0.35),
                            lineWidth: player == store.currentPlayer ? 2 : 1
                        )
                }
                .opacity(store.alive.indices.contains(player) && store.alive[player] ? 1 : 0.35)
            }
        }
    }
}

struct MomentumBar: View {
    let store: GameStore

    var body: some View {
        VStack(spacing: 7) {
            // All five moves share the bar's width in one row — no horizontal scroll,
            // so the last move (Bulwark) is never hidden off the edge.
            HStack(spacing: 7) {
                ForEach(MomentumMove.allCases) { move in
                    Button {
                        store.selectMove(move)
                    } label: {
                        moveTile(move)
                    }
                    .buttonStyle(.plain)
                    .disabled(store.charge(for: move) == 0 || !store.canCurrentDeviceAct)
                    .opacity(store.charge(for: move) == 0 ? 0.4 : 1)
                    .accessibilityLabel("\(move.name), \(chargeAccessibility(move))")
                }
            }

            // Only the specialty moves get a caption. Seed is the default every turn starts
            // on and "How to play" already covers it, so spelling it out again just pushed
            // the board down the screen on the turns where nothing needed explaining.
            if store.selectedMove != .seed {
                Text("\(store.selectedMove.name) — \(store.selectedMove.description)")
                    .font(.caption)
                    .foregroundStyle(AppTheme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func moveTile(_ move: MomentumMove) -> some View {
        let selected = store.selectedMove == move
        return VStack(spacing: 3) {
            Image(systemName: move.glyph)
                .font(.callout.weight(.black))
            Text(move.name)
                .font(.caption2.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(move.color)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .background(AppTheme.panelRaised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        // The charge count rides in the corner rather than on a third line: Seed is unlimited
        // and carried a meaningless "∞" pill, and the four that do run out only need a number.
        .overlay(alignment: .topTrailing) {
            if let charge = store.charge(for: move) {
                Text(String(charge))
                    .font(.caption2.monospacedDigit().weight(.black))
                    .foregroundStyle(AppTheme.background)
                    .frame(width: 15, height: 15)
                    .background(move.color, in: Circle())
                    .padding(3)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(selected ? move.color : AppTheme.line, lineWidth: selected ? 2 : 1)
        }
    }

    private func chargeAccessibility(_ move: MomentumMove) -> String {
        if let charge = store.charge(for: move) { return "\(charge) charges" }
        return "unlimited"
    }
}

private extension PlayerScoreboard {
    func seatDetail(_ player: Int) -> String {
        if store.isOnlineGame {
            if store.onlineLocalSeat == player { return "YOU" }
            if store.isOpenOnlineSeat(player) { return "OPEN SEAT" }
            return "GAME CENTER"
        }
        if store.aiSeats.indices.contains(player), store.aiSeats[player] { return "AI" }
        return "LOCAL"
    }
}

struct TurnStatusView: View {
    let store: GameStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(store.isGameOver ? AppTheme.muted : store.currentTheme.color)
                    .frame(width: 8, height: 8)
                Text(store.status)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if store.settings.turnMemory != .off, !store.isGameOver {
                ProgressView(value: store.timerProgress)
                    .tint(store.timerProgress < 0.3 ? PlayerTheme.all[1].color : store.timerProgress < 0.6 ? PlayerTheme.all[2].color : PlayerTheme.all[0].color)
            }
            if let reason = store.hintReason {
                Label(reason, systemImage: "lightbulb.fill")
                    .font(.caption)
                    .foregroundStyle(Color(red: 1, green: 0.84, blue: 0.42))
            }
        }
        .padding(12)
        .panelStyle()
    }
}

struct RulesView: View {
    var body: some View {
        VStack(spacing: 10) {
            DisclosureGroup("How to play") {
                RuleList(items: [
                    "Be the last color with orbs.",
                    "Tap an empty hex or one of your own to add an orb.",
                    "A hex bursts when its orb count reaches its number of open neighbors.",
                    "Clash mode compares the combined arriving force against the defender; Instant mode captures outright.",
                    "Repeated bursts crack terrain until a hex collapses into a void."
                ])
            }
            // No "Momentum moves" section: it listed the same `move.description` strings the
            // bar's caption shows when you select a move. One home for that copy, not two.
            DisclosureGroup("Strategy") {
                RuleList(items: [
                    "Own the rim first: edge hexes burst more cheaply.",
                    "Prime clusters to one short of critical, then trigger where they touch the enemy.",
                    "In Clash mode, combine force from several sides to overpower a large stack.",
                    "Turn on Hint to highlight the strongest Seed move."
                ])
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(AppTheme.ink)
    }
}

private struct RuleList: View {
    let items: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 8) {
                    Circle().fill(AppTheme.muted).frame(width: 4, height: 4).padding(.top, 7)
                    Text(item)
                        .font(.caption)
                        .foregroundStyle(AppTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.vertical, 8)
    }
}
