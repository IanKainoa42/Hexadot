import SwiftUI

/// The single entry point for starting any new game, local or online. Replaces the
/// old split between `GameSettingsView` (local-only) and `MultiplayerHubView`'s
/// invite composer (online-only, implicit player count). Player count is chosen
/// first via a segmented control, before anything else — the seat/invite slots
/// that follow are sized to that choice, not the other way around.
///
/// Every pushed destination is a fully self-contained view that receives what it
/// needs as constructor parameters and owns its own `@State`, rather than reading
/// `@State` declared on `NewGameFlowView` itself from inside a
/// `navigationDestination` closure. A shared-state version of this flow was tried
/// first and reliably went stale — a value written on one pushed destination
/// (e.g. resizing the seat roster right before pushing the next screen) did not
/// reliably show up when the following destination read it, even though
/// `NavigationStack`'s own `path` and simple `Binding`-driven controls (the
/// segmented player-count picker) always updated correctly. Root cause not fully
/// isolated; this per-destination-owns-its-state structure sidesteps it entirely.
struct NewGameFlowView: View {
    // Local and Online intentionally diverge here. Local declares a player count
    // up front (there's no "who" to pick — just seats and an AI/human toggle),
    // so count-first reads naturally. Online is the opposite: like inviting
    // people to any group chat or a normal multiplayer game, you pick who you
    // want to play with and the count falls out of that — forcing a count
    // before you know who's around/willing gets it backwards. So Online skips
    // straight from the mode card into a single invite-picker screen.
    private enum Step: Hashable {
        case localPlayerCount
        case localSeats(Int)
        case onlineInvite
    }

    let store: GameStore
    let access: GameAccessStore
    let gameCenter: GameCenterService
    let preferences: AppPreferencesStore
    let onStart: (GameSettings) -> Bool
    let onInvitePlayers: (GameSettings, [String]) async throws -> Void
    let onOnlineInvitesSent: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var path: [Step] = []
    @State private var playerCount = 2
    @State private var showFullGameSheet = false
    @State private var isCheckingOnlineAccess = false

    var body: some View {
        NavigationStack(path: $path) {
            modeStepView
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .localPlayerCount:
                        localPlayerCountStepView
                    case .localSeats(let count):
                        LocalSeatsStepView(
                            playerCount: count,
                            access: access,
                            preferences: preferences,
                            onStart: onStart,
                            showFullGameSheet: $showFullGameSheet,
                            // Resolved once here, at the sheet's own root context, and
                            // handed down as a plain closure — not re-resolved via
                            // `@Environment(\.dismiss)` inside the pushed destination
                            // itself. `dismiss` inside a view several `navigationDestination`
                            // pushes deep was observed to sometimes pop the NavigationStack
                            // back one step instead of closing the sheet (reported: tapping
                            // "Start Local Game" landed back on the player-count screen
                            // instead of starting the game) — same family of cross-destination
                            // unreliability as the `@State` staleness fixed earlier in this
                            // flow, now showing up in environment-resolved actions instead.
                            onDismiss: { dismiss() }
                        )
                    case .onlineInvite:
                        OnlineInviteStepView(
                            gameCenter: gameCenter,
                            preferences: preferences,
                            onInvitePlayers: onInvitePlayers,
                            onOnlineInvitesSent: onOnlineInvitesSent,
                            onDismiss: { dismiss() }
                        )
                    }
                }
        }
        .sheet(isPresented: $showFullGameSheet) {
            FullGameView(access: access, onUnlocked: {})
        }
    }

    // MARK: - Step 1: Mode

    private var modeStepView: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("Choose how you want to play")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)

                modeCard(
                    title: "Local",
                    subtitle: "Pass the device between people on this device. Computers can fill empty seats.",
                    icon: "iphone.gen3.radiowaves.left.and.right",
                    accent: PlayerTheme.all[0].color
                ) {
                    path.append(.localPlayerCount)
                }
                .accessibilityIdentifier("new-game-mode-local")

                modeCard(
                    title: "Online",
                    subtitle: "Invite named Game Center players. No automatch — only people you choose.",
                    icon: access.isUnlocked ? "globe" : "lock.fill",
                    accent: PlayerTheme.all[2].color
                ) {
                    chooseOnline()
                }
                .accessibilityIdentifier("new-game-mode-online")
                .overlay {
                    if isCheckingOnlineAccess {
                        ProgressView().padding(.trailing, 16)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
            .padding(20)
        }
        .background(AppTheme.backgroundGradient.ignoresSafeArea())
        .navigationTitle("New Game")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
        }
    }

    private func modeCard(
        title: String,
        subtitle: String,
        icon: String,
        accent: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(accent)
                    .frame(width: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(AppTheme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(AppTheme.muted)
            }
            .padding(16)
            .panelStyle()
        }
        .buttonStyle(.plain)
        .disabled(isCheckingOnlineAccess)
    }

    private func chooseOnline() {
        guard !isCheckingOnlineAccess else { return }
        isCheckingOnlineAccess = true
        Task {
            await access.refreshEntitlement()
            isCheckingOnlineAccess = false
            guard access.isUnlocked else {
                showFullGameSheet = true
                return
            }
            path.append(.onlineInvite)
            await gameCenter.refreshInviteCandidates()
        }
    }

    // MARK: - Step 2 (Local only): Player count

    private var localPlayerCountStepView: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 12)
            VStack(spacing: 8) {
                Text("How many players?")
                    .font(.title3.bold())
                Text("Total players sharing this device.")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.muted)
                    .multilineTextAlignment(.center)
            }

            Picker("Players", selection: $playerCount) {
                Text("2").tag(2)
                Text("3").tag(3)
                Text("4").tag(4)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("new-game-player-count")
            .padding(.horizontal, 24)

            Spacer()
        }
        .padding(.top, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.backgroundGradient.ignoresSafeArea())
        .navigationTitle("Local Game")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Next") { path.append(.localSeats(playerCount)) }
                    .fontWeight(.bold)
            }
        }
    }
}

