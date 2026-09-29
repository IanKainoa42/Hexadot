import SwiftUI

/// The online home: existing Game Center matches, grouped by phase, plus chat and
/// resign/remove controls. Now also provides a primary "Challenge a Friend" action
/// for the invite-only multiplayer model, and rematch options for finished games.
struct MyGamesTabView: View {
    let gameCenter: GameCenterService
    let access: GameAccessStore
    let preferences: AppPreferencesStore
    let onOpenMatch: (String) async -> Void
    /// Called after a new invite-only match is created (either new or rematch).
    let onInviteSent: () -> Void

    @State private var pendingAction: MatchAction?
    @State private var actionError: String?
    @State private var selectedChat: ChatRoute?
    @State private var selectedWaiting: WaitingRoute?
    @State private var showChallengeSheet = false
    @State private var rematchTarget: RematchTarget?
    @State private var isRematchSubmitting = false

    private struct ChatRoute: Identifiable, Hashable {
        let matchID: String
        let title: String
        var id: String { matchID }
    }

    private struct WaitingRoute: Identifiable, Hashable {
        let matchID: String
        var id: String { matchID }
    }

    private struct RematchTarget: Identifiable {
        let matchID: String
        let opponentIDs: [String]
        let opponentNames: [String]
        var id: String { matchID }
    }

    private enum MatchAction: Identifiable {
        case resign(OnlineMatchSummary)
        case remove(OnlineMatchSummary)

        var id: String {
            switch self {
            case .resign(let match): "resign-\(match.id)"
            case .remove(let match): "remove-\(match.id)"
            }
        }

        var title: String {
            switch self {
            case .resign: "Resign this game?"
            case .remove: "Remove this game?"
            }
        }

