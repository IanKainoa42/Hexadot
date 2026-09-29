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

/// One board seat, in the order Game Center holds its participants — which is the order
/// they become player colours. `opponents` deliberately drops anyone still matching, and
/// `pendingPlayerNames` drops anonymous auto-match placeholders entirely, so neither can
/// answer "who hasn't accepted yet". This can.
struct OnlineSeatSummary: Identifiable, Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case you
        case accepted
        /// Invited, hasn't answered. Game Center only tells us on a refresh, so this can
        /// lag reality by up to one poll.
        case invited
        /// An unfilled auto-match slot — nobody has been named for it yet.
        case open

        var label: String {
            switch self {
            case .you: "You"
            case .accepted: "Joined"
            case .invited: "Invite Pending"
            case .open: "Open Seat"
            }
        }

        var hasAnswered: Bool { self == .you || self == .accepted }
    }

    let id: String
    let seat: Int
    let name: String
    let status: Status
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
    let seats: [OnlineSeatSummary]

    /// `seats` defaults to empty so the existing call sites — the debug previews and the
    /// model tests — keep compiling; only the real `makeSummary` populates it.
    init(
        id: String,
        opponents: [OnlineOpponentSummary],
        playerCount: Int,
        phase: OnlineMatchPhase,
        currentPlayerName: String?,
        pendingPlayerCount: Int,
        pendingPlayerNames: [String],
        lastActivity: Date?,
        result: String?,
        seats: [OnlineSeatSummary] = []
    ) {
        self.id = id
        self.opponents = opponents
        self.playerCount = playerCount
        self.phase = phase
        self.currentPlayerName = currentPlayerName
        self.pendingPlayerCount = pendingPlayerCount
        self.pendingPlayerNames = pendingPlayerNames
        self.lastActivity = lastActivity
        self.result = result
        self.seats = seats
    }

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
        case .waiting: currentPlayerName.map { "Waiting for \($0)'s move" } ?? "Waiting for opponent's move"
        case .matching:
            if pendingPlayerCount == 1, let name = pendingPlayerNames.first {
                "Invite sent to \(name)"
            } else if pendingPlayerCount == 1 {
                "Invite sent — waiting for reply"
            } else {
                "Invites sent to \(pendingPlayerCount) players"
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
