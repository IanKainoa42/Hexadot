import SwiftUI

/// The pre-game screen for a match whose invites are still outstanding.
///
/// The board behind the panel is a *preview*, not the match. Game Center hands out
/// placeholder participants while matchmaking is live, and `GameCenterService.open`
/// deliberately refuses to start a board from them — they would become real player
/// colours. So this renders an empty board at the invited rules and waits.
struct MatchWaitingView: View {
    let gameCenter: GameCenterService
    let matchID: String
    /// Hands off to the real match once everyone has accepted.
    let onOpenMatch: (String) async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var previewStore = GameStore()
    @State private var didSeedPreview = false
    @State private var isHandingOff = false

    /// Game Center only reports acceptances on a refresh; there is no push for it.
    private static let pollInterval: Duration = .seconds(10)

    private var match: OnlineMatchSummary? { gameCenter.summary(for: matchID) }

    var body: some View {
        // Board pinned high, sheet pinned low, overlapping in between. A centred panel hid
        // the board almost entirely — an unplayed board is nothing but dark empty cells, so
        // it needs the room above the sheet to read as a board at all.
        ZStack(alignment: .bottom) {
            AppTheme.backgroundGradient.ignoresSafeArea()

            VStack(spacing: 0) {
                // Inert: no AI seat, no turn timer (see seedPreview), and no touches either.
                HexBoardView(store: previewStore, parallaxOffset: .zero)
                    .allowsHitTesting(false)
                    .padding(.horizontal, 24)
                    .padding(.top, 10)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }

            waitingPanel
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
        }
        .navigationTitle("Waiting")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(AppTheme.panel.opacity(0.92), for: .navigationBar)
        .task {
            seedPreview()
            await pollUntilEveryoneAccepts()
        }
    }

    private var waitingPanel: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                waitingStatusIcon
                Text(headline)
                    .font(.title3.bold())
                    .multilineTextAlignment(.center)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(AppTheme.muted)
                    .multilineTextAlignment(.center)
            }

            if let seats = match?.seats, !seats.isEmpty {
                VStack(spacing: 8) {
                    ForEach(seats) { seatRow($0) }
                }
            }

            if let settings = gameCenter.invitedSettings(for: matchID) {
                Divider().overlay(AppTheme.line)
                rulesGrid(settings)
            }
        }
        .padding(22)
        .frame(maxWidth: 420)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(AppTheme.line)
        }
        .accessibilityIdentifier("match-waiting-panel")
    }

    @ViewBuilder
    private var waitingStatusIcon: some View {
        let status = matchStatus
        switch status {
        case .waitingForAcceptance:
            ProgressView()
                .controlSize(.large)
                .tint(PlayerTheme.all[0].color)
        case .connectionIssue:
            Image(systemName: "wifi.exclamationmark")
                .font(.title)
                .foregroundStyle(.orange)
        case .matchCancelled:
            Image(systemName: "xmark.circle.fill")
                .font(.title)
                .foregroundStyle(.red)
        }
    }

    private enum WaitingStatus {
        case waitingForAcceptance
        case connectionIssue
        case matchCancelled
    }

    private var matchStatus: WaitingStatus {
        guard match != nil else { return .matchCancelled }
        if let error = gameCenter.matchListError, !error.isEmpty {
            return .connectionIssue
        }
        return .waitingForAcceptance
    }

    private var subtitle: String {
        guard let match else {
            return "This match is no longer available. The opponent may have declined or the invite expired."
        }
        let outstanding = match.seats.filter { !$0.status.hasAnswered }
        let invitedCount = outstanding.filter { $0.status == .invited }.count
        let openCount = outstanding.filter { $0.status == .open }.count

        if let error = gameCenter.matchListError, !error.isEmpty {
            return "Having trouble reaching Game Center. Check your connection and try again."
        }
        if invitedCount > 0 {
            return "Your invitation was delivered. The board opens automatically when everyone accepts."
        }
        if openCount > 0 {
            return "Waiting for a player to fill an open seat."
        }
        return "The board opens automatically when everyone is ready."
    }

    private var headline: String {
        guard let match else { return "Match Unavailable" }
        if let error = gameCenter.matchListError, !error.isEmpty {
            return "Connection Issue"
        }
        let outstanding = match.seats.filter { !$0.status.hasAnswered }
        let named = outstanding.filter { $0.status == .invited }.map(\.name)
        if named.count == 1 { return "Waiting for \(named[0])" }
        if named.count > 1 { return "Waiting for \(named.count) Players" }
        if !outstanding.isEmpty { return "Waiting for Players" }
        return "Almost Ready"
    }

    private func seatRow(_ seat: OnlineSeatSummary) -> some View {
        let theme = PlayerTheme.all[seat.seat % PlayerTheme.all.count]
        return HStack(spacing: 10) {
            Circle()
                .fill(theme.color)
                .frame(width: 11, height: 11)
                .shadow(color: theme.color, radius: 4)
                .opacity(seat.status.hasAnswered ? 1 : 0.4)
            Text(seat.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppTheme.ink)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(seat.status.label)
                .font(.caption2.weight(.bold))
                .foregroundStyle(seat.status.hasAnswered ? theme.color : AppTheme.muted)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(theme.color.opacity(seat.status.hasAnswered ? 0.10 : 0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(theme.color.opacity(seat.status.hasAnswered ? 0.5 : 0.2))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Seat \(seat.seat + 1), \(seat.name), \(seat.status.label)")
    }

    private func rulesGrid(_ settings: GameSettings) -> some View {
        let rules: [(String, String)] = [
            ("Players", String(settings.players)),
            ("Board", settings.boardSize.title),
            ("Terrain", settings.terrain.title),
            ("Speed", settings.speed.title)
        ]
        return VStack(spacing: 6) {
            ForEach(rules, id: \.0) { name, value in
                HStack {
                    Text(name)
                        .font(.caption)
                        .foregroundStyle(AppTheme.muted)
                    Spacer()
                    Text(value)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.ink)
                }
            }
        }
    }

    /// Builds the backdrop board. Forcing all-human seats and turn memory off is what keeps
    /// it inert — `newGame` ends in `beginTurnAutomation()`, which would otherwise start an
    /// AI task on seat 1 (the default) and a countdown, on a board nobody is playing.
    private func seedPreview() {
        guard !didSeedPreview else { return }
        didSeedPreview = true
        var settings = gameCenter.invitedSettings(for: matchID) ?? GameSettings()
        settings.players = max(2, min(4, match?.playerCount ?? settings.players))
        settings.aiSeats = Array(repeating: false, count: 4)
        settings.turnMemory = .off
        settings.hintsEnabled = false
        previewStore.newGame(settings: settings)
    }

    private func pollUntilEveryoneAccepts() async {
        while !Task.isCancelled {
            await gameCenter.refreshMatches()
            guard let current = gameCenter.summary(for: matchID) else {
                // The match vanished — resigned or removed elsewhere. Nothing to wait on.
                dismiss()
                return
            }
            if current.phase != .matching {
                isHandingOff = true
                dismiss()
                await onOpenMatch(matchID)
                return
            }
            try? await Task.sleep(for: Self.pollInterval)
        }
    }
}

#Preview {
    NavigationStack {
        MatchWaitingView(
            gameCenter: GameCenterService(),
            matchID: "preview-invited",
            onOpenMatch: { _ in }
        )
    }
    .preferredColorScheme(.dark)
}