        var message: String {
            switch self {
            case .resign: "This counts as a loss and removes you from active play."
            case .remove: "This removes the finished game from My Games on this Game Center account."
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if !gameCenter.canPlayOnline {
                    Section {
                        ContentUnavailableView(
                            "Game Center needed",
                            systemImage: "person.crop.circle.badge.exclamationmark",
                            description: Text(gameCenter.statusMessage)
                        )
                    }
                } else if gameCenter.isLoadingMatches && gameCenter.matches.isEmpty {
                    Section("My Games") {
                        HStack {
                            Spacer()
                            ProgressView("Loading games…")
                            Spacer()
                        }
                        .listRowBackground(Color.clear)
                    }
                } else {
                    challengeFriendSection
                    matchSections
                }

                if let error = gameCenter.matchListError {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(AppTheme.backgroundGradient.ignoresSafeArea())
            .navigationTitle("My Games")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(AppTheme.panel.opacity(0.96), for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        gameCenter.showLeaderboard()
                    } label: {
                        Label("Leaderboard", systemImage: "trophy.fill")
                    }
                    .disabled(!gameCenter.canPlayOnline)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await gameCenter.refreshMatches() }
                    } label: {
                        Label("Refresh games", systemImage: "arrow.clockwise")
                    }
                    .disabled(gameCenter.isLoadingMatches)
                }
            }
            .refreshable { await gameCenter.refreshMatches() }
            .task { await gameCenter.refreshMatches() }
            .navigationDestination(item: $selectedChat) { route in
                MatchChatView(gameCenter: gameCenter, matchID: route.matchID, matchTitle: route.title)
            }
            .navigationDestination(item: $selectedWaiting) { route in
                MatchWaitingView(
                    gameCenter: gameCenter,
                    matchID: route.matchID,
                    onOpenMatch: onOpenMatch
                )
            }
            .sheet(isPresented: $showChallengeSheet) {
                ChallengeFromMyGamesSheet(
                    gameCenter: gameCenter,
                    access: access,
                    preferences: preferences,
                    onInviteSent: onInviteSent
                )
            }
            .confirmationDialog(
                pendingAction?.title ?? "",
                isPresented: Binding(
                    get: { pendingAction != nil },
                    set: { if !$0 { pendingAction = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let pendingAction {
                    Button(actionTitle(for: pendingAction), role: .destructive) {
                        perform(pendingAction)
                    }
                    Button("Cancel", role: .cancel) {}
                }
            } message: {
                Text(pendingAction?.message ?? "")
            }
            .confirmationDialog(
                rematchDialogTitle,
                isPresented: Binding(
                    get: { rematchTarget != nil },
                    set: { if !$0 { rematchTarget = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let target = rematchTarget {
                    Button("Challenge Again") {
                        sendRematch(to: target)
                    }
                    .disabled(isRematchSubmitting)
                    Button("Cancel", role: .cancel) {}
                }
            } message: {
                Text(rematchDialogMessage)
            }
            .alert("Game Center", isPresented: Binding(
                get: { actionError != nil },
                set: { if !$0 { actionError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(actionError ?? "")
            }
        }
    }

    private var rematchDialogTitle: String {
        guard let target = rematchTarget else { return "Rematch?" }
        if target.opponentNames.count == 1 {
            return "Challenge \(target.opponentNames[0]) again?"
        }
        return "Challenge these players again?"
    }

    private var rematchDialogMessage: String {
        guard let target = rematchTarget else { return "" }
        if target.opponentNames.count == 1 {
            return "Sends a new invite to \(target.opponentNames[0]). They'll see it in their My Games."
        }
        return "Sends a new invite to \(target.opponentNames.joined(separator: ", ")). They'll see it in their My Games."
    }

    @ViewBuilder
    private var challengeFriendSection: some View {
        Section {
            Button {
                showChallengeSheet = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "person.badge.plus.fill")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(PlayerTheme.all[0].color)
                        .frame(width: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Challenge a Friend")
                            .font(.headline)
                            .foregroundStyle(AppTheme.ink)
                        Text("Invite-only — only people you choose")
                            .font(.caption)
                            .foregroundStyle(AppTheme.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(AppTheme.muted)
                }
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("challenge-friend-button")
        }
    }

    @ViewBuilder
    private var matchSections: some View {
        let yourTurn = gameCenter.matches.filter { $0.phase == .yourTurn }
        let waiting = gameCenter.matches.filter { $0.phase == .waiting }
        let invitationsPending = gameCenter.matches.filter { $0.phase == .matching }
        let finished = gameCenter.matches.filter { $0.phase == .finished }

        if yourTurn.isEmpty && waiting.isEmpty && invitationsPending.isEmpty && finished.isEmpty {
            Section("My Games") {
                ContentUnavailableView(
                    "No games yet",
                    systemImage: "square.grid.3x3.fill",
                    description: Text("Start a New Game from the Play tab and invite people you know.")
                )
            }
        }
        if !yourTurn.isEmpty {
            Section("Your Move · \(yourTurn.count)") {
                ForEach(yourTurn) { matchRow($0) }
            }
        }
        if !waiting.isEmpty {
            Section("Waiting · \(waiting.count)") {
                ForEach(waiting) { matchRow($0) }
            }
        }
        if !invitationsPending.isEmpty {
            Section("Invitations Pending · \(invitationsPending.count)") {
                ForEach(invitationsPending) { matchRow($0) }
            }
        }
        if !finished.isEmpty {
            Section("Completed · \(finished.count)") {
                ForEach(finished) { matchRow($0) }
            }
        }
    }

    private func matchRow(_ match: OnlineMatchSummary) -> some View {
        HStack(spacing: 12) {
            Button {
                // A still-matching row can't open the real board — Game Center's placeholder
                // participants would become player colours — so it gets the waiting screen
                // instead of being dead to the touch.
                if match.phase == .matching {
                    selectedWaiting = WaitingRoute(matchID: match.id)
                } else {
                    Task { await onOpenMatch(match.id) }
                }
            } label: {
                MatchRowContent(match: match)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("online-match-\(match.id)")

            Button {
                selectedChat = ChatRoute(matchID: match.id, title: match.title)
            } label: {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.body.weight(.semibold))
                    .frame(width: 38, height: 38)
                    .background(AppTheme.panelRaised, in: Circle())
                    .foregroundStyle(PlayerTheme.all[0].color)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Chat with \(match.title)")
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if match.phase == .finished {
                Button("Remove", systemImage: "trash", role: .destructive) {
                    pendingAction = .remove(match)
                }
            } else {
                Button("Resign", systemImage: "flag.fill", role: .destructive) {
                    pendingAction = .resign(match)
                }
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if match.phase == .finished, canRematch(match) {
                Button("Rematch", systemImage: "arrow.2.squarepath") {
                    prepareRematch(match)
                }
                .tint(PlayerTheme.all[0].color)
            }
        }
        .contextMenu {
            if match.phase == .finished {
                if canRematch(match) {
                    Button("Challenge Again", systemImage: "arrow.2.squarepath") {
                        prepareRematch(match)
                    }
                }
                Button("Remove from My Games", systemImage: "trash", role: .destructive) {
                    pendingAction = .remove(match)
                }
            } else {
                Button("Resign Game", systemImage: "flag.fill", role: .destructive) {
                    pendingAction = .resign(match)
                }
            }
        }
    }

    private func actionTitle(for action: MatchAction) -> String {
        switch action {
        case .resign: "Resign Game"
        case .remove: "Remove Game"
        }
    }

    private func perform(_ action: MatchAction) {
        Task {
            do {
                switch action {
                case .resign(let match): try await gameCenter.resign(matchID: match.id)
                case .remove(let match): try await gameCenter.remove(matchID: match.id)
                }
            } catch {
                actionError = error.localizedDescription
            }
            pendingAction = nil
        }
    }

    private func canRematch(_ match: OnlineMatchSummary) -> Bool {
        let opponentIDs = match.opponents.map(\.id)
        guard !opponentIDs.isEmpty else { return false }
        let knownIDs = Set(gameCenter.inviteCandidates.map(\.id))
        return opponentIDs.allSatisfy { knownIDs.contains($0) }
    }

    private func prepareRematch(_ match: OnlineMatchSummary) {
        let opponentIDs = match.opponents.map(\.id)
        let opponentNames = match.opponents.map(\.name)
        rematchTarget = RematchTarget(
            matchID: match.id,
            opponentIDs: opponentIDs,
            opponentNames: opponentNames
        )
    }

    private func sendRematch(to target: RematchTarget) {
        guard !isRematchSubmitting else { return }
        isRematchSubmitting = true
        let players = target.opponentIDs.count + 1
        var settings = preferences.makeGameSettings(
            players: players,
            aiSeats: Array(repeating: false, count: players)
        )
        settings.turnMemory = .off
        Task {
            do {
                try await gameCenter.invitePlayers(recipientIDs: target.opponentIDs, settings: settings)
                isRematchSubmitting = false
                rematchTarget = nil
                if gameCenter.activeMatch == nil {
                    onInviteSent()
                }
            } catch {
                actionError = error.localizedDescription
                isRematchSubmitting = false
                rematchTarget = nil
            }
        }
    }
}

private struct MatchRowContent: View {
    let match: OnlineMatchSummary

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                Circle()
                    .fill(PlayerTheme.all[avatarColorIndex].color.opacity(0.22))
                    .frame(width: 46, height: 46)
                Text(initials)
                    .font(.subheadline.bold())
                    .foregroundStyle(PlayerTheme.all[avatarColorIndex].color)
                Circle()
                    .fill(isAnyoneActive ? Color.green : Color.gray)
                    .frame(width: 12, height: 12)
                    .overlay(Circle().stroke(AppTheme.panel, lineWidth: 2))
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(match.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(match.statusText)
                    .font(.subheadline.weight(match.phase == .yourTurn ? .bold : .regular))
                    .foregroundStyle(match.phase == .yourTurn ? PlayerTheme.all[0].color : AppTheme.muted)
                    .lineLimit(1)
                Text(activityText)
                    .font(.caption)
                    .foregroundStyle(isAnyoneActive ? Color.green : AppTheme.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if match.playerCount > 2 {
                Label("\(match.playerCount)", systemImage: "person.2.fill")
                    .font(.caption.bold())
                    .foregroundStyle(AppTheme.muted)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(match.title), \(match.statusText), \(activityText)")
    }

    private var isAnyoneActive: Bool { match.opponents.contains(where: \.isActiveNow) }
    private var avatarColorIndex: Int { abs(match.id.hashValue) % PlayerTheme.all.count }
    private var initials: String {
        let words = match.title.split(separator: " ").prefix(2)
        return words.compactMap(\.first).map(String.init).joined().uppercased()
    }
    private var activityText: String {
        if isAnyoneActive { return "Active in your game now" }
        if match.phase == .matching {
            let pendingCount = match.pendingPlayerCount
            if pendingCount == 1, let name = match.pendingPlayerNames.first {
                return "Waiting for \(name) to respond"
            } else if pendingCount > 0 {
                return "Waiting for \(pendingCount) players to respond"
            }
            return "Tap to see invite status"
        }
        if match.phase == .finished {
            return match.result ?? "Game finished"
        }
        guard let date = match.opponents.compactMap(\.lastActive).max() ?? match.lastActivity else { return "Away" }
        return "Active \(date.formatted(.relative(presentation: .named)))"
    }
}

/// Sheet for challenging a friend directly from My Games. Streamlined version of
/// OnlineInviteStepView that fits the My Games context (already online-authenticated,
/// no mode selection needed).
private struct ChallengeFromMyGamesSheet: View {
    private static let maxInvitees = 3

    let gameCenter: GameCenterService
    let access: GameAccessStore
    let preferences: AppPreferencesStore
    let onInviteSent: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedInviteeIDs: Set<String> = []
    @State private var isSubmitting = false
    @State private var invitationErrorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        Circle().fill(PlayerTheme.all[0].color).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("You").font(.subheadline.weight(.semibold))
                            Text("Challenging from this device")
                                .font(.caption)
                                .foregroundStyle(AppTheme.muted)
                        }
                        Spacer()
                        Text("PLAYER")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(PlayerTheme.all[0].color)
                    }
                }

                Section {
                    if gameCenter.isLoadingInviteCandidates && gameCenter.inviteCandidates.isEmpty {
                        HStack {
                            ProgressView()
                            Text("Loading people you know…").foregroundStyle(AppTheme.muted)
                            Spacer()
                        }
                    } else if gameCenter.inviteCandidates.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("No known players yet", systemImage: "person.crop.circle.badge.questionmark")
                                .font(.subheadline.weight(.semibold))
                            Text("Open Friends & Activity to add Game Center friends, then refresh this list.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.muted)
                        }
                    } else {
                        ForEach(gameCenter.inviteCandidates) { candidate in
                            inviteCandidateRow(candidate)
                        }
                    }
                } header: {
                    Text("Choose Opponents")
                } footer: {
                    Text("Choose one to three people — only they receive invitations. No strangers can join.")
                }

                Section {
                    HStack(spacing: 10) {
                        Button {
                            gameCenter.showFriendsAndActivity()
                        } label: {
                            Label("Friends & Activity", systemImage: "person.2.fill")
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("my-games-gc-friends-activity")

                        if gameCenter.friendsAccessState == .notDetermined {
                            Button {
                                Task { await gameCenter.refreshInviteCandidates(requestFriendsAccess: true) }
                            } label: {
                                Label("Show My Friends", systemImage: "checkmark.shield")
                            }
                            .buttonStyle(.bordered)
                            .disabled(gameCenter.isLoadingInviteCandidates)
                        }
                    }

                    if gameCenter.friendsAccessState == .denied || gameCenter.friendsAccessState == .restricted {
                        Text("Game Center friend-list access is off. Recent players can still appear here.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.muted)
                    }

                    if let error = gameCenter.inviteCandidatesError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                if let invitationErrorMessage {
                    Section {
                        Label(invitationErrorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(AppTheme.backgroundGradient.ignoresSafeArea())
            .navigationTitle("Challenge a Friend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        sendInvitations()
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text(sendInvitesTitle)
                        }
                    }
                    .fontWeight(.bold)
                    .disabled(!gameCenter.canPlayOnline || isSubmitting || selectedInviteeIDs.isEmpty)
                    .accessibilityIdentifier("my-games-send-invitations")
                }
            }
            .task {
                await gameCenter.refreshInviteCandidates()
            }
        }
    }

    private var sendInvitesTitle: String {
        if selectedInviteeIDs.isEmpty { return "Choose" }
        if selectedInviteeIDs.count == 1,
           let name = gameCenter.inviteCandidates.first(where: { selectedInviteeIDs.contains($0.id) })?.name {
            return "Invite \(name)"
        }
        return "Invite \(selectedInviteeIDs.count)"
    }

    private func inviteCandidateRow(_ candidate: OnlineInviteCandidate) -> some View {
        let isSelected = selectedInviteeIDs.contains(candidate.id)
        let selectionIsFull = selectedInviteeIDs.count >= Self.maxInvitees && !isSelected
        return Button {
            if isSelected {
                selectedInviteeIDs.remove(candidate.id)
            } else if !selectionIsFull {
                selectedInviteeIDs.insert(candidate.id)
            }
            invitationErrorMessage = nil
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(candidate.isActiveNow ? Color.green : AppTheme.muted.opacity(0.55))
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(candidate.name)
                        .font(.subheadline.weight(.semibold))
                    Text(candidate.activityText)
                        .font(.caption)
                        .foregroundStyle(candidate.isActiveNow ? Color.green : AppTheme.muted)
                }
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? PlayerTheme.all[0].color : AppTheme.muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(selectionIsFull)
        .accessibilityLabel(
            "\(candidate.name), \(candidate.activityText), \(isSelected ? "Selected" : "Not selected")"
        )
    }

    private func sendInvitations() {
        guard !selectedInviteeIDs.isEmpty else { return }
        isSubmitting = true
        invitationErrorMessage = nil
        let players = selectedInviteeIDs.count + 1
        var settings = preferences.makeGameSettings(
            players: players,
            aiSeats: Array(repeating: false, count: players)
        )
        settings.turnMemory = .off
        let recipientIDs = Array(selectedInviteeIDs)

        Task {
            do {
                try await gameCenter.invitePlayers(recipientIDs: recipientIDs, settings: settings)
                isSubmitting = false
                dismiss()
                if gameCenter.activeMatch == nil {
                    onInviteSent()
                }
            } catch {
                invitationErrorMessage = error.localizedDescription
                isSubmitting = false
            }
        }
    }
}

#Preview {
    MyGamesTabView(
        gameCenter: GameCenterService(),
        access: GameAccessStore(),
        preferences: AppPreferencesStore(),
        onOpenMatch: { _ in },
        onInviteSent: {}
    )
    .preferredColorScheme(.dark)
}
