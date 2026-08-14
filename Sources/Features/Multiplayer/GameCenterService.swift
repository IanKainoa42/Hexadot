@preconcurrency import GameKit
import Observation
import SwiftUI

@MainActor
@Observable
final class GameCenterService {
    private(set) var isAuthenticated = false
    private(set) var isMultiplayerRestricted = false
    private(set) var activeMatch: GKTurnBasedMatch?
    private(set) var statusMessage = "Sign in to Game Center to play online."
    private(set) var matches: [OnlineMatchSummary] = []
    private(set) var isLoadingMatches = false
    private(set) var matchListError: String?
    private(set) var inviteCandidates: [OnlineInviteCandidate] = []
    private(set) var isLoadingInviteCandidates = false
    private(set) var inviteCandidatesError: String?
    private(set) var friendsAccessState: OnlineFriendsAccessState = .notDetermined
    private(set) var chatMessagesByMatchID: [String: [OnlineChatMessage]] = [:]
    /// Bumped every time an authentication attempt finishes (success or failure) so the
    /// UI can react to the *result* instead of reading a stale status synchronously.
    private(set) var authResolvedToken = 0
    /// Career online wins, kept locally because GKLeaderboard.submitScore replaces the
    /// stored value rather than incrementing it — this is the running total we submit.
    private(set) var totalWins = 0

    private weak var store: GameStore?
    private let listener = TurnBasedEventListener()
    private let gameCenterPresentationDelegate = GameCenterPresentationDelegate()
    private(set) var isAuthenticating = false
    private var loadedMatches: [String: GKTurnBasedMatch] = [:]
    private var recentPlayerActivity: [String: Date] = [:]
    private var invitePlayersByID: [String: GKPlayer] = [:]
    private var friendPlayerIDs: Set<String> = []

    private static let chatDefaultsPrefix = "hexadot.online-chat."
    private static let pendingSettingsDefaultsPrefix = "hexadot.pending-online-settings."
    private static let activeNowInterval: TimeInterval = 120
    private static let totalWinsDefaultsKey = "hexadot.total-online-wins"
    private static let recordedWinMatchesDefaultsKey = "hexadot.recorded-win-match-ids"
    /// Must match the leaderboard's Leaderboard ID in App Store Connect
    /// (Features → Game Center) exactly, or submissions silently no-op.
    static let winsLeaderboardID = "com.ianrichardson.cascadehex.leaderboard.wins"

