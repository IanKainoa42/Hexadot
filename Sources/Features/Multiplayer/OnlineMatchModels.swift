import Foundation

enum OnlineFriendsAccessState: Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
    case restricted
}

enum OnlineInviteCandidateSource: Equatable, Sendable {
    case friend
    case recentPlayer
}

struct OnlineInviteCandidate: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let source: OnlineInviteCandidateSource
    let lastActive: Date?
    let isActiveNow: Bool
    let hasActiveGameWithYou: Bool

    var activityText: String {
        if isActiveNow { return "Active in your game now" }
        if hasActiveGameWithYou { return "Already in a game with you" }
        if let lastActive {
            return "Played with you \(lastActive.formatted(.relative(presentation: .named)))"
        }
        return source == .friend ? "Game Center friend" : "Recent player"
    }
}

enum OnlineMatchPhase: String, Codable, Sendable {
    case yourTurn
    case waiting
    case matching
    case finished
}

struct OnlineOpponentSummary: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let lastActive: Date?
    let isActiveNow: Bool
}

struct OnlineMatchSummary: Identifiable, Equatable, Sendable {
    let id: String
    let opponents: [OnlineOpponentSummary]
    let playerCount: Int
    let phase: OnlineMatchPhase
    let currentPlayerName: String?
    let pendingPlayerCount: Int
    let pendingPlayerNames: [String]
    let lastActivity: Date?
    let result: String?

    var title: String {
        let names = opponents.map(\.name)
        guard !names.isEmpty else { return "Finding opponents…" }
        if names.count == 1 { return names[0] }
        if names.count == 2 { return names.joined(separator: " & ") }
        return "\(names[0]), \(names[1]) +\(names.count - 2)"
    }

    var statusText: String {
        switch phase {
        case .yourTurn: "Your move"
        case .waiting: currentPlayerName.map { "Waiting for \($0)" } ?? "Waiting for opponent"
        case .matching:
            if pendingPlayerCount == 1, let name = pendingPlayerNames.first {
                "Waiting for \(name) to accept"
            } else if pendingPlayerCount == 1 {
                "Waiting for 1 invited player"
            } else {
                "Waiting for \(pendingPlayerCount) invited players"
            }
        case .finished: result ?? "Game finished"
        }
    }
}

struct OnlineChatMessage: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let matchID: String
    let senderID: String
    let senderName: String
    let body: String
    let sentAt: Date
}

struct OnlineExchangePayload: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case chat
        case acknowledgement
    }

    let kind: Kind
    let message: OnlineChatMessage?
}
