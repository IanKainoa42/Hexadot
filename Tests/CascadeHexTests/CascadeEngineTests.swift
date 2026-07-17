import XCTest
@testable import CascadeHex

final class CascadeEngineTests: XCTestCase {
    func testHexBoardSizesMatchWebGame() {
        XCTAssertEqual(CascadeEngine.coordinates(radius: 2).count, 19)
        XCTAssertEqual(CascadeEngine.coordinates(radius: 3).count, 37)
        XCTAssertEqual(CascadeEngine.coordinates(radius: 4).count, 61)
    }

    func testCriticalMassUsesOnlyOpenNeighbors() throws {
        let coordinates = CascadeEngine.coordinates(radius: 2)
        let adjacency = CascadeEngine.adjacency(for: coordinates)
        var cells = Array(repeating: CascadeCell.empty, count: coordinates.count)
        let center = try XCTUnwrap(coordinates.firstIndex(of: AxialCoordinate(q: 0, r: 0)))
        XCTAssertEqual(CascadeEngine.criticalMass(cells: cells, adjacency: adjacency, index: center), 6)
        cells[adjacency[center][0]].isVoid = true
        XCTAssertEqual(CascadeEngine.criticalMass(cells: cells, adjacency: adjacency, index: center), 5)
    }

    func testClashSmallerForceChipsDefender() throws {
        let setup = try lineSetup()
        var cells = setup.cells
        cells[setup.source] = CascadeCell(owner: 0, count: 3)
        cells[setup.target] = CascadeCell(owner: 1, count: 2)

        CascadeEngine.applyWave(cells: &cells, adjacency: setup.adjacency, crackLimit: 99, captureMode: .clash, exploding: [setup.source])

        XCTAssertEqual(cells[setup.target].owner, 1)
        XCTAssertEqual(cells[setup.target].count, 1)
    }

    func testClashEqualForceAnnihilates() throws {
        let setup = try lineSetup()
        var cells = setup.cells
        cells[setup.source] = CascadeCell(owner: 0, count: 3)
        cells[setup.target] = CascadeCell(owner: 1, count: 1)

        CascadeEngine.applyWave(cells: &cells, adjacency: setup.adjacency, crackLimit: 99, captureMode: .clash, exploding: [setup.source])

        XCTAssertNil(cells[setup.target].owner)
        XCTAssertEqual(cells[setup.target].count, 0)
    }

    func testClashCombinedWaveOverpowersDefender() throws {
        let coordinates = CascadeEngine.coordinates(radius: 1)
        let adjacency = CascadeEngine.adjacency(for: coordinates)
        var cells = Array(repeating: CascadeCell.empty, count: coordinates.count)
        let target = try XCTUnwrap(coordinates.firstIndex(of: AxialCoordinate(q: 0, r: 0)))
        let sources = try [AxialCoordinate(q: -1, r: 0), AxialCoordinate(q: 0, r: -1)].map {
            try XCTUnwrap(coordinates.firstIndex(of: $0))
        }
        for source in sources { cells[source] = CascadeCell(owner: 0, count: adjacency[source].count) }
        cells[target] = CascadeCell(owner: 1, count: 1)

        CascadeEngine.applyWave(cells: &cells, adjacency: adjacency, crackLimit: 99, captureMode: .clash, exploding: sources)

        XCTAssertEqual(cells[target].owner, 0)
        XCTAssertEqual(cells[target].count, 1)
    }

    func testInstantCaptureAbsorbsDefender() throws {
        let setup = try lineSetup()
        var cells = setup.cells
        cells[setup.source] = CascadeCell(owner: 0, count: 3)
        cells[setup.target] = CascadeCell(owner: 1, count: 4)

        CascadeEngine.applyWave(cells: &cells, adjacency: setup.adjacency, crackLimit: 99, captureMode: .instant, exploding: [setup.source])

        XCTAssertEqual(cells[setup.target].owner, 0)
        XCTAssertEqual(cells[setup.target].count, 5)
    }

