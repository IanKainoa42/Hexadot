import XCTest
@testable import CascadeHex

/// Turn Memory has to hide the board, not just the scoreboard.
///
/// The setting originally masked only `displayedScore`, so every opponent count
/// stayed readable as pips, as fill opacity, and as the near-critical glow —
/// you could just look at the board instead of remembering it. These pin the
/// board-level masking that closes those leaks.
@MainActor
final class TurnMemoryTests: XCTestCase {
    private func store(turnMemory: TurnMemory) -> GameStore {
        let store = GameStore()
        var settings = GameSettings()
        settings.players = 2
        settings.aiSeats = [false, false]
        settings.turnMemory = turnMemory
        store.newGame(settings: settings)
        return store
    }

    /// Give player 0 and player 1 one occupied cell each, and return their indices.
    private func seed(_ store: GameStore) -> (own: Int, opponent: Int) {
        store.cells[0] = CascadeCell(owner: 0, count: 2)
        store.cells[1] = CascadeCell(owner: 1, count: 3)
        return (own: 0, opponent: 1)
    }

    func testOpponentCountIsHiddenWhileTurnMemoryIsOn() {
        let store = store(turnMemory: .fiveSeconds)
        let cells = seed(store)
        store.currentPlayer = 0

        XCTAssertTrue(store.isCountHidden(cells.opponent),
                      "an opponent's count must not be readable off the board")
    }

    func testOwnCountStaysVisible() {
        let store = store(turnMemory: .fiveSeconds)
        let cells = seed(store)
        store.currentPlayer = 0

        XCTAssertFalse(store.isCountHidden(cells.own),
                       "you can always see your own cells")
    }

    func testNothingIsHiddenWhenTurnMemoryIsOff() {
        let store = store(turnMemory: .off)
        let cells = seed(store)
        store.currentPlayer = 0

        XCTAssertFalse(store.isCountHidden(cells.opponent))
        XCTAssertFalse(store.isCountHidden(cells.own))
    }

    func testEverythingIsRevealedOnceTheGameIsOver() {
        let store = store(turnMemory: .fiveSeconds)
        let cells = seed(store)
        store.currentPlayer = 0
        store.isGameOver = true

        XCTAssertFalse(store.isCountHidden(cells.opponent),
                       "the final board has to be readable, and the replay loops on it")
    }

    func testEmptyAndVoidCellsAreNeverHidden() {
        let store = store(turnMemory: .fiveSeconds)
        store.cells[0] = .empty
        store.cells[1] = CascadeCell(owner: nil, count: 0, isVoid: true)
        store.currentPlayer = 0

        XCTAssertFalse(store.isCountHidden(0), "an empty cell has no count to hide")
        XCTAssertFalse(store.isCountHidden(1), "a void has no count to hide")
    }

    /// The masking follows whose turn it is, matching how `displayedScore` already
    /// behaves — during the opponent's turn your own cells are the hidden ones.
    func testHidingFollowsTheCurrentPlayer() {
        let store = store(turnMemory: .fiveSeconds)
        let cells = seed(store)
        store.currentPlayer = 1

        XCTAssertTrue(store.isCountHidden(cells.own))
        XCTAssertFalse(store.isCountHidden(cells.opponent))
    }
}
