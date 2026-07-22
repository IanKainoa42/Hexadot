#if DEBUG
import Foundation

/// Deterministic board states for App Store screenshot capture.
///
/// The App Store shots need dramatic, repeatable boards. Playing to them through
/// the UI is impossible: `bestSeedMove(randomized:)` jitters its score, so the
/// board after N scripted taps differs every run, and the victory overlay needs a
/// full elimination that takes dozens of unpredictable turns.
///
/// So we replay the real engine headlessly with a seeded PRNG and hand the
/// resulting board straight to `GameStore.applyScreenshotSeed`. Same input, same
/// pixels, forever. Debug-only — never ships.
enum ScreenshotScenario: String, CaseIterable {
    /// A primed board one tap from a huge chain. The test taps the hint hex and
    /// shoots mid-cascade, with orb flights in the air.
    case cascade
    /// Game over: victory overlay glowing over the finished board.
    case victory
    /// The instant after a large chain — status line reads "N-burst chain".
    case bigChain = "big-chain"
    /// Rose has all but wiped Cyan off the board — Cyan holds 2 orbs to Rose's
    /// 164 — but Cyan has one primed hex that detonates a 119-burst chain and
    /// flips 56 of 61 hexes, a total-reversal comeback. For the App Store
    /// preview video: tap the hinted hex and record the swing live.
    case comeback
    /// Frozen (❄) and walled (▦) hexes on the board, charges partly spent.
    case momentum
    /// Brittle terrain played long enough that the board is full of voids.
    case brittle
    /// Four colors on the large board.
    case fourPlayer = "four-player"
}

struct ScreenshotSeed {
    var settings: GameSettings
    var cells: [CascadeCell]
    var currentPlayer: Int
    var moveCharges: [[MomentumMove: Int]]
    var hasMoved: [Bool]
    var everOwned: [Bool]
    var alive: [Bool]
    var isGameOver = false
    var winner: Int?
    var status: String
    var selectedMove = MomentumMove.seed
}

enum ScreenshotSeedBuilder {
    static func build(_ scenario: ScreenshotScenario) -> ScreenshotSeed {
        switch scenario {
        case .cascade: cascadeSeed()
        case .victory: victorySeed()
        case .bigChain: bigChainSeed()
        case .comeback: comebackSeed()
        case .momentum: momentumSeed()
        case .brittle: brittleSeed()
        case .fourPlayer: fourPlayerSeed()
        }
    }

    // MARK: - Scenarios

    private static func cascadeSeed() -> ScreenshotSeed {
        var settings = fullBoardSettings()
        settings.speed = .calm          // 300ms waves — a mid-cascade frame is catchable
        settings.hintsEnabled = true    // gold dashed ring marks the hex to tap
        // Verified: stops at turn 160 with a 28-burst chain waiting, 54 hexes
        // occupied, 19 of them one orb from bursting, and the score dead even 80–80.
        var sim = ScenarioSim(settings: settings, seed: 0x3_7603_2AF9)
        sim.run(maxTurns: 400) { $0.current == 0 && $0.bestChain(for: 0) >= 20 }
        return sim.seed(status: "Cyan to move.")
    }

    private static func victorySeed() -> ScreenshotSeed {
        // Stable terrain never collapses a hex, so the winner ends on a full board
        // rather than the crater that `normal` leaves after a war of attrition.
        // Verified: Cyan wins on turn 165 holding 54 hexes, zero voids.
        var sim = ScenarioSim(settings: fullBoardSettings(), seed: 0xA1B2)
        sim.run(maxTurns: 2_000) { $0.isOver }
        var seed = sim.seed(status: sim.lastStatus)
        seed.isGameOver = sim.isOver    // never claim a win the sim did not actually reach
        seed.winner = sim.survivor
        return seed
    }

    private static func bigChainSeed() -> ScreenshotSeed {
        // Verified: Cyan lands a 29-burst chain on turn 155 and comes out 147–8 ahead.
        var sim = ScenarioSim(settings: fullBoardSettings(), seed: 0x9EF8_79A7)
        sim.run(maxTurns: 400) { (18...50).contains($0.lastChain) }
        return sim.seed(status: sim.lastStatus)
    }

    private static func comebackSeed() -> ScreenshotSeed {
        var settings = fullBoardSettings()
        settings.speed = .calm          // 300ms waves — the whole reversal is watchable
        settings.hintsEnabled = true    // gold dashed ring marks the comeback hex
        // Verified: stops at turn 166 with Cyan down to 2 orbs against Rose's 164 —
        // practically eliminated — and a 119-burst chain waiting that flips 56 of the
        // board's 61 hexes, ending 167-0 in Cyan's favor. Found by scanning ~1500
        // seeds for "current player down at least 2x and holds a chain >= 14"; this
        // was the most extreme reversal in that batch.
        var sim = ScenarioSim(settings: settings, seed: 1150 &* 0x9E3779B97F4A7C15)
        sim.run(maxTurns: 220) { s in
            s.current == 0 && s.bestChain(for: 0) >= 14 && s.orbs(of: 1) >= s.orbs(of: 0) * 2 && s.orbs(of: 1) >= 18
        }
        return sim.seed(status: "Cyan to move.")
    }