    init() {
        listener.service = self
        totalWins = UserDefaults.standard.integer(forKey: Self.totalWinsDefaultsKey)
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-preview-multiplayer-hub") {
            configurePreviewState()
        }
#endif
    }

    var canPlayOnline: Bool { isAuthenticated && !isMultiplayerRestricted }

    func attach(store: GameStore) {
        self.store = store
        store.onlineTurnCompleted = { [weak self] snapshot, didEnd in
            Task { @MainActor in
                await self?.submit(snapshot: snapshot, didEnd: didEnd)
            }
        }
    }

    func authenticate() {
        guard !ProcessInfo.processInfo.arguments.contains("-ui-testing") else {
            statusMessage = "Game Center authentication skipped for UI testing."
            authResolvedToken &+= 1
            return
        }
#if DEBUG
        // `configurePreviewState()` seeds `isAuthenticated` in init; without this the real
        // handler runs on a signed-out simulator, flips it straight back to false, and the
        // seeded matches hide behind "Game Center needed".
        guard !ProcessInfo.processInfo.arguments.contains("-preview-multiplayer-hub") else {
            authResolvedToken &+= 1
            return
        }
#endif
        guard !isAuthenticating else { return }
        isAuthenticating = true
        GKLocalPlayer.local.authenticateHandler = { [weak self] viewController, error in
            Task { @MainActor in
                guard let self else { return }
                if let viewController {
                    self.present(viewController)
                    return
                }
                self.isAuthenticating = false
                self.isAuthenticated = GKLocalPlayer.local.isAuthenticated
                self.isMultiplayerRestricted = GKLocalPlayer.local.isMultiplayerGamingRestricted
                if self.isAuthenticated {
                    GKLocalPlayer.local.register(self.listener)
                    self.statusMessage = self.isMultiplayerRestricted
                        ? "Multiplayer is restricted for this Game Center account."
                        : "Game Center ready."
                    await self.refreshMatches()
                    await self.refreshInviteCandidates()
                } else {
                    // Prefer a plain-language, actionable prompt over the raw GameKit error
                    // ("…local player has not been authenticated"), which reads as a dead end.
                    self.statusMessage = "Sign in to Game Center in the Settings app, then tap Online again."
                }
                self.authResolvedToken &+= 1
            }
        }
    }

    /// Creates an invitation-only turn-based match with the named Game Center players.
    /// A non-nil `recipients` list explicitly disables Game Center automatch, so no
    /// stranger can fill a slot. The board remains closed until every recipient accepts.
    func invitePlayers(recipientIDs: [String], settings: GameSettings) async throws {
        let uniqueIDs = Array(Set(recipientIDs))
        guard (1...3).contains(uniqueIDs.count) else {
            throw GameCenterError.invalidInvitationCount
        }
        let recipients = uniqueIDs.compactMap { invitePlayersByID[$0] }
        guard recipients.count == uniqueIDs.count else {
            throw GameCenterError.invitedPlayerUnavailable
        }

        let request = GKMatchRequest()
        request.recipients = recipients
        request.minPlayers = recipients.count + 1
        request.maxPlayers = recipients.count + 1
        request.defaultNumberOfPlayers = recipients.count + 1
        request.inviteMessage = "Join my private Hexadot game."

        let match = try await findMatch(request: request)
        savePendingSettings(settings, for: match.matchID)
        loadedMatches[match.matchID] = match

        if isWaitingForPlayers(match) {
            let names = recipients.map(\.displayName)
            statusMessage = names.count == 1
                ? "Invitation sent to \(names[0]). The board will wait for them."
                : "Invitations sent. The board will wait for everyone."
            await refreshMatches()
        } else {
            await open(match)
        }
    }

    func refreshInviteCandidates(requestFriendsAccess: Bool = false) async {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-preview-multiplayer-hub") { return }
#endif
        guard canPlayOnline else {
            inviteCandidates = []
            return
        }

        isLoadingInviteCandidates = true
        inviteCandidatesError = nil
        defer { isLoadingInviteCandidates = false }

        var recentPlayers: [GKPlayer] = []
        var friendPlayers: [GKPlayer] = []
        var firstError: (any Error)?

        do {
            recentPlayers = try await loadRecentPlayers()
        } catch {
            firstError = error
        }

        do {
            let status = try await loadFriendsAuthorizationStatus()
            friendsAccessState = onlineFriendsAccessState(status)
            if status == .authorized || requestFriendsAccess {
                friendPlayers = try await loadFriends()
                friendsAccessState = .authorized
            }
        } catch {
            firstError = firstError ?? error
            if requestFriendsAccess {
                friendsAccessState = (try? await loadFriendsAuthorizationStatus())
                    .map(onlineFriendsAccessState) ?? friendsAccessState
            }
        }

        friendPlayerIDs = Set(friendPlayers.map(\.gamePlayerID))
        invitePlayersByID = [:]
        for player in recentPlayers + friendPlayers {
            invitePlayersByID[player.gamePlayerID] = player
        }
        rebuildInviteCandidates()

        if inviteCandidates.isEmpty, let firstError {
            inviteCandidatesError = firstError.localizedDescription
        }
    }

    /// Opens Apple's authoritative Game Center dashboard, where the player can manage
    /// friends and see their Game Center activity.
    func showFriendsAndActivity() {
        guard canPlayOnline else {
            statusMessage = "Sign in to Game Center to view friends and activity."
            return
        }
        GKAccessPoint.shared.trigger(state: .dashboard) {}
    }

    /// Opens Apple's leaderboard UI to the career-wins board.
    func showLeaderboard() {
        guard canPlayOnline else {
            statusMessage = "Sign in to Game Center to view the leaderboard."
            return
        }
        let viewController = GKGameCenterViewController(
            leaderboardID: Self.winsLeaderboardID,
            playerScope: .global,
            timeScope: .allTime
        )
        viewController.gameCenterDelegate = gameCenterPresentationDelegate
        present(viewController)
    }

    func open(_ match: GKTurnBasedMatch) async {
        // Game Center includes placeholder participants while matchmaking is still in
        // progress. Those are not players and must never become board colors. Keep the
        // request in My Games until every requested participant is a real Game Center
        // player; then the board's player count is the actual completed roster.
        if isWaitingForPlayers(match) {
            activeMatch = nil
            statusMessage = "Waiting for invited players. The board will open when everyone accepts."
            await refreshMatches()
            return
        }

        activeMatch = match
        statusMessage = "Loading match…"
        do {
            let data = try await loadData(for: match)
            let localSeat = localParticipantIndex(in: match)
            guard localSeat >= 0 else { throw GameCenterError.localParticipantMissing }
            let seatNames = participantNames(in: match)

            if let data, !data.isEmpty {
                let snapshot = try JSONDecoder().decode(OnlineMatchSnapshot.self, from: data)
                guard snapshot.version == OnlineMatchSnapshot.currentVersion else {
                    throw GameCenterError.incompatibleMatch
                }
                store?.applyOnline(snapshot: snapshot, localSeat: localSeat, seatNames: seatNames)
                if snapshot.isGameOver, snapshot.winner == localSeat {
                    await recordOnlineWinIfNeeded(matchID: match.matchID)
                }
            } else {
                guard isLocalPlayersTurn(in: match) else {
                    activeMatch = nil
                    statusMessage = "Everyone joined. Waiting for the host to start the board."
                    await refreshMatches()
                    return
                }
                if let pendingSettings = pendingSettings(for: match.matchID) {
                    store?.settings = pendingSettings
                }
                let players = max(2, min(4, match.participants.count))
                let currentSeat = currentParticipantIndex(in: match) ?? 0
                store?.startOnlineMatch(
                    players: players,
                    localSeat: localSeat,
                    currentPlayer: currentSeat,
                    seatNames: seatNames
                )
                if isLocalPlayersTurn(in: match), let snapshot = store?.onlineSnapshot() {
                    try await match.saveCurrentTurn(withMatch: try encode(snapshot))
                    removePendingSettings(for: match.matchID)
                }
            }
            updateStatus(for: match, localSeat: localSeat)
            noteRecentActivity(in: match)
            await refreshMatches()
        } catch {
            statusMessage = error.localizedDescription
            store?.onlineSubmissionDidFinish(message: error.localizedDescription)
        }
    }

    func leaveMatch() {
        activeMatch = nil
        statusMessage = "Game Center ready."
        store?.leaveOnlineMatch()
    }

    func open(matchID: String) async {
        do {
            let match = try await match(for: matchID)
            await open(match)
        } catch {
            statusMessage = error.localizedDescription
            matchListError = error.localizedDescription
        }
    }

    func refreshMatches() async {
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-preview-multiplayer-hub") { return }
#endif
        guard canPlayOnline else {
            matches = []
            return
        }
        isLoadingMatches = true
        matchListError = nil
        defer { isLoadingMatches = false }
        do {
            let loaded = try await loadMatches()
            loadedMatches = Dictionary(uniqueKeysWithValues: loaded.map { ($0.matchID, $0) })
            matches = loaded.compactMap(makeSummary).sorted(by: matchSort)
            rebuildInviteCandidates()
        } catch {
            matchListError = error.localizedDescription
        }
    }

    func summary(for matchID: String) -> OnlineMatchSummary? {
        matches.first { $0.id == matchID }
    }

    func chatMessages(for matchID: String) -> [OnlineChatMessage] {
        if let cached = chatMessagesByMatchID[matchID] { return cached }
        let key = Self.chatDefaultsPrefix + matchID
        guard let data = UserDefaults.standard.data(forKey: key),
              let messages = try? JSONDecoder().decode([OnlineChatMessage].self, from: data) else {
            return []
        }
        return messages
    }

    func sendChatMessage(_ text: String, in matchID: String) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let match = try await match(for: matchID)
        let localID = GKLocalPlayer.local.gamePlayerID
        let message = OnlineChatMessage(
            id: UUID(),
            matchID: matchID,
            senderID: localID,
            senderName: GKLocalPlayer.local.displayName,
            body: String(trimmed.prefix(500)),
            sentAt: Date()
        )
        appendChatMessage(message)

        let recipients = match.participants.filter {
            $0.player?.gamePlayerID != localID && $0.status != .done && $0.status != .declined
        }
        guard !recipients.isEmpty else { return }
        let payload = OnlineExchangePayload(kind: .chat, message: message)
        let data = try JSONEncoder().encode(payload)
        try await sendExchange(data: data, to: recipients, in: match)
    }

    func resign(matchID: String) async throws {
        let match = try await match(for: matchID)
        let data = try await loadData(for: match) ?? Data()
        let localID = GKLocalPlayer.local.gamePlayerID
        if match.currentParticipant?.player?.gamePlayerID == localID {
            try await resolveCompletedExchanges(in: match, matchData: data)
            let next = match.participants.filter {
                $0.player?.gamePlayerID != localID && $0.status != .done && $0.status != .declined
            }
            try await quitInTurn(match, nextParticipants: next, matchData: data)
        } else {
            try await quitOutOfTurn(match)
        }
        if activeMatch?.matchID == matchID { leaveMatch() }
        await refreshMatches()
    }

    func remove(matchID: String) async throws {
        let match = try await match(for: matchID)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            match.remove { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: ()) }
            }
        }
        loadedMatches[matchID] = nil
        matches.removeAll { $0.id == matchID }
        removePendingSettings(for: matchID)
        chatMessagesByMatchID[matchID] = nil
        UserDefaults.standard.removeObject(forKey: Self.chatDefaultsPrefix + matchID)
    }

    func report(error: any Error) {
        statusMessage = error.localizedDescription
    }

    private func submit(snapshot: OnlineMatchSnapshot, didEnd: Bool) async {
        guard let match = activeMatch else {
            store?.onlineSubmissionDidFinish(message: "The Game Center match is no longer available.")
            return
        }
        do {
            let data = try encode(snapshot)
            try await resolveCompletedExchanges(in: match, matchData: data)
            if didEnd {
                for (index, participant) in match.participants.enumerated() {
                    participant.matchOutcome = index == snapshot.winner ? .won : .lost
                }
                try await match.endMatchInTurn(withMatch: data)
                statusMessage = "Match complete."
                if snapshot.winner == localParticipantIndex(in: match) {
                    await recordOnlineWinIfNeeded(matchID: match.matchID)
                }
            } else {
                let nextParticipants = orderedParticipants(in: match, startingAt: snapshot.currentPlayer)
                try await match.endTurn(
                    withNextParticipants: nextParticipants,
                    turnTimeout: GKTurnTimeoutDefault,
                    match: data
                )
                statusMessage = "Turn sent. Waiting for the next player."
            }
            store?.onlineSubmissionDidFinish(message: statusMessage)
            await refreshMatches()
        } catch {
            statusMessage = error.localizedDescription
            store?.onlineSubmissionDidFinish(message: error.localizedDescription)
        }
    }

    /// Credits a career win exactly once per match, whether this device discovers it by
    /// ending the match itself or by reopening a match an opponent just finished.
    private func recordOnlineWinIfNeeded(matchID: String) async {
        var recorded = Set(UserDefaults.standard.stringArray(forKey: Self.recordedWinMatchesDefaultsKey) ?? [])
        guard recorded.insert(matchID).inserted else { return }
        UserDefaults.standard.set(Array(recorded), forKey: Self.recordedWinMatchesDefaultsKey)
        totalWins += 1
        UserDefaults.standard.set(totalWins, forKey: Self.totalWinsDefaultsKey)
        // Best effort: totalWins is already persisted locally, so a failed submission here
        // still gets reconciled the next time any win is recorded and resubmits the total.
        try? await GKLeaderboard.submitScore(
            totalWins,
            context: 0,
            player: GKLocalPlayer.local,
            leaderboardIDs: [Self.winsLeaderboardID]
        )
    }

    private func orderedParticipants(in match: GKTurnBasedMatch, startingAt index: Int) -> [GKTurnBasedParticipant] {
        guard !match.participants.isEmpty else { return [] }
        return (0..<match.participants.count).map {
            match.participants[(index + $0) % match.participants.count]
        }.filter { $0.status != .done && $0.status != .declined }
    }

    private func localParticipantIndex(in match: GKTurnBasedMatch) -> Int {
        match.participants.firstIndex {
            $0.player?.gamePlayerID == GKLocalPlayer.local.gamePlayerID
        } ?? -1
    }

    private func currentParticipantIndex(in match: GKTurnBasedMatch) -> Int? {
        guard let current = match.currentParticipant else { return nil }
        return match.participants.firstIndex { $0 === current }
    }

    private func isLocalPlayersTurn(in match: GKTurnBasedMatch) -> Bool {
        match.currentParticipant?.player?.gamePlayerID == GKLocalPlayer.local.gamePlayerID
    }

    private func isWaitingForPlayers(_ match: GKTurnBasedMatch) -> Bool {
        guard match.status != .ended else { return false }
        return match.status == .matching || match.participants.contains {
            $0.status == .matching || $0.status == .invited || $0.player == nil
        }
    }

    private func updateStatus(for match: GKTurnBasedMatch, localSeat: Int) {
        if match.status == .ended {
            statusMessage = "Match complete."
        } else if isLocalPlayersTurn(in: match) {
            statusMessage = "Your turn."
        } else if let name = match.currentParticipant?.player?.displayName {
            statusMessage = "Waiting for \(name)."
        } else {
            statusMessage = "Waiting for another player."
        }
    }

    private func participantNames(in match: GKTurnBasedMatch) -> [String?] {
        let localID = GKLocalPlayer.local.gamePlayerID
        return match.participants.map { participant in
            if participant.player?.gamePlayerID == localID {
                return GKLocalPlayer.local.displayName
            }
            if let name = participant.player?.displayName, !name.isEmpty {
                return name
            }
            if participant.status == .matching || participant.status == .invited { return nil }
            return "Game Center player"
        }
    }

    private func loadData(for match: GKTurnBasedMatch) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            match.loadMatchData { data, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: data) }
            }
        }
    }

    private func loadMatches() async throws -> [GKTurnBasedMatch] {
        let box: UncheckedSendableBox<[GKTurnBasedMatch]> = try await withCheckedThrowingContinuation { continuation in
            GKTurnBasedMatch.loadMatches { matches, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: UncheckedSendableBox(value: matches ?? [])) }
            }
        }
        return box.value
    }

    private func findMatch(request: GKMatchRequest) async throws -> GKTurnBasedMatch {
        let box: UncheckedSendableBox<GKTurnBasedMatch> = try await withCheckedThrowingContinuation { continuation in
            GKTurnBasedMatch.find(for: request) { match, error in
                if let error { continuation.resume(throwing: error) }
                else if let match { continuation.resume(returning: UncheckedSendableBox(value: match)) }
                else { continuation.resume(throwing: GameCenterError.matchNotFound) }
            }
        }
        return box.value
    }

    private func loadRecentPlayers() async throws -> [GKPlayer] {
        let box: UncheckedSendableBox<[GKPlayer]> = try await withCheckedThrowingContinuation { continuation in
            GKLocalPlayer.local.loadRecentPlayers { players, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: UncheckedSendableBox(value: players ?? [])) }
            }
        }
        return box.value
    }

    private func loadFriendsAuthorizationStatus() async throws -> GKFriendsAuthorizationStatus {
        try await withCheckedThrowingContinuation { continuation in
            GKLocalPlayer.local.loadFriendsAuthorizationStatus { status, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: status) }
            }
        }
    }

    private func loadFriends() async throws -> [GKPlayer] {
        let box: UncheckedSendableBox<[GKPlayer]> = try await withCheckedThrowingContinuation { continuation in
            GKLocalPlayer.local.loadFriends { players, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: UncheckedSendableBox(value: players ?? [])) }
            }
        }
        return box.value
    }

    private func onlineFriendsAccessState(_ status: GKFriendsAuthorizationStatus) -> OnlineFriendsAccessState {
        switch status {
        case .notDetermined: .notDetermined
        case .authorized: .authorized
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .restricted
        }
    }

    private func rebuildInviteCandidates() {
        let now = Date()
        inviteCandidates = invitePlayersByID.values.map { player in
            let id = player.gamePlayerID
            let sharedParticipants = loadedMatches.values.flatMap { match in
                match.participants.filter { $0.player?.gamePlayerID == id }
            }
            let lastActive = ([recentPlayerActivity[id]] + sharedParticipants.map(\.lastTurnDate))
                .compactMap { $0 }
                .max()
            let hasActiveGame = loadedMatches.values.contains { match in
                guard match.status != .ended else { return false }
                return match.participants.contains {
                    $0.player?.gamePlayerID == id && $0.status != .done && $0.status != .declined
                }
            }
            return OnlineInviteCandidate(
                id: id,
                name: player.displayName,
                source: friendPlayerIDs.contains(id) ? .friend : .recentPlayer,
                lastActive: lastActive,
                isActiveNow: lastActive.map { now.timeIntervalSince($0) < Self.activeNowInterval } ?? false,
                hasActiveGameWithYou: hasActiveGame
            )
        }
        .sorted { lhs, rhs in
            if lhs.isActiveNow != rhs.isActiveNow { return lhs.isActiveNow }
            if lhs.hasActiveGameWithYou != rhs.hasActiveGameWithYou { return lhs.hasActiveGameWithYou }
            if lhs.source != rhs.source { return lhs.source == .friend }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func savePendingSettings(_ settings: GameSettings, for matchID: String) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: Self.pendingSettingsDefaultsPrefix + matchID)
    }

    /// The rules this invite was created with. Stored only on the device that sent the
    /// invite — which is the device that sits on the waiting screen — so a nil here means
    /// "we're the guest, we don't know yet" rather than "no rules".
    func invitedSettings(for matchID: String) -> GameSettings? {
        pendingSettings(for: matchID)
    }

    private func pendingSettings(for matchID: String) -> GameSettings? {
        guard let data = UserDefaults.standard.data(
            forKey: Self.pendingSettingsDefaultsPrefix + matchID
        ) else { return nil }
        return try? JSONDecoder().decode(GameSettings.self, from: data)
    }

    private func removePendingSettings(for matchID: String) {
        UserDefaults.standard.removeObject(forKey: Self.pendingSettingsDefaultsPrefix + matchID)
    }

    private func match(for id: String) async throws -> GKTurnBasedMatch {
        if let match = loadedMatches[id] { return match }
        let box: UncheckedSendableBox<GKTurnBasedMatch> = try await withCheckedThrowingContinuation { continuation in
            GKTurnBasedMatch.load(withID: id) { match, error in
                if let error { continuation.resume(throwing: error) }
                else if let match { continuation.resume(returning: UncheckedSendableBox(value: match)) }
                else { continuation.resume(throwing: GameCenterError.matchNotFound) }
            }
        }
        return box.value
    }

    private func makeSummary(_ match: GKTurnBasedMatch) -> OnlineMatchSummary? {
        let id = match.matchID
        let localID = GKLocalPlayer.local.gamePlayerID
        let localParticipant = match.participants.first { $0.player?.gamePlayerID == localID }
        let opponents = match.participants.enumerated().compactMap { index, participant -> OnlineOpponentSummary? in
            guard participant.player?.gamePlayerID != localID else { return nil }
            guard participant.status != .matching, participant.player != nil else { return nil }
            let playerID = participant.player?.gamePlayerID ?? "matching-\(id)-\(index)"
            let lastActive = recentPlayerActivity[playerID] ?? participant.lastTurnDate
            let isActiveNow = lastActive.map { Date().timeIntervalSince($0) < Self.activeNowInterval } ?? false
            let name = participant.player?.displayName ?? "Opponent"
            return OnlineOpponentSummary(id: playerID, name: name, lastActive: lastActive, isActiveNow: isActiveNow)
        }
        let pendingParticipants = match.participants.filter {
            $0.status == .matching || $0.status == .invited || $0.player == nil
        }
        let pendingPlayerNames = pendingParticipants.compactMap(\.player?.displayName)

        // Seat order is participant order — that is what becomes the board colours — so walk
        // the roster as-is rather than reusing `opponents`, which has the pending players
        // filtered out precisely because they must not be treated as real seats yet.
        let seats = match.participants.enumerated().map { index, participant -> OnlineSeatSummary in
            let status: OnlineSeatSummary.Status
            let name: String
            if participant.player?.gamePlayerID == localID {
                status = .you
                name = participant.player?.displayName ?? "You"
            } else if let player = participant.player {
                status = (participant.status == .invited || participant.status == .matching)
                    ? .invited
                    : .accepted
                name = player.displayName
            } else {
                status = .open
                name = "Waiting for a player"
            }
            return OnlineSeatSummary(
                id: participant.player?.gamePlayerID ?? "seat-\(id)-\(index)",
                seat: index,
                name: name,
                status: status
            )
        }

        let phase: OnlineMatchPhase
        if match.status == .ended || localParticipant?.status == .done {
            phase = .finished
        } else if match.status == .matching || !pendingParticipants.isEmpty {
            phase = .matching
        } else if match.currentParticipant?.player?.gamePlayerID == localID {
            phase = .yourTurn
        } else {
            phase = .waiting
        }

        let result: String?
        switch localParticipant?.matchOutcome {
        case .won: result = "You won"
        case .lost: result = "You lost"
        case .tied: result = "Draw"
        case .quit: result = "Resigned"
        case .timeExpired: result = "Time expired"
        default: result = nil
        }

        return OnlineMatchSummary(
            id: id,
            opponents: opponents,
            playerCount: match.participants.count,
            phase: phase,
            currentPlayerName: match.currentParticipant?.player?.displayName,
            pendingPlayerCount: pendingParticipants.count,
            pendingPlayerNames: pendingPlayerNames,
            lastActivity: match.participants.compactMap(\.lastTurnDate).max() ?? match.creationDate,
            result: result,
            seats: seats
        )
    }

    private func matchSort(_ lhs: OnlineMatchSummary, _ rhs: OnlineMatchSummary) -> Bool {
        let rank: [OnlineMatchPhase: Int] = [.yourTurn: 0, .waiting: 1, .matching: 2, .finished: 3]
        let left = rank[lhs.phase] ?? 4
        let right = rank[rhs.phase] ?? 4
        if left != right { return left < right }
        return (lhs.lastActivity ?? .distantPast) > (rhs.lastActivity ?? .distantPast)
    }

    private func sendExchange(
        data: Data,
        to recipients: [GKTurnBasedParticipant],
        in match: GKTurnBasedMatch
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            match.sendExchange(
                to: recipients,
                data: data,
                localizableMessageKey: "New message in hexadot",
                arguments: [],
                timeout: GKExchangeTimeoutDefault
            ) { _, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: ()) }
            }
        }
    }

    private func reply(to exchange: GKTurnBasedExchange) async {
        let payload = OnlineExchangePayload(kind: .acknowledgement, message: nil)
        guard let data = try? JSONEncoder().encode(payload) else { return }
        try? await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            exchange.reply(
                withLocalizableMessageKey: "Message delivered",
                arguments: [],
                data: data
            ) { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: ()) }
            }
        }
    }

    private func appendChatMessage(_ message: OnlineChatMessage) {
        var messages = chatMessages(for: message.matchID)
        guard !messages.contains(where: { $0.id == message.id }) else { return }
        messages.append(message)
        messages.sort { $0.sentAt < $1.sentAt }
        if messages.count > 200 { messages.removeFirst(messages.count - 200) }
        chatMessagesByMatchID[message.matchID] = messages
        if let data = try? JSONEncoder().encode(messages) {
            UserDefaults.standard.set(data, forKey: Self.chatDefaultsPrefix + message.matchID)
        }
    }

    fileprivate func receive(exchange: GKTurnBasedExchange, for match: GKTurnBasedMatch) async {
        guard let data = exchange.data,
              let payload = try? JSONDecoder().decode(OnlineExchangePayload.self, from: data) else { return }
        if payload.kind == .chat, let message = payload.message {
            appendChatMessage(message)
            recentPlayerActivity[message.senderID] = Date()
            await reply(to: exchange)
            await refreshMatches()
        }
    }

    private func noteRecentActivity(in match: GKTurnBasedMatch) {
        let localID = GKLocalPlayer.local.gamePlayerID
        guard let latest = match.participants
            .filter({ $0.player?.gamePlayerID != localID })
            .compactMap({ participant -> (String, Date)? in
                guard let id = participant.player?.gamePlayerID, let date = participant.lastTurnDate else { return nil }
                return (id, date)
            })
            .max(by: { $0.1 < $1.1 }) else { return }
        recentPlayerActivity[latest.0] = latest.1
    }

    private func resolveCompletedExchanges(in match: GKTurnBasedMatch, matchData: Data) async throws {
        let exchanges = match.completedExchanges ?? []
        guard !exchanges.isEmpty else { return }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            match.saveMergedMatch(matchData, withResolvedExchanges: exchanges) { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: ()) }
            }
        }
    }

    private func quitInTurn(
        _ match: GKTurnBasedMatch,
        nextParticipants: [GKTurnBasedParticipant],
        matchData: Data
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            match.participantQuitInTurn(
                with: .quit,
                nextParticipants: nextParticipants,
                turnTimeout: GKTurnTimeoutDefault,
                match: matchData
            ) { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: ()) }
            }
        }
    }

    private func quitOutOfTurn(_ match: GKTurnBasedMatch) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            match.participantQuitOutOfTurn(with: .quit) { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: ()) }
            }
        }
    }