// MARK: - Step 3a: Local seats

/// Owns its own seat roster, seeded fresh from `playerCount` at construction —
/// see the note on `NewGameFlowView` for why this can't be a computed property
/// reading state declared on the parent flow view instead.
private struct LocalSeatsStepView: View {
    let playerCount: Int
    let access: GameAccessStore
    let preferences: AppPreferencesStore
    let onStart: (GameSettings) -> Bool
    @Binding var showFullGameSheet: Bool
    let onDismiss: () -> Void

    @State private var aiSeats: [Bool]

    init(
        playerCount: Int,
        access: GameAccessStore,
        preferences: AppPreferencesStore,
        onStart: @escaping (GameSettings) -> Bool,
        showFullGameSheet: Binding<Bool>,
        onDismiss: @escaping () -> Void
    ) {
        self.playerCount = playerCount
        self.access = access
        self.preferences = preferences
        self.onStart = onStart
        _showFullGameSheet = showFullGameSheet
        self.onDismiss = onDismiss
        var seats = Array(repeating: true, count: playerCount)
        if !seats.isEmpty { seats[0] = false }
        _aiSeats = State(initialValue: seats)
    }

    var body: some View {
        Form {
            Section {
                ForEach(0..<playerCount, id: \.self) { player in
                    HStack(spacing: 12) {
                        seatLabel(player)
                        Spacer(minLength: 8)
                        if player == 0 {
                            Label("Local Person · You", systemImage: "person.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        } else if !access.isUnlocked {
                            Button {
                                showFullGameSheet = true
                            } label: {
                                Label("Computer (AI)", systemImage: "lock.fill")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.borderless)
                            .accessibilityHint("Unlock Full Game to change this seat to a local person.")
                            .accessibilityIdentifier("seat-\(player)-type-control")
                        } else {
                            Picker("\(seatName(player)) type", selection: aiBinding(for: player)) {
                                Label("Local Person", systemImage: "person.fill").tag(false)
                                Label("Computer (AI)", systemImage: "cpu").tag(true)
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .accessibilityLabel("\(seatName(player)) player type")
                            .accessibilityValue(aiBinding(for: player).wrappedValue ? "Computer (AI)" : "Local Person")
                            .accessibilityIdentifier("seat-\(player)-type-control")
                        }
                    }
                }
            } header: {
                Text("Local Players")
            } footer: {
                Text("Tap a player type to replace a local person with a computer, or a computer with a local person.")
            }
        }
        .navigationTitle("Local Game")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Start Local Game") { startLocalGame() }
                    .fontWeight(.bold)
                    .accessibilityIdentifier("start-local-game")
            }
        }
    }

