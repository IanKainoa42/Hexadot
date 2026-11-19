import XCTest
@testable import CascadeHex

/// Online matches used to inherit whatever settings the device last played locally,
/// with no way to choose a seat count — the match request always asked for 2...4, so a
/// one-on-one game was unreachable. These pin what the host now controls and what stays
/// personal to each player.
@MainActor
final class OnlineSettingsTests: XCTestCase {
    private func snapshotStore() -> GameStore {
        let store = GameStore()
        var settings = GameSettings()
        settings.players = 2
        settings.aiSeats = [false, false]
        store.newGame(settings: settings)
        return store
    }

    /// Board and terrain are the rules of the match: they must come off the wire.
    func testMatchRulesComeFromTheSnapshot() throws {
        let host = snapshotStore()
        var hostSettings = GameSettings()
        hostSettings.players = 2
        hostSettings.aiSeats = [false, false]
        hostSettings.boardSize = BoardSize.allCases.last!
        hostSettings.terrain = TerrainMode.allCases.last!
        host.newGame(settings: hostSettings)
        let snapshot = try XCTUnwrap(host.onlineSnapshot())

        let joiner = snapshotStore()
        joiner.settings.boardSize = BoardSize.allCases.first!
        joiner.settings.terrain = TerrainMode.allCases.first!
        joiner.applyOnline(snapshot: snapshot, localSeat: 1)

        XCTAssertEqual(joiner.settings.boardSize, hostSettings.boardSize)
        XCTAssertEqual(joiner.settings.terrain, hostSettings.terrain)
    }

    /// Cascade speed and hints ride in the same Codable struct but are personal pace
    /// preferences. Adopting them would let whoever moved first decide how fast everyone
    /// else's board animates.
    func testPersonalPreferencesSurviveAnIncomingSnapshot() throws {
        let host = snapshotStore()
        host.settings.speed = .fast
        host.settings.hintsEnabled = true
        let snapshot = try XCTUnwrap(host.onlineSnapshot())

        let joiner = snapshotStore()
        joiner.settings.speed = .calm
        joiner.settings.hintsEnabled = false
        joiner.applyOnline(snapshot: snapshot, localSeat: 1)

        XCTAssertEqual(joiner.settings.speed, .calm, "the host must not dictate local pace")
        XCTAssertFalse(joiner.settings.hintsEnabled, "hints are a personal aid")
    }

    /// `applyOnline` takes speed and hints from the store's own settings, so leaving one
    /// match must not reset them: the next match opened in the same session reads them.
    func testPersonalPreferencesSurviveLeavingAnOnlineMatch() throws {
        let host = snapshotStore()
        let snapshot = try XCTUnwrap(host.onlineSnapshot())

        let player = snapshotStore()
        player.settings.speed = .fast
        player.settings.hintsEnabled = true
        player.applyOnline(snapshot: snapshot, localSeat: 1)
        player.leaveOnlineMatch()
        XCTAssertFalse(player.isOnlineGame)

        player.applyOnline(snapshot: snapshot, localSeat: 1)

        XCTAssertEqual(player.settings.speed, .fast)
        XCTAssertTrue(player.settings.hintsEnabled, "hints must still be on for the second match")
    }

    /// Online turns can be hours apart, so a countdown that skips your turn is nonsense.
    func testTurnMemoryIsAlwaysOffOnline() {
        let store = snapshotStore()
        store.settings.turnMemory = .eightSeconds

        store.startOnlineMatch(players: 2, localSeat: 0, currentPlayer: 0)

        XCTAssertEqual(store.settings.turnMemory, .off)
    }

    func testOnlineMatchSeatsAreAllHuman() {
        let store = snapshotStore()
        store.settings.aiSeats = [false, true, true, true]

        store.startOnlineMatch(players: 3, localSeat: 0, currentPlayer: 0)

        XCTAssertEqual(store.settings.players, 3)
        XCTAssertEqual(store.aiSeats, [false, false, false],
                       "every online seat is a remote human")
    }

    func testOnlineBoardRosterContainsOnlyNamedGameCenterPlayers() {
        let store = snapshotStore()

        store.startOnlineMatch(
            players: 4,
            localSeat: 0,
            currentPlayer: 1,
            seatNames: ["Ian", "Jamie", "Morgan", "Sam"]
        )

        XCTAssertEqual(store.playerDisplayName(0), "Ian")
        XCTAssertEqual(store.playerDisplayName(1), "Jamie")
        XCTAssertEqual(store.playerDisplayName(2), "Morgan")
        XCTAssertEqual(store.playerDisplayName(3), "Sam")
        XCTAssertFalse((0..<4).contains(where: store.isOpenOnlineSeat))
        XCTAssertEqual(store.status, "Waiting for Jamie.")
    }
}
