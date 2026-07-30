import SwiftUI

struct MultiplayerHubView: View {
    let gameCenter: GameCenterService
    let defaultSettings: GameSettings
    let onInvitePlayers: (GameSettings, [String]) async throws -> Void
    let onOpenMatch: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: GameSettings
    @State private var pendingAction: MatchAction?
    @State private var actionError: String?
    @State private var isStartingMatch = false
    @State private var selectedInviteeIDs: Set<String> = []
    @State private var invitationStatusMessage: String?
    @State private var selectedChat: ChatRoute?

    private struct ChatRoute: Identifiable, Hashable {
        let matchID: String
        let title: String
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

    init(
        gameCenter: GameCenterService,
        defaultSettings: GameSettings,
        onInvitePlayers: @escaping (GameSettings, [String]) async throws -> Void,
        onOpenMatch: @escaping (String) -> Void
    ) {
        self.gameCenter = gameCenter
        self.defaultSettings = defaultSettings
        self.onInvitePlayers = onInvitePlayers
        self.onOpenMatch = onOpenMatch
        var initial = defaultSettings
        initial.players = min(max(initial.players, 2), 4)
        initial.aiSeats = Array(repeating: false, count: initial.players)
        initial.turnMemory = .off
        _draft = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            List {
                newGameSection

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
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await refreshOnlineData() }
                    } label: {
                        Label("Refresh games and players", systemImage: "arrow.clockwise")
                    }
                    .disabled(gameCenter.isLoadingMatches || gameCenter.isLoadingInviteCandidates)
                }
            }
            .refreshable { await refreshOnlineData() }
            .task { await refreshOnlineData() }
            .navigationDestination(item: $selectedChat) { route in
                MatchChatView(gameCenter: gameCenter, matchID: route.matchID, matchTitle: route.title)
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

    private var newGameSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("START A PRIVATE GAME")
                            .font(.caption.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(AppTheme.muted)
                        Text("Invite Online Players")
                            .font(.title3.bold())
                    }
                    Spacer()
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.title2)
                        .foregroundStyle(PlayerTheme.all[0].color)
                }

                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(PlayerTheme.all[0].color)
                            .frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("You")
                                .font(.subheadline.weight(.semibold))
                            Text("Online person on this device")
                                .font(.caption)
                                .foregroundStyle(AppTheme.muted)
                        }
                        Spacer()
                        Text("PLAYER")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(PlayerTheme.all[0].color)
                    }
                    .padding(.vertical, 10)

                    if gameCenter.isLoadingInviteCandidates && gameCenter.inviteCandidates.isEmpty {
                        Divider().padding(.leading, 34)
                        HStack {
                            ProgressView()
                            Text("Loading people you know…")
                                .foregroundStyle(AppTheme.muted)
                            Spacer()
                        }
                        .padding(.vertical, 14)
                    } else if gameCenter.inviteCandidates.isEmpty {
                        Divider().padding(.leading, 34)
                        VStack(alignment: .leading, spacing: 6) {
                            Label("No known players yet", systemImage: "person.crop.circle.badge.questionmark")
                                .font(.subheadline.weight(.semibold))
                            Text("Open Friends & Activity to add Game Center friends, then refresh this list.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 12)
                    } else {
                        ForEach(gameCenter.inviteCandidates) { candidate in
                            Divider().padding(.leading, 34)
                            inviteCandidateRow(candidate)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .background(AppTheme.panelRaised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                Text("Choose one to three named people. Only those people receive invitations—Hexadot never uses Quick Match here.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.muted)

                HStack(spacing: 10) {
                    Button {
                        gameCenter.showFriendsAndActivity()
                    } label: {
                        Label("Friends & Activity", systemImage: "person.2.fill")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("game-center-friends-activity")

                    if gameCenter.friendsAccessState == .notDetermined {
                        Button {
                            Task { await gameCenter.refreshInviteCandidates(requestFriendsAccess: true) }
                        } label: {
                            Label("Show My Friends", systemImage: "checkmark.shield")
                        }
                        .buttonStyle(.bordered)
                        .disabled(gameCenter.isLoadingInviteCandidates)
                        .accessibilityIdentifier("request-game-center-friends")
                    }
                }

                if gameCenter.friendsAccessState == .denied || gameCenter.friendsAccessState == .restricted {
                    Text("Game Center friend-list access is off. Recent players can still appear here; Friends & Activity remains available.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.muted)
                }

                if let error = gameCenter.inviteCandidatesError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                HStack(spacing: 12) {
                    Picker("Board", selection: $draft.boardSize) {
                        ForEach(BoardSize.allCases) { size in Text(size.title).tag(size) }
                    }
                    Picker("Terrain", selection: $draft.terrain) {
                        ForEach(TerrainMode.allCases) { terrain in Text(terrain.title).tag(terrain) }
                    }
                }
                .font(.subheadline)

                Label(
                    "The board stays closed until every invited person accepts.",
                    systemImage: "lock.shield.fill"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(PlayerTheme.all[2].color)

                if let invitationStatusMessage {
                    Label(invitationStatusMessage, systemImage: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.green)
                        .accessibilityIdentifier("invitation-status")
                }

                Button {
                    sendInvitations()
                } label: {
                    Label(inviteButtonTitle, systemImage: "paperplane.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(PlayerTheme.all[0].color)
                .disabled(!gameCenter.canPlayOnline || isStartingMatch || selectedInviteeIDs.isEmpty)
                .accessibilityIdentifier("send-private-invitations")
            }
            .padding(.vertical, 8)
        }
    }

    private func inviteCandidateRow(_ candidate: OnlineInviteCandidate) -> some View {
        let isSelected = selectedInviteeIDs.contains(candidate.id)
        let selectionIsFull = selectedInviteeIDs.count >= 3 && !isSelected
        return Button {
            if isSelected {
                selectedInviteeIDs.remove(candidate.id)
            } else if !selectionIsFull {
                selectedInviteeIDs.insert(candidate.id)
            }
            invitationStatusMessage = nil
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
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(selectionIsFull)
        .accessibilityLabel(
            "\(candidate.name), \(candidate.activityText), \(isSelected ? "Selected" : "Not selected")"
        )
        .accessibilityIdentifier("invite-player-\(candidate.id)")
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
                    description: Text("Select people you know above and send private invitations.")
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
                guard match.phase != .matching else { return }
                dismiss()
                onOpenMatch(match.id)
            } label: {
                MatchRowContent(match: match)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(match.phase == .matching)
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
        .contextMenu {
            if match.phase == .finished {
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

    private var selectedCandidates: [OnlineInviteCandidate] {
        gameCenter.inviteCandidates.filter { selectedInviteeIDs.contains($0.id) }
    }

    private var inviteButtonTitle: String {
        let selected = selectedCandidates
        if selected.count == 1, let name = selected.first?.name {
            return "Invite \(name)"
        }
        if selected.isEmpty { return "Choose People to Invite" }
        return "Send Invites to \(selected.count) People"
    }

    private func refreshOnlineData() async {
        await gameCenter.refreshMatches()
        await gameCenter.refreshInviteCandidates()
        let availableIDs = Set(gameCenter.inviteCandidates.map(\.id))
        selectedInviteeIDs.formIntersection(availableIDs)
    }

    private func sendInvitations() {
        let selected = selectedCandidates
        guard !selected.isEmpty else { return }
        isStartingMatch = true
        var settings = draft
        settings.players = selected.count + 1
        settings.aiSeats = Array(repeating: false, count: settings.players)
        settings.turnMemory = .off

        Task {
            do {
                try await onInvitePlayers(settings, selected.map(\.id))
                let names = selected.map(\.name)
                invitationStatusMessage = names.count == 1
                    ? "Invitation sent to \(names[0])."
                    : "Invitations sent to \(names.joined(separator: ", "))."
                selectedInviteeIDs.removeAll()
                await gameCenter.refreshMatches()
            } catch is CancellationError {
                // The view owns this invitation task; cancellation is not an error.
            } catch {
                actionError = error.localizedDescription
            }
            isStartingMatch = false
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
        if match.phase == .matching { return "Board locked until everyone accepts" }
        guard let date = match.opponents.compactMap(\.lastActive).max() ?? match.lastActivity else { return "Away" }
        return "Active \(date.formatted(.relative(presentation: .named)))"
    }
}

#Preview {
    MultiplayerHubView(
        gameCenter: GameCenterService(),
        defaultSettings: GameSettings(),
        onInvitePlayers: { _, _ in },
        onOpenMatch: { _ in }
    )
    .preferredColorScheme(.dark)
}