    private func aiBinding(for player: Int) -> Binding<Bool> {
        Binding(
            get: { aiSeats.indices.contains(player) ? aiSeats[player] : false },
            set: { value in
                while aiSeats.count <= player { aiSeats.append(false) }
                aiSeats[player] = value
            }
        )
    }

    private func enforceFreeSeats() {
        guard !access.isUnlocked else { return }
        while aiSeats.count < playerCount { aiSeats.append(true) }
        for player in 1..<playerCount { aiSeats[player] = true }
    }

    private func startLocalGame() {
        enforceFreeSeats()
        let settings = preferences.makeGameSettings(players: playerCount, aiSeats: aiSeats)
        if onStart(settings) {
            onDismiss()
        } else {
            showFullGameSheet = true
        }
    }

    private func seatName(_ player: Int) -> String {
        "Player \(player + 1)"
    }

    private func seatLabel(_ player: Int) -> some View {
        HStack(spacing: 9) {
            Circle()
                .fill(PlayerTheme.all[player].color)
                .frame(width: 11, height: 11)
            VStack(alignment: .leading, spacing: 1) {
                Text(seatName(player))
                    .font(.subheadline.weight(.semibold))
                Text(PlayerTheme.all[player].name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Step 3b: Online invite

/// Mirrors how a normal multiplayer game (or a group chat) handles "play with
/// friends": pick who you want, the game is that many people. No pre-declared
/// target count to hit — Send enables as soon as you've picked at least one
/// person, same as the pre-redesign invite flow this replaces.
private struct OnlineInviteStepView: View {
    private static let maxInvitees = 3

    let gameCenter: GameCenterService
    let preferences: AppPreferencesStore
    let onInvitePlayers: (GameSettings, [String]) async throws -> Void
    let onOnlineInvitesSent: () -> Void
    let onDismiss: () -> Void

    @State private var selectedInviteeIDs: Set<String> = []
    @State private var isSubmitting = false
    @State private var invitationErrorMessage: String?

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    Circle().fill(PlayerTheme.all[0].color).frame(width: 10, height: 10)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("You").font(.subheadline.weight(.semibold))
                        Text("Online person on this device")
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
                Text("Invite People")
            } footer: {
                Text("Choose one to three people — only they receive invitations. Hexadot never uses Quick Match.")
            }

            Section {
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
        .navigationTitle("Online Game")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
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
                .accessibilityIdentifier("send-private-invitations")
            }
        }
    }

    private var sendInvitesTitle: String {
        if selectedInviteeIDs.isEmpty { return "Choose People to Invite" }
        if selectedInviteeIDs.count == 1,
           let name = gameCenter.inviteCandidates.first(where: { selectedInviteeIDs.contains($0.id) })?.name {
            return "Invite \(name)"
        }
        return "Send Invites to \(selectedInviteeIDs.count) People"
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
        .accessibilityIdentifier("invite-player-\(candidate.id)")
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
                try await onInvitePlayers(settings, recipientIDs)
                isSubmitting = false
                onDismiss()
                // GameCenterService.invitePlayers only auto-opens the match itself (which
                // already switches the app to the Play tab) in the rare case nobody needs
                // to be waited on. Otherwise land on My Games, where the new "Invitations
                // Pending" row is now visible.
                if gameCenter.activeMatch == nil {
                    onOnlineInvitesSent()
                }
            } catch {
                invitationErrorMessage = error.localizedDescription
                isSubmitting = false
            }
        }
    }
}

#Preview {
    NewGameFlowView(
        store: GameStore(),
        access: GameAccessStore(),
        gameCenter: GameCenterService(),
        preferences: AppPreferencesStore(),
        onStart: { _ in true },
        onInvitePlayers: { _, _ in },
        onOnlineInvitesSent: {}
    )
    .preferredColorScheme(.dark)
}