#if DEBUG
    private func configurePreviewState() {
        isAuthenticated = true
        statusMessage = "Game Center ready."
        // So the waiting screen's rules block has something to show — a real invite saves
        // these when it is sent.
        var invited = GameSettings()
        invited.players = 3
        invited.boardSize = .medium
        invited.terrain = .brittle
        invited.speed = .normal
        savePendingSettings(invited, for: "preview-invited")
        let now = Date()
        matches = [
            OnlineMatchSummary(
                id: "preview-your-turn",
                opponents: [OnlineOpponentSummary(id: "jamie", name: "Jamie", lastActive: now.addingTimeInterval(-28), isActiveNow: true)],
                playerCount: 2,
                phase: .yourTurn,
                currentPlayerName: GKLocalPlayer.local.displayName,
                pendingPlayerCount: 0,
                pendingPlayerNames: [],
                lastActivity: now.addingTimeInterval(-28),
                result: nil
            ),
            OnlineMatchSummary(
                id: "preview-waiting",
                opponents: [OnlineOpponentSummary(id: "morgan", name: "Morgan", lastActive: now.addingTimeInterval(-780), isActiveNow: false)],
                playerCount: 2,
                phase: .waiting,
                currentPlayerName: "Morgan",
                pendingPlayerCount: 0,
                pendingPlayerNames: [],
                lastActivity: now.addingTimeInterval(-780),
                result: nil
            ),
            OnlineMatchSummary(
                id: "preview-invited",
                opponents: [
                    OnlineOpponentSummary(id: "riley", name: "Riley", lastActive: nil, isActiveNow: false),
                    OnlineOpponentSummary(id: "drew", name: "Drew", lastActive: nil, isActiveNow: false)
                ],
                playerCount: 3,
                phase: .matching,
                currentPlayerName: nil,
                pendingPlayerCount: 2,
                pendingPlayerNames: ["Riley", "Drew"],
                lastActivity: now.addingTimeInterval(-180),
                result: nil,
                seats: [
                    OnlineSeatSummary(id: "you", seat: 0, name: "You", status: .you),
                    OnlineSeatSummary(id: "riley", seat: 1, name: "Riley", status: .invited),
                    OnlineSeatSummary(id: "drew", seat: 2, name: "Drew", status: .invited)
                ]
            ),
            OnlineMatchSummary(
                id: "preview-finished",
                opponents: [OnlineOpponentSummary(id: "sam", name: "Sam", lastActive: now.addingTimeInterval(-86_400), isActiveNow: false)],
                playerCount: 2,
                phase: .finished,
                currentPlayerName: nil,
                pendingPlayerCount: 0,
                pendingPlayerNames: [],
                lastActivity: now.addingTimeInterval(-86_400),
                result: "You won"
            )
        ]
        friendsAccessState = .authorized
        inviteCandidates = [
            OnlineInviteCandidate(
                id: "jamie",
                name: "Jamie",
                source: .friend,
                lastActive: now.addingTimeInterval(-28),
                isActiveNow: true,
                hasActiveGameWithYou: true
            ),
            OnlineInviteCandidate(
                id: "morgan",
                name: "Morgan",
                source: .friend,
                lastActive: now.addingTimeInterval(-780),
                isActiveNow: false,
                hasActiveGameWithYou: true
            ),
            OnlineInviteCandidate(
                id: "sam",
                name: "Sam",
                source: .recentPlayer,
                lastActive: now.addingTimeInterval(-86_400),
                isActiveNow: false,
                hasActiveGameWithYou: false
            )
        ]
        chatMessagesByMatchID["preview-your-turn"] = [
            OnlineChatMessage(id: UUID(), matchID: "preview-your-turn", senderID: "jamie", senderName: "Jamie", body: "Nice cascade. I almost missed that corner.", sentAt: now.addingTimeInterval(-120)),
            OnlineChatMessage(id: UUID(), matchID: "preview-your-turn", senderID: "local", senderName: "You", body: "Thanks — your turn pressure is brutal.", sentAt: now.addingTimeInterval(-75))
        ]
    }
