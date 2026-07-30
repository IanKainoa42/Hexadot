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
    private(set) var chatMessagesByMatchID: [String: [OnlineChatMessage]] = [:]
    /// Bumped every time an authentication attempt finishes (success or failure) so the
    /// UI can react to the *result* instead of reading a stale status synchronously.
    private(set) var authResolvedToken = 0

    private weak var store: GameStore?
    private let listener = TurnBasedEventListener()
    private let matchmakerDelegate = TurnBasedMatchmakerDelegate()
    private(set) var isAuthenticating = false
    private var loadedMatches: [String: GKTurnBasedMatch] = [:]
    private var recentPlayerActivity: [String: Date] = [:]

    private static let chatDefaultsPrefix = "hexadot.online-chat."
    private static let activeNowInterval: TimeInterval = 120

    init() {
        listener.service = self
        matchmakerDelegate.service = self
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
                } else {
                    // Prefer a plain-language, actionable prompt over the raw GameKit error
                    // ("…local player has not been authenticated"), which reads as a dead end.
                    self.statusMessage = "Sign in to Game Center in the Settings app, then tap Online again."
                }
                self.authResolvedToken &+= 1
            }
        }
    }

    /// Presents Apple's matchmaker **modally**. `GKTurnBasedMatchmakerViewController` serves its
    /// content from an out-of-process GameKit UI service and only attaches that content when it is
    /// presented, not when it is embedded as a child view controller — wrapping it in a
    /// `UIViewControllerRepresentable` inside a SwiftUI `.sheet` renders an empty container.
    ///
    /// `players` is applied as both the minimum and the maximum. The request used to ask
    /// for 2...4 with no way for the player to say which they wanted, so every match could
    /// fill to four and a one-on-one game was unreachable. An exact count may take longer
    /// to auto-match — it cannot settle for fewer — but it gives the seat count the player
    /// actually chose.
    func presentMatchmaker(players: Int = 2) {
        let seats = min(max(players, 2), 4)
        let request = GKMatchRequest()
        request.minPlayers = seats
        request.maxPlayers = seats
        let controller = GKTurnBasedMatchmakerViewController(matchRequest: request)
        controller.turnBasedMatchmakerDelegate = matchmakerDelegate
        // My Games is now the single place to resume, chat, resign, and remove games.
        // Keep Apple's sheet focused on finding the exact new match the player requested.
        controller.showExistingMatches = false
        present(controller)
    }

    fileprivate func dismissMatchmaker(_ controller: GKTurnBasedMatchmakerViewController) {
        controller.dismiss(animated: true)
    }

    func open(_ match: GKTurnBasedMatch) async {
        // Game Center includes placeholder participants while matchmaking is still in
        // progress. Those are not players and must never become board colors. Keep the
        // request in My Games until every requested participant is a real Game Center
        // player; then the board's player count is the actual completed roster.
        if isWaitingForPlayers(match) {
            activeMatch = nil
            statusMessage = "Finding players. The board will open when everyone joins."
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
            } else {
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
            $0.status == .matching || $0.player == nil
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
            if participant.status == .matching { return nil }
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

        let phase: OnlineMatchPhase
        if match.status == .ended || localParticipant?.status == .done {
            phase = .finished
        } else if match.status == .matching || match.participants.contains(where: { $0.status == .matching }) {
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
            lastActivity: match.participants.compactMap(\.lastTurnDate).max() ?? match.creationDate,
            result: result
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
        let now = Date()
        matches = [
            OnlineMatchSummary(
                id: "preview-your-turn",
                opponents: [OnlineOpponentSummary(id: "jamie", name: "Jamie", lastActive: now.addingTimeInterval(-28), isActiveNow: true)],
                playerCount: 2,
                phase: .yourTurn,
                currentPlayerName: GKLocalPlayer.local.displayName,
                lastActivity: now.addingTimeInterval(-28),
                result: nil
            ),
            OnlineMatchSummary(
                id: "preview-waiting",
                opponents: [OnlineOpponentSummary(id: "morgan", name: "Morgan", lastActive: now.addingTimeInterval(-780), isActiveNow: false)],
                playerCount: 2,
                phase: .waiting,
                currentPlayerName: "Morgan",
                lastActivity: now.addingTimeInterval(-780),
                result: nil
            ),
            OnlineMatchSummary(
                id: "preview-finished",
                opponents: [OnlineOpponentSummary(id: "sam", name: "Sam", lastActive: now.addingTimeInterval(-86_400), isActiveNow: false)],
                playerCount: 2,
                phase: .finished,
                currentPlayerName: nil,
                lastActivity: now.addingTimeInterval(-86_400),
                result: "You won"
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
            if didBecomeActive { await service.open(match) }
            else { await service.refreshMatches() }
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

private enum GameCenterError: LocalizedError {
    case localParticipantMissing
    case incompatibleMatch
    case matchDataTooLarge
    case matchNotFound

    var errorDescription: String? {
        switch self {
        case .localParticipantMissing: "Your Game Center seat could not be found."
        case .incompatibleMatch: "This match was created by an incompatible version of hexadot."
        case .matchDataTooLarge: "The match state is too large to send through Game Center."
        case .matchNotFound: "This Game Center match is no longer available."
        }
    }
}

/// Retained by `GameCenterService` — `GKTurnBasedMatchmakerViewController` holds its delegate
/// weakly, and with the matchmaker presented directly there is no SwiftUI coordinator to own it.
@MainActor
private final class TurnBasedMatchmakerDelegate: NSObject, @preconcurrency GKTurnBasedMatchmakerViewControllerDelegate {
    weak var service: GameCenterService?

    func turnBasedMatchmakerViewControllerWasCancelled(_ viewController: GKTurnBasedMatchmakerViewController) {
        service?.dismissMatchmaker(viewController)
    }

    func turnBasedMatchmakerViewController(
        _ viewController: GKTurnBasedMatchmakerViewController,
        didFailWithError error: any Error
    ) {
        service?.report(error: error)
        service?.dismissMatchmaker(viewController)
    }

    func turnBasedMatchmakerViewController(
        _ viewController: GKTurnBasedMatchmakerViewController,
        didFind match: GKTurnBasedMatch
    ) {
        service?.dismissMatchmaker(viewController)
        Task { [weak service] in await service?.open(match) }
    }
}