    func testFrozenHexAbsorbsWithoutChangingOwner() throws {
        let setup = try lineSetup()
        var cells = setup.cells
        cells[setup.source] = CascadeCell(owner: 0, count: 3)
        cells[setup.target] = CascadeCell(owner: 1, count: 2, frozenTurns: 2)

        CascadeEngine.applyWave(cells: &cells, adjacency: setup.adjacency, crackLimit: 99, captureMode: .instant, exploding: [setup.source])

        XCTAssertEqual(cells[setup.target].owner, 1)
        XCTAssertEqual(cells[setup.target].count, 3)
    }

    func testWallBlocksIncomingOrbs() throws {
        let setup = try lineSetup()
        var cells = setup.cells
        cells[setup.source] = CascadeCell(owner: 0, count: 3)
        cells[setup.target] = CascadeCell(owner: nil, wallTurns: 2)

        CascadeEngine.applyWave(cells: &cells, adjacency: setup.adjacency, crackLimit: 99, captureMode: .instant, exploding: [setup.source])

        XCTAssertNil(cells[setup.target].owner)
        XCTAssertEqual(cells[setup.target].count, 0)
    }

    func testBurstCollapsesAtCrackLimit() throws {
        let setup = try lineSetup()
        var cells = setup.cells
        cells[setup.source] = CascadeCell(owner: 0, count: 3, cracks: 1)

        let collapses = CascadeEngine.applyWave(cells: &cells, adjacency: setup.adjacency, crackLimit: 2, captureMode: .clash, exploding: [setup.source])

        XCTAssertEqual(collapses, 1)
        XCTAssertTrue(cells[setup.source].isVoid)
    }

    @MainActor
    func testSelfEliminatingFinalCollapseAwardsOtherPlayer() async throws {
        var settings = GameSettings()
        settings.players = 2
        settings.boardSize = .small
        settings.terrain = .brittle
        settings.speed = .fast
        settings.aiSeats = [false, false, false, false]

        let store = GameStore()
        store.newGame(settings: settings)
        store.cells = Array(repeating: CascadeCell(owner: nil, isVoid: true), count: store.cells.count)

        let cyanIsland = try XCTUnwrap(store.coordinates.firstIndex(of: AxialCoordinate(q: -2, r: 0)))
        let roseIsland = try XCTUnwrap(store.coordinates.firstIndex(of: AxialCoordinate(q: 2, r: 0)))
        store.cells[cyanIsland] = CascadeCell(owner: 0, count: 1, cracks: 1)
        store.cells[roseIsland] = CascadeCell(owner: 1, count: 1, cracks: 1)
        store.everOwned = [true, true]
        store.hasMoved = [true, true]
        store.currentPlayer = 0
        store.isOnlineGame = true
        store.onlineLocalSeat = 0
        var terminalSnapshot: OnlineMatchSnapshot?
        store.onlineTurnCompleted = { snapshot, didEnd in
            if didEnd { terminalSnapshot = snapshot }
        }

        store.tapCell(cyanIsland)
        for _ in 0..<40 where !store.isGameOver {
            try await Task.sleep(for: .milliseconds(50))
        }

        XCTAssertTrue(store.isGameOver)
        XCTAssertEqual(terminalSnapshot?.cells.filter { $0.count > 0 }.count, 0)
        XCTAssertEqual(store.winner, 1)
    }

    private func lineSetup() throws -> (cells: [CascadeCell], adjacency: [[Int]], source: Int, target: Int) {
        let coordinates = CascadeEngine.coordinates(radius: 1)
        let adjacency = CascadeEngine.adjacency(for: coordinates)
        let source = try XCTUnwrap(coordinates.firstIndex(of: AxialCoordinate(q: -1, r: 0)))
        let target = try XCTUnwrap(coordinates.firstIndex(of: AxialCoordinate(q: 0, r: 0)))
        return (Array(repeating: .empty, count: coordinates.count), adjacency, source, target)
    }
}