    private static func momentumSeed() -> ScreenshotSeed {
        var sim = ScenarioSim(settings: fullBoardSettings(), seed: 0xB005_7ED)
        sim.run(maxTurns: 200) { $0.turnsPlayed >= 60 && $0.current == 0 }

        // Freeze the fattest enemy hex and wall an empty hex beside it, so the
        // board actually shows ❄ and ▦ rather than just the charge badges.
        if let frozen = sim.cells.indices
            .filter({ sim.cells[$0].count > 0 && sim.cells[$0].owner == 1 })
            .max(by: { sim.cells[$0].count < sim.cells[$1].count }) {
            sim.cells[frozen].frozenTurns = sim.settings.players * 3
            if let wall = sim.adjacency[frozen].first(where: { sim.cells[$0].count == 0 && !sim.cells[$0].isVoid }) {
                sim.cells[wall].wallTurns = sim.settings.players * 3
            }
        }

        var seed = sim.seed(status: "Cyan froze a hex.")
        // Spent charges read as a real mid-game economy, not a fresh board.
        seed.moveCharges[0][.dampen] = 2
        seed.moveCharges[0][.catalyst] = 1
        seed.moveCharges[0][.bulwark] = 1
        seed.moveCharges[1][.siphon] = 2
        seed.selectedMove = .catalyst   // surfaces the "BUILD — supercharge…" line
        return seed
    }

    private static func brittleSeed() -> ScreenshotSeed {
        var settings = baseSettings()
        settings.terrain = .brittle     // crackLimit 2 — hexes collapse fast
        var sim = ScenarioSim(settings: settings, seed: 0xB811_71E)
        // Stop at the first sign of real erosion. Waiting for a bigger chain on top
        // overshoots badly — collapses land in bursts (one 33-chain takes 21 hexes
        // at once), which leaves a crater rather than a board with holes in it.
        // Verified: 9 voids, 50 hexes still occupied, 20 of them near-critical.
        sim.run(maxTurns: 400) { $0.voidCount >= 9 }
        return sim.seed(status: sim.lastStatus)
    }

    private static func fourPlayerSeed() -> ScreenshotSeed {
        var settings = baseSettings()
        settings.players = 4
        settings.aiSeats = [false, true, true, true]
        var sim = ScenarioSim(settings: settings, seed: 0xF0_4C0104)
        // Deep enough to be dense, but stop while all four colors still hold ground.
        sim.run(maxTurns: 400) { $0.turnsPlayed >= 80 && $0.livingColors == 4 && $0.current == 0 }
        return sim.seed(status: "Cyan to move.")
    }

    /// The shipped defaults — used where the board should look like a normal match.
    private static func baseSettings() -> GameSettings {
        GameSettings(
            players: 2,
            boardSize: .large,
            captureMode: .clash,
            terrain: .normal,
            speed: .normal,
            hintsEnabled: false,
            turnMemory: .off,
            aiSeats: [false, true, false, false]
        )
    }

    /// Stable terrain + instant capture. Both ship as options, and together they
    /// keep every hex on the board: `stable` never collapses a cracked hex, and
    /// `instant` resolves games in ~160 turns instead of ~470, so the board stays
    /// dense instead of grinding down to a handful of survivors.
    private static func fullBoardSettings() -> GameSettings {
        var settings = baseSettings()
        settings.terrain = .stable
        settings.captureMode = .instant
        return settings
    }
}

// MARK: - Headless simulation

/// Plays the real `CascadeEngine` with the same greedy heuristic as the in-game
/// AI, but with a seeded PRNG in place of `Double.random` so runs are identical.
private struct ScenarioSim {
    var settings: GameSettings
    let adjacency: [[Int]]
    var cells: [CascadeCell]
    var current = 0
    var everOwned: [Bool]
    var hasMoved: [Bool]
    var alive: [Bool]
    var turnsPlayed = 0
    var lastChain = 0
    var lastStatus = "Cyan to move."
    private var rngState: UInt64

    init(settings: GameSettings, seed: UInt64) {
        self.settings = settings
        let coordinates = CascadeEngine.coordinates(radius: settings.boardSize.radius)
        adjacency = CascadeEngine.adjacency(for: coordinates)
        cells = Array(repeating: .empty, count: coordinates.count)
        everOwned = Array(repeating: false, count: settings.players)
        hasMoved = Array(repeating: false, count: settings.players)
        alive = Array(repeating: true, count: settings.players)
        rngState = seed
    }

    // MARK: Derived state

    var isOver: Bool {
        let established = (0..<settings.players).filter { everOwned[$0] }
        let withOrbs = (0..<settings.players).filter { orbs(of: $0) > 0 }
        return established.count >= 2 && withOrbs.count <= 1
    }

