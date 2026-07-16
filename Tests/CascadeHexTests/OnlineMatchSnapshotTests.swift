import XCTest
@testable import CascadeHex

@MainActor
final class OnlineMatchSnapshotTests: XCTestCase {
    func testSnapshotRoundTripsGameCenterState() throws {
        let sender = GameStore()
        sender.startOnlineMatch(players: 4, localSeat: 0, currentPlayer: 2)
        sender.cells[0] = CascadeCell(owner: 2, count: 3, cracks: 1)

        let data = try JSONEncoder().encode(sender.onlineSnapshot())
        let snapshot = try JSONDecoder().decode(OnlineMatchSnapshot.self, from: data)
        let receiver = GameStore()
        receiver.applyOnline(snapshot: snapshot, localSeat: 1)

        XCTAssertEqual(receiver.settings.players, 4)
        XCTAssertEqual(receiver.currentPlayer, 2)
        XCTAssertEqual(receiver.cells[0], sender.cells[0])
        XCTAssertEqual(receiver.onlineLocalSeat, 1)
        XCTAssertTrue(receiver.isOnlineGame)
        XCTAssertFalse(receiver.canCurrentDeviceAct)
    }
}