#endif

    private func encode(_ snapshot: OnlineMatchSnapshot) throws -> Data {
        let data = try JSONEncoder().encode(snapshot)
        guard data.count <= (activeMatch?.matchDataMaximumSize ?? Int.max) else {
            throw GameCenterError.matchDataTooLarge
        }
        return data
    }

    private func present(_ viewController: UIViewController) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let root = scene.windows.first(where: \.isKeyWindow)?.rootViewController else { return }
        var presenter = root
        while let presented = presenter.presentedViewController { presenter = presented }
        presenter.present(viewController, animated: true)
    }
}

private struct UncheckedSendableBox<Value>: @unchecked Sendable {
    let value: Value
}

@MainActor
private final class TurnBasedEventListener: NSObject, GKLocalPlayerListener, @preconcurrency GKTurnBasedEventListener {
    weak var service: GameCenterService?

    func player(_ player: GKPlayer, receivedTurnEventFor match: GKTurnBasedMatch, didBecomeActive: Bool) {
        Task { [weak self] in
            guard let service = self?.service else { return }
            // `didBecomeActive` only means "this notification is why the app came to the
            // foreground" — it's false when the app was already open on this exact board
            // and the opponent's move arrives live. Without also checking activeMatch, that
            // case fell through to refreshMatches(), which updates the My Games list but
            // never calls applyOnline(), so the visible board went stale until the player
            // backed out to My Games and reopened it.
            if didBecomeActive || service.activeMatch?.matchID == match.matchID {
                await service.open(match)
            } else {
                await service.refreshMatches()
            }
        }
    }

