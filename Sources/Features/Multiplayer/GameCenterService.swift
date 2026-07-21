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
    /// Bumped every time an authentication attempt finishes (success or failure) so the
    /// UI can react to the *result* instead of reading a stale status synchronously.
    private(set) var authResolvedToken = 0

    private weak var store: GameStore?
    private let listener = TurnBasedEventListener()
    private let matchmakerDelegate = TurnBasedMatchmakerDelegate()
    private(set) var isAuthenticating = false

    init() {
        listener.service = self
        matchmakerDelegate.service = self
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
        controller.showExistingMatches = true
        present(controller)
    }

    fileprivate func dismissMatchmaker(_ controller: GKTurnBasedMatchmakerViewController) {
        controller.dismiss(animated: true)
    }

    func open(_ match: GKTurnBasedMatch) async {
        activeMatch = match
        statusMessage = "Loading match…"
        do {
            let data = try await loadData(for: match)
            let localSeat = localParticipantIndex(in: match)
            guard localSeat >= 0 else { throw GameCenterError.localParticipantMissing }

            if let data, !data.isEmpty {
                let snapshot = try JSONDecoder().decode(OnlineMatchSnapshot.self, from: data)
                guard snapshot.version == OnlineMatchSnapshot.currentVersion else {
                    throw GameCenterError.incompatibleMatch
                }
                store?.applyOnline(snapshot: snapshot, localSeat: localSeat)
            } else {
                let players = max(2, min(4, match.participants.count))
                let currentSeat = currentParticipantIndex(in: match) ?? 0
                store?.startOnlineMatch(players: players, localSeat: localSeat, currentPlayer: currentSeat)
                if isLocalPlayersTurn(in: match), let snapshot = store?.onlineSnapshot() {
                    try await match.saveCurrentTurn(withMatch: try encode(snapshot))
                }
            }
            updateStatus(for: match, localSeat: localSeat)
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

    private func updateStatus(for match: GKTurnBasedMatch, localSeat: Int) {
        if match.status == .ended {
            statusMessage = "Match complete."
        } else if isLocalPlayersTurn(in: match) {
            statusMessage = "Your turn as \(PlayerTheme.all[localSeat].name)."
        } else {
            statusMessage = "Waiting for another player."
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

@MainActor
private final class TurnBasedEventListener: NSObject, GKLocalPlayerListener, @preconcurrency GKTurnBasedEventListener {
    weak var service: GameCenterService?

    func player(_ player: GKPlayer, receivedTurnEventFor match: GKTurnBasedMatch, didBecomeActive: Bool) {
        Task { [weak self] in await self?.service?.open(match) }
    }
}

private enum GameCenterError: LocalizedError {
    case localParticipantMissing
    case incompatibleMatch
    case matchDataTooLarge

    var errorDescription: String? {
        switch self {
        case .localParticipantMissing: "Your Game Center seat could not be found."
        case .incompatibleMatch: "This match was created by an incompatible version of hexadot."
        case .matchDataTooLarge: "The match state is too large to send through Game Center."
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