    var survivor: Int? { (0..<settings.players).first { orbs(of: $0) > 0 } }
    var voidCount: Int { cells.count { $0.isVoid } }
    var livingColors: Int { (0..<settings.players).count { orbs(of: $0) > 0 } }

    func orbs(of player: Int) -> Int {
        cells.reduce(0) { $0 + ($1.owner == player && $1.count > 0 ? $1.count : 0) }
    }

    /// Largest chain `player` could set off with a single seed right now.
    func bestChain(for player: Int) -> Int {
        cells.indices.reduce(0) { best, index in
            guard isLegalSeed(index, for: player) else { return best }
            return max(best, resolvePreview(index, player: player).chain)
        }
    }

    // MARK: Driving

    /// Plays greedy turns until `stop` is satisfied or `maxTurns` is exhausted.
    mutating func run(maxTurns: Int, until stop: (ScenarioSim) -> Bool) {
        for _ in 0..<maxTurns {
            if stop(self) { return }
            guard !isOver, let move = bestMove(for: current) else { return }
            play(move)
        }
    }

    private mutating func play(_ index: Int) {
        let mover = current
        cells[index].count += 1
        cells[index].owner = mover
        hasMoved[mover] = true
        turnsPlayed += 1

        let result = CascadeEngine.resolve(
            cells: &cells,
            adjacency: adjacency,
            crackLimit: settings.terrain.crackLimit,
            captureMode: settings.captureMode
        )
        lastChain = result.chain
        if result.chain > 0 {
            let collapsed = result.collapses > 0 ? " · \(result.collapses) collapsed" : ""
            lastStatus = "\(PlayerTheme.all[mover].name) triggered a \(result.chain)-burst chain\(collapsed)."
        } else {
            lastStatus = "\(PlayerTheme.all[mover].name) placed an orb."
        }

        for player in 0..<settings.players where orbs(of: player) > 0 { everOwned[player] = true }
        for player in 0..<settings.players where everOwned[player] && orbs(of: player) == 0 { alive[player] = false }
        guard !isOver else { return }
        advanceTurn()
    }

    private mutating func advanceTurn() {
        for index in cells.indices {
            if cells[index].frozenTurns > 0 { cells[index].frozenTurns -= 1 }
            if cells[index].wallTurns > 0 {
                cells[index].wallTurns -= 1
                if cells[index].wallTurns == 0 {
                    cells[index].owner = nil
                    cells[index].count = 0
                }
            }
        }
        var checked = 0
        repeat {
            current = (current + 1) % settings.players
            checked += 1
            if !(hasMoved[current] && orbs(of: current) == 0) { break }
        } while checked < settings.players * 2
    }

    // MARK: Heuristic — mirrors GameStore.bestSeedMove

    private mutating func bestMove(for player: Int) -> Int? {
        var bestIndex: Int?
        var bestScore = -Double.infinity
        for index in cells.indices {
            guard isLegalSeed(index, for: player) else { continue }
            var simulation = cells
            simulation[index].count += 1
            simulation[index].owner = player
            _ = CascadeEngine.resolve(
                cells: &simulation,
                adjacency: adjacency,
                crackLimit: settings.terrain.crackLimit,
                captureMode: settings.captureMode
            )
            var mine = 0
            var others = 0
            var enemyCells = 0
            for cell in simulation where cell.count > 0 {
                if cell.owner == player {
                    mine += cell.count
                } else {
                    others += cell.count
                    enemyCells += 1
                }
            }
            var score = Double((mine - others) * 2) - Double(enemyCells) * 0.5 + jitter()
            if others == 0 { score += 1_000 }
            if score > bestScore {
                bestScore = score
                bestIndex = index
            }
        }
        return bestIndex
    }

    private func isLegalSeed(_ index: Int, for player: Int) -> Bool {
        let cell = cells[index]
        return !cell.isVoid && cell.wallTurns == 0 && (cell.owner == nil || cell.owner == player)
    }

    private func resolvePreview(_ index: Int, player: Int) -> WaveResult {
        var simulation = cells
        simulation[index].count += 1
        simulation[index].owner = player
        return CascadeEngine.resolve(
            cells: &simulation,
            adjacency: adjacency,
            crackLimit: settings.terrain.crackLimit,
            captureMode: settings.captureMode
        )
    }

    /// Seeded stand-in for the AI's `Double.random(in: 0..<0.8)`.
    private mutating func jitter() -> Double {
        rngState = rngState &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double((rngState >> 33) % 800) / 1000
    }

    // MARK: Output

    func seed(status: String) -> ScreenshotSeed {
        let charges = (0..<settings.players).map { _ in
            Dictionary(uniqueKeysWithValues: MomentumMove.allCases.compactMap { move in
                move.initialCharges.map { (move, $0) }
            })
        }
        return ScreenshotSeed(
            settings: settings,
            cells: cells,
            currentPlayer: current,
            moveCharges: charges,
            hasMoved: hasMoved,
            everOwned: everOwned,
            alive: alive,
            status: status
        )
    }
}
#endif