    func player(_ player: GKPlayer, matchEnded match: GKTurnBasedMatch) {
        Task { [weak self] in await self?.service?.refreshMatches() }
    }

    func player(_ player: GKPlayer, receivedExchangeRequest exchange: GKTurnBasedExchange, for match: GKTurnBasedMatch) {
        Task { [weak self] in await self?.service?.receive(exchange: exchange, for: match) }
    }

    func player(
        _ player: GKPlayer,
        receivedExchangeReplies replies: [GKTurnBasedExchangeReply],
        forCompletedExchange exchange: GKTurnBasedExchange,
        for match: GKTurnBasedMatch
    ) {
        Task { [weak self] in await self?.service?.refreshMatches() }
    }
}

@MainActor
private final class GameCenterPresentationDelegate: NSObject, @preconcurrency GKGameCenterControllerDelegate {
    func gameCenterViewControllerDidFinish(_ gameCenterViewController: GKGameCenterViewController) {
        gameCenterViewController.dismiss(animated: true)
    }
}

private enum GameCenterError: LocalizedError {
    case localParticipantMissing
    case incompatibleMatch
    case matchDataTooLarge
    case matchNotFound
    case invalidInvitationCount
    case invitedPlayerUnavailable

    var errorDescription: String? {
        switch self {
        case .localParticipantMissing: "Your Game Center seat could not be found."
        case .incompatibleMatch: "This match was created by an incompatible version of hexadot."
        case .matchDataTooLarge: "The match state is too large to send through Game Center."
        case .matchNotFound: "This Game Center match is no longer available."
        case .invalidInvitationCount: "Choose between one and three people to invite."
        case .invitedPlayerUnavailable:
            "One of those players is no longer available. Refresh the player list and try again."
        }
    }
}
