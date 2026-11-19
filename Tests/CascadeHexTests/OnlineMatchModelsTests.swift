import Foundation
import XCTest
@testable import CascadeHex

final class OnlineMatchModelsTests: XCTestCase {
    func testChatExchangePayloadRoundTrips() throws {
        let message = OnlineChatMessage(
            id: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!,
            matchID: "match-1",
            senderID: "player-1",
            senderName: "Jamie",
            body: "Nice cascade",
            sentAt: Date(timeIntervalSince1970: 1_750_000_000)
        )
        let payload = OnlineExchangePayload(kind: .chat, message: message)

        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(OnlineExchangePayload.self, from: data)

        XCTAssertEqual(decoded, payload)
    }

    func testMatchSummaryMakesMultiplayerOpponentTitleAndWaitingStatus() {
        let summary = OnlineMatchSummary(
            id: "match-2",
            opponents: [
                OnlineOpponentSummary(id: "a", name: "Jamie", lastActive: nil, isActiveNow: false),
                OnlineOpponentSummary(id: "b", name: "Morgan", lastActive: nil, isActiveNow: false),
                OnlineOpponentSummary(id: "c", name: "Sam", lastActive: nil, isActiveNow: false)
            ],
            playerCount: 4,
            phase: .waiting,
            currentPlayerName: "Morgan",
            pendingPlayerCount: 0,
            pendingPlayerNames: [],
            lastActivity: nil,
            result: nil
        )

        XCTAssertEqual(summary.title, "Jamie, Morgan +1")
        XCTAssertEqual(summary.statusText, "Waiting for Morgan's move")
    }

    func testFinishedMatchUsesResultAsStatus() {
        let summary = OnlineMatchSummary(
            id: "match-3",
            opponents: [],
            playerCount: 2,
            phase: .finished,
            currentPlayerName: nil,
            pendingPlayerCount: 0,
            pendingPlayerNames: [],
            lastActivity: nil,
            result: "You won"
        )

        XCTAssertEqual(summary.statusText, "You won")
    }

    func testPendingInvitationStatusNamesThePersonWhoMustAccept() {
        let summary = OnlineMatchSummary(
            id: "match-4",
            opponents: [
                OnlineOpponentSummary(id: "a", name: "Jamie", lastActive: nil, isActiveNow: false)
            ],
            playerCount: 2,
            phase: .matching,
            currentPlayerName: nil,
            pendingPlayerCount: 1,
            pendingPlayerNames: ["Jamie"],
            lastActivity: nil,
            result: nil
        )

        XCTAssertEqual(summary.title, "Jamie")
        XCTAssertEqual(summary.statusText, "Invite sent to Jamie")
    }

    func testInviteCandidateNeverClaimsGeneralOnlinePresence() {
        let candidate = OnlineInviteCandidate(
            id: "player",
            name: "Morgan",
            source: .friend,
            lastActive: nil,
            isActiveNow: false,
            hasActiveGameWithYou: false
        )

        XCTAssertEqual(candidate.activityText, "Game Center friend")
    }

    func testInviteCandidateShowsVerifiedSharedGameActivity() {
        let candidate = OnlineInviteCandidate(
            id: "player",
            name: "Jamie",
            source: .friend,
            lastActive: Date(),
            isActiveNow: true,
            hasActiveGameWithYou: true
        )

        XCTAssertEqual(candidate.activityText, "Active in your game now")
    }
}
