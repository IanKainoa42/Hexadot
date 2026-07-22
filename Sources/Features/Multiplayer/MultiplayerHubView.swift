import SwiftUI

struct MultiplayerHubView: View {
    let gameCenter: GameCenterService
    let defaultSettings: GameSettings
    let onFindMatch: (GameSettings) -> Void
    let onOpenMatch: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: GameSettings
    @State private var pendingAction: MatchAction?
    @State private var actionError: String?
    @State private var isStartingMatch = false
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
        onFindMatch: @escaping (GameSettings) -> Void,
        onOpenMatch: @escaping (String) -> Void
    ) {
        self.gameCenter = gameCenter
        self.defaultSettings = defaultSettings
        self.onFindMatch = onFindMatch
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
                        Text("START A NEW GAME")
                            .font(.caption.weight(.bold))
                            .tracking(1.1)
                            .foregroundStyle(AppTheme.muted)
                        Text(playerChoiceTitle)
                            .font(.title3.bold())
                    }
                    Spacer()
                    Image(systemName: "person.2.fill")
                        .font(.title2)
                        .foregroundStyle(PlayerTheme.all[0].color)
                }

                Picker("Number of players", selection: $draft.players) {
                    Text("1 vs 1").tag(2)
                    Text("3 Players").tag(3)
                    Text("4 Players").tag(4)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("online-player-count")
                .onChange(of: draft.players) { _, players in
                    draft.aiSeats = Array(repeating: false, count: players)
                }

                Text(playerChoiceDetail)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.muted)

                HStack(spacing: 12) {
                    Picker("Board", selection: $draft.boardSize) {
                        ForEach(BoardSize.allCases) { size in Text(size.title).tag(size) }
                    }
                    Picker("Terrain", selection: $draft.terrain) {
                        ForEach(TerrainMode.allCases) { terrain in Text(terrain.title).tag(terrain) }
                    }
                }
                .font(.subheadline)

                Button {
                    startMatch()
                } label: {
                    Label(findMatchTitle, systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(PlayerTheme.all[0].color)
                .disabled(!gameCenter.canPlayOnline || isStartingMatch)
                .accessibilityIdentifier("find-online-match")
            }
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private var matchSections: some View {
        let yourTurn = gameCenter.matches.filter { $0.phase == .yourTurn }
        let waiting = gameCenter.matches.filter { $0.phase == .waiting || $0.phase == .matching }
        let finished = gameCenter.matches.filter { $0.phase == .finished }

        if yourTurn.isEmpty && waiting.isEmpty && finished.isEmpty {
            Section("My Games") {
                ContentUnavailableView(
                    "No games yet",
                    systemImage: "square.grid.3x3.fill",
                    description: Text("Choose exactly how many people you want above, then start matchmaking.")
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

    private var playerChoiceTitle: String {
        switch draft.players {
        case 2: "Head-to-head"
        case 3: "Three-player match"
        default: "Four-player match"
        }
    }

    private var playerChoiceDetail: String {
        switch draft.players {
        case 2: "Game Center will wait for exactly one opponent."
        case 3: "Game Center will wait until exactly three people are seated."
        default: "Game Center will wait until exactly four people are seated."
        }
    }

    private var findMatchTitle: String {
        draft.players == 2 ? "Find a 1 vs 1 Game" : "Find a \(draft.players)-Player Game"
    }

    private func startMatch() {
        isStartingMatch = true
        var settings = draft
        settings.aiSeats = Array(repeating: false, count: draft.players)
        settings.turnMemory = .off
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            onFindMatch(settings)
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
        if isAnyoneActive { return "Active now" }
        guard let date = match.opponents.compactMap(\.lastActive).max() ?? match.lastActivity else { return "Away" }
        return "Active \(date.formatted(.relative(presentation: .named)))"
    }
}

#Preview {
    MultiplayerHubView(
        gameCenter: GameCenterService(),
        defaultSettings: GameSettings(),
        onFindMatch: { _ in },
        onOpenMatch: { _ in }
    )
    .preferredColorScheme(.dark)
}
