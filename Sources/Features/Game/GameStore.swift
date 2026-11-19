import Observation
import SwiftUI

struct OrbFlight: Identifiable, Equatable {
    let id = UUID()
    let source: Int
    let destination: Int
    let owner: Int
    let targetFraction: Double
    let startedAt: Date
    let duration: Double
}

enum CellFeedback: Equatable {
    case captured
    case blocked
    case absorbed
    case invalid
}

@MainActor
@Observable
final class GameStore {
    var settings = GameSettings()
    var cells: [CascadeCell] = []
    var coordinates: [AxialCoordinate] = []
    var adjacency: [[Int]] = []
    var currentPlayer = 0
    var selectedMove = MomentumMove.seed
    var moveCharges: [[MomentumMove: Int]] = []
    var aiSeats: [Bool] = []
    var hasMoved: [Bool] = []
    var everOwned: [Bool] = []
    var alive: [Bool] = []
    var isBusy = false
    var isGameOver = false
    var winner: Int?
    var status = ""
    var exploding: Set<Int> = []
    var flights: [OrbFlight] = []
    var feedback: [Int: CellFeedback] = [:]
    var timerProgress = 1.0
    var hintIndex: Int?
    var hintReason: String?
    var hapticTrigger = 0
    var isOnlineGame = false
    var onlineLocalSeat: Int?
    /// Game Center participants in the same order as the board's player seats.
    /// A nil entry is an unfilled matchmaking seat, not an anonymous player.
    var onlineSeatNames: [String?] = []
    var isOnlineSubmitting = false
    var onlineTurnCompleted: ((OnlineMatchSnapshot, Bool) -> Void)?

    private var generation = 0
    private var actionTask: Task<Void, Never>?
    private var aiTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    /// Staggered per-cell burst hits for the wave currently detonating.
    private var burstTask: Task<Void, Never>?
    private var replayTask: Task<Void, Never>?
    private var lastSeed: [CascadeCell]?
    private var lastMover: Int?
    private var lastMoveIndex: Int?
    private var lastAction = MomentumMove.seed.actionLabel

    init() {
        newGame()
    }

    var currentTheme: PlayerTheme { PlayerTheme.all[currentPlayer] }

    func playerDisplayName(_ player: Int) -> String {
        guard isOnlineGame else { return PlayerTheme.all[player].name }
        guard onlineSeatNames.indices.contains(player) else { return "Game Center player" }
        return onlineSeatNames[player] ?? "Online player"
    }

    func isOpenOnlineSeat(_ player: Int) -> Bool {
        isOnlineGame && onlineSeatNames.indices.contains(player) && onlineSeatNames[player] == nil
    }

    var canCurrentDeviceAct: Bool {
        guard !isBusy, !isGameOver, !isOnlineSubmitting, !isCurrentPlayerAI else { return false }
        return !isOnlineGame || onlineLocalSeat == currentPlayer
    }

    func newGame(settings newSettings: GameSettings? = nil) {
        actionTask?.cancel()
        burstTask?.cancel()
        aiTask?.cancel()
        timerTask?.cancel()
        replayTask?.cancel()
        isOnlineGame = false
        onlineLocalSeat = nil
        onlineSeatNames = []
        isOnlineSubmitting = false
        if let newSettings { settings = newSettings }
        generation += 1
        coordinates = CascadeEngine.coordinates(radius: settings.boardSize.radius)
        adjacency = CascadeEngine.adjacency(for: coordinates)
        cells = Array(repeating: .empty, count: coordinates.count)
        currentPlayer = 0
        selectedMove = .seed
        moveCharges = (0..<settings.players).map { _ in
            Dictionary(uniqueKeysWithValues: MomentumMove.allCases.compactMap { move in
                move.initialCharges.map { (move, $0) }
            })
        }
        aiSeats = Array(settings.aiSeats.prefix(settings.players))
        while aiSeats.count < settings.players { aiSeats.append(false) }
        hasMoved = Array(repeating: false, count: settings.players)
        everOwned = Array(repeating: false, count: settings.players)
        alive = Array(repeating: true, count: settings.players)
        isBusy = false
        isGameOver = false
        winner = nil
        exploding = []
        flights = []
        feedback = [:]
        timerProgress = 1
        lastSeed = nil
        lastMover = nil
        lastMoveIndex = nil
        lastAction = MomentumMove.seed.actionLabel
        status = aiSeats[0] ? "Cyan AI is thinking…" : "Cyan to move."
        refreshHint()
        beginTurnAutomation()
    }

    func updateLiveSettings(_ newSettings: GameSettings) {
        let playerCountChanged = settings.players != newSettings.players || settings.boardSize != newSettings.boardSize || settings.terrain != newSettings.terrain
        settings = newSettings
        if playerCountChanged {
            newGame(settings: newSettings)
            return
        }
        aiSeats = Array(newSettings.aiSeats.prefix(newSettings.players))
        refreshHint()
        beginTurnAutomation()
    }

    func selectMove(_ move: MomentumMove) {
        guard canCurrentDeviceAct, charge(for: move) != 0 else { return }
        selectedMove = move
    }

    func tapCell(_ index: Int) {
        guard cells.indices.contains(index), canCurrentDeviceAct else { return }
        // Every touch ticks, before any rule is evaluated — a tap that turns out to be
        // illegal still happened, and silence there reads as a dropped input rather than
        // a refusal. The pentatonic tone a committed move rings layers on top of this.
        SoundManager.shared.play(.click)
        let move = selectedMove
        let me = currentPlayer
        let cell = cells[index]

        if cell.isVoid || cell.wallTurns > 0 {
            reject(index, message: "That hex is blocked.")
            return
        }

        switch move {
        case .seed:
            guard cell.owner == nil || cell.owner == me else {
                reject(index, message: "Seed only empty or \(currentTheme.name) hexes.")
                return
            }
            perform(move: move, at: index) { cells in
                cells[index].count += 1
                cells[index].owner = me
            }
        case .catalyst:
            guard (cell.owner == nil || cell.owner == me), (charge(for: move) ?? 0) > 0 else {
                reject(index, message: "Catalyst needs your hex and an available charge.")
                return
            }
            guard enemyPresent(for: me) else {
                reject(index, message: "Catalyst needs an enemy on the board to burst into.")
                return
            }
            spend(move)
            perform(move: move, at: index) { cells in
                let mass = CascadeEngine.criticalMass(cells: cells, adjacency: self.adjacency, index: index)
                cells[index].owner = me
                cells[index].count = max(cells[index].count + 1, mass)
                cells[index].frozenTurns = 0
            }
        case .dampen:
            guard cell.count > 0, (charge(for: move) ?? 0) > 0 else {
                reject(index, message: "Dampen needs a loaded hex and an available charge.")
                return
            }
            spend(move)
            perform(move: move, at: index) { cells in
                cells[index].frozenTurns = self.settings.players * 3
            }
        case .siphon:
            guard cell.count > 0, (charge(for: move) ?? 0) > 0 else {
                reject(index, message: "Siphon needs a loaded hex and an available charge.")
                return
            }
            spend(move)
            perform(move: move, at: index) { cells in
                cells[index].count -= 1
                if cells[index].count <= 0 {
                    cells[index].count = 0
                    cells[index].owner = nil
                }
            }
        case .bulwark:
            guard cell.count == 0, (charge(for: move) ?? 0) > 0 else {
                reject(index, message: "Bulwark needs an empty hex and an available charge.")
                return
            }
            spend(move)
            perform(move: move, at: index) { cells in
                cells[index].wallTurns = self.settings.players * 3
                cells[index].owner = nil
                cells[index].count = 0
            }
        }
    }

    func charge(for move: MomentumMove) -> Int? {
        guard move != .seed else { return nil }
        return moveCharges.indices.contains(currentPlayer) ? moveCharges[currentPlayer][move, default: 0] : 0
    }

    func ownsCount(_ player: Int) -> Int {
        cells.reduce(0) { total, cell in
            total + (cell.owner == player && cell.count > 0 ? cell.count : 0)
        }
    }

    func displayedScore(_ player: Int) -> String {
        if settings.turnMemory != .off, player != currentPlayer, !isGameOver { return "?" }
        return String(ownsCount(player))
    }

    /// Whether cell `index` must render with no cue at all to how many dots it holds.
    ///
    /// Turn Memory used to mask only `displayedScore`, while the board still gave the
    /// same information away three ways — the pips themselves, the fill opacity
    /// (which scales with count ÷ critical mass), and the near-critical glow. There
    /// was nothing left to remember, so the setting read as broken. Opponent cells
    /// now go flat until the turn passes or the game ends.
    func isCountHidden(_ index: Int) -> Bool {
        guard settings.turnMemory != .off, !isGameOver else { return false }
        guard cells.indices.contains(index) else { return false }
        let cell = cells[index]
        guard !cell.isVoid, let owner = cell.owner, cell.count > 0 else { return false }
        return owner != currentPlayer
    }

    func isNearCritical(_ index: Int) -> Bool {
        guard cells.indices.contains(index), cells[index].count > 0 else { return false }
        return cells[index].count == CascadeEngine.criticalMass(cells: cells, adjacency: adjacency, index: index) - 1
    }

    private var isCurrentPlayerAI: Bool {
        if isOnlineGame { return false }
        return aiSeats.indices.contains(currentPlayer) && aiSeats[currentPlayer]
    }

    private func spend(_ move: MomentumMove) {
        guard moveCharges.indices.contains(currentPlayer), let value = moveCharges[currentPlayer][move] else { return }
        moveCharges[currentPlayer][move] = max(0, value - 1)
    }

    private func reject(_ index: Int, message: String) {
        feedback[index] = .invalid
        status = message
        hapticTrigger += 1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(330))
            if feedback[index] == .invalid { feedback[index] = nil }
        }
    }

    private func perform(move: MomentumMove, at index: Int, mutation: @escaping (inout [CascadeCell]) -> Void) {
        actionTask?.cancel()
        burstTask?.cancel()
        let token = generation
        // Lock the turn before the task is queued, not inside it. The task starts one
        // main-queue hop later, and in that hop a second tap, the turn timer or a board
        // reset could still act on a turn that already had its move.
        isBusy = true
        timerTask?.cancel()
        actionTask = Task { @MainActor [weak self] in
            // A reset (newGame, applyOnline) cancels this task and unlocks the board
            // itself; a cancelled move must not write to the board that replaced it.
            guard let self, !Task.isCancelled, generation == token else { return }
            mutation(&cells)
            hasMoved[currentPlayer] = true
            lastAction = move.actionLabel
            lastSeed = cells
            lastMover = currentPlayer
            lastMoveIndex = index
            hapticTrigger += 1
            SoundManager.shared.play(tone: Tone.root)
            let result = await animateResolution(token: token, slowMotion: false)
            guard !Task.isCancelled, generation == token else { return }
            isBusy = false
            selectedMove = .seed
            finishMove(mover: currentPlayer, result: result)
        }
    }

    private func animateResolution(token: Int, slowMotion: Bool) async -> WaveResult {
        var result = WaveResult()
        var guardCount = 0
        let multiplier = slowMotion ? 2.6 : 1
        let base = Double(settings.speed.waveMilliseconds) * multiplier
        let soundOn = !slowMotion   // stay silent during the looping game-over replay

        while guardCount < 100_000 {
            guard !Task.isCancelled, generation == token else { return result }
            guard CascadeEngine.distinctOwners(in: cells).count > 1 else { break }
            let wave = CascadeEngine.explodingCells(cells: cells, adjacency: adjacency)
            guard !wave.isEmpty else { break }
            guardCount += 1
            result.chain += wave.count
            exploding = Set(wave)
            if soundOn {
                // Wave depth walks up the pentatonic scale, so a long chain rings as
                // an ascending run and chain length becomes audible. Depth starts at
                // guardCount, not guardCount - 1: the committed move already rang the
                // root, and starting the first wave there too fired the identical note
                // twice within a frame — a flam that also buried the touch tick.
                SoundManager.shared.play(tone: Tone.forWave(depth: guardCount))
                // The surf swell builds with cumulative chain size. Overlapping
                // one-shots at rising gain is what makes a big cascade sound big.
                // Fires on every wave including a single-cell opener: the old
                // wave.count > 1 || guardCount > 1 gate meant most bursts got no wash
                // at all, so it only ever surfaced deep in a long chain and read as
                // belonging to the collapses happening around it. Present on every
                // burst, with a ceiling low enough that a long chain does not drown
                // the tones it is supposed to sit under.
                let build = min(Double(result.chain) / 24, 1)
                SoundManager.shared.playWash(gain: Float(0.30 + 0.45 * build))
                // Two sub kicks land under every wave, ~5ms and ~90ms in. Gain rides
                // the same build as the wash so a deepening chain hits progressively
                // harder — the point is to exaggerate the chain reaction, not to mark
                // each wave identically.
                SoundManager.shared.playBoom(gain: Float(0.35 + 0.5 * build))
                // One burst per detonating cell, not one per wave — a 12-cell wave
                // used to make exactly one sound, which is what swallowed the middle
                // of every cascade. Staggered so they read as many hits rather than
                // stacking into a single transient, and capped so a huge wave does
                // not turn to mud or exhaust the voice pool.
                burstTask?.cancel()
                let hits = min(wave.count, 5)
                if hits > 1 {
                    burstTask = Task { @MainActor in
                        for _ in 1..<hits {
                            try? await Task.sleep(for: .milliseconds(38))
                            guard !Task.isCancelled, self.generation == token else { return }
                            SoundManager.shared.play(.burst)
                        }
                    }
                }
                SoundManager.shared.play(.burst)
            }
            await pause(milliseconds: Int(base * 0.5))

            let flightMilliseconds = max(90, Int(base * 0.6))
            let flightStart = Date()
            let flightDuration = Double(flightMilliseconds) / 1_000
            let newFlights = wave.flatMap { source -> [OrbFlight] in
                guard let owner = cells[source].owner else { return [] }
                return adjacency[source].filter { !cells[$0].isVoid }.map { destination in
                    OrbFlight(
                        source: source,
                        destination: destination,
                        owner: owner,
                        targetFraction: cells[destination].wallTurns > 0 ? 0.6 : 1,
                        startedAt: flightStart,
                        duration: flightDuration
                    )
                }
            }
            flights = newFlights
            await pause(milliseconds: flightMilliseconds + 30)

            let before = cells
            let collapsed = CascadeEngine.applyWave(
                cells: &cells,
                adjacency: adjacency,
                crackLimit: settings.terrain.crackLimit,
                exploding: wave
            )
            result.collapses += collapsed
            if soundOn && collapsed > 0 { SoundManager.shared.play(.collapse) }
            exploding = []
            flights = []
            var waveFeedback: [Int: CellFeedback] = [:]
            for index in cells.indices where !cells[index].isVoid {
                if cells[index].frozenTurns > 0, cells[index].count > before[index].count {
                    waveFeedback[index] = .absorbed
                } else if before[index].owner != nil, cells[index].owner != nil, before[index].owner != cells[index].owner {
                    waveFeedback[index] = .captured
                } else if before[index].owner != nil, before[index].owner == cells[index].owner, cells[index].count < before[index].count {
                    waveFeedback[index] = .blocked
                }
            }
            feedback = waveFeedback
            hapticTrigger += 1
            await pause(milliseconds: Int(base * 0.34))
            feedback = [:]
        }
        return result
    }

    private func finishMove(mover: Int, result: WaveResult) {
        if result.chain > 0 {
            let collapseText = result.collapses > 0 ? " · \(result.collapses) collapsed" : ""
            status = "\(playerDisplayName(mover)) triggered a \(result.chain)-burst chain\(collapseText)."
        } else {
            status = "\(playerDisplayName(mover)) \(lastAction)."
        }

        for player in 0..<settings.players where ownsCount(player) > 0 { everOwned[player] = true }
        for player in 0..<settings.players where everOwned[player] && ownsCount(player) == 0 { alive[player] = false }
        let established = (0..<settings.players).filter { everOwned[$0] }
        let withOrbs = (0..<settings.players).filter { ownsCount($0) > 0 }
        if established.count >= 2, withOrbs.count <= 1 {
            isGameOver = true
            winner = withOrbs.first ?? (1..<settings.players)
                .map { (mover + $0) % settings.players }
                .first { everOwned[$0] }
            refreshHint()
            if isOnlineGame {
                isOnlineSubmitting = true
                onlineTurnCompleted?(onlineSnapshot(), true)
            }
            beginReplay()
            return
        }

        advanceTurn()
        refreshHint()
        if isOnlineGame {
            isOnlineSubmitting = true
            onlineTurnCompleted?(onlineSnapshot(), false)
        }
        beginTurnAutomation()
    }

    private func advanceTurn() {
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
            currentPlayer = (currentPlayer + 1) % settings.players
            checked += 1
            let shouldSkip = hasMoved[currentPlayer] && ownsCount(currentPlayer) == 0
            if !shouldSkip { break }
        } while checked < settings.players * 2
    }

    private func beginTurnAutomation() {
        timerTask?.cancel()
        aiTask?.cancel()
        guard !isGameOver, !isBusy else { return }
        if isOnlineGame {
            timerProgress = 1
            status = onlineLocalSeat == currentPlayer
                ? "Your turn."
                : "Waiting for \(playerDisplayName(currentPlayer))."
            return
        }
        if isCurrentPlayerAI {
            status = "\(currentTheme.name) AI is thinking…"
            let token = generation
            aiTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(360))
                guard let self, !Task.isCancelled, generation == token, !isGameOver, !isBusy else { return }
                if let choice = bestSeedMove(for: currentPlayer, randomized: true) {
                    let me = currentPlayer
                    perform(move: .seed, at: choice) { cells in
                        cells[choice].count += 1
                        cells[choice].owner = me
                    }
                } else {
                    advanceTurn()
                    refreshHint()
                    beginTurnAutomation()
                }
            }
        } else {
            status = "\(currentTheme.name) to move."
            startTurnTimer()
        }
    }

    private func startTurnTimer() {
        timerTask?.cancel()
        guard settings.turnMemory != .off else {
            timerProgress = 1
            return
        }
        let seconds = settings.turnMemory.rawValue
        let started = ContinuousClock.now
        timerProgress = 1
        timerTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled, !isGameOver, !isBusy, !isCurrentPlayerAI {
                let elapsed = started.duration(to: .now)
                let elapsedSeconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
                timerProgress = max(0, 1 - elapsedSeconds / Double(seconds))
                if timerProgress <= 0 {
                    status = "Time! \(currentTheme.name)'s turn was skipped."
                    advanceTurn()
                    refreshHint()
                    beginTurnAutomation()
                    return
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private func beginReplay() {
        guard let lastSeed else { return }
        replayTask?.cancel()
        let token = generation
        replayTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while !Task.isCancelled, generation == token, isGameOver {
                cells = lastSeed
                if let lastMoveIndex { exploding = [lastMoveIndex] }
                await pause(milliseconds: 680)
                exploding = []
                _ = await animateResolution(token: token, slowMotion: true)
                await pause(milliseconds: 1_150)
            }
        }
    }

    private func refreshHint() {
        guard settings.hintsEnabled, canCurrentDeviceAct,
              let best = bestSeedMove(for: currentPlayer, randomized: false) else {
            hintIndex = nil
            hintReason = nil
            return
        }
        let enemyBefore = enemyCellCount(cells, player: currentPlayer)
        var simulation = cells
        simulation[best].count += 1
        simulation[best].owner = currentPlayer
        let result = CascadeEngine.resolve(
            cells: &simulation,
            adjacency: adjacency,
            crackLimit: settings.terrain.crackLimit
        )
        let captured = enemyBefore - enemyCellCount(simulation, player: currentPlayer)
        hintIndex = best
        if result.chain > 0, captured > 0 {
            let suffix = captured == 1 ? "" : "es"
            hintReason = "Lights a \(result.chain)-burst chain and flips \(captured) enemy hex\(suffix)."
        } else if result.chain > 0 {
            hintReason = "Triggers a \(result.chain)-burst chain."
        } else {
            hintReason = "Loads a strong hex that is cheap to burst and hard to take."
        }
    }

    private func enemyPresent(for player: Int) -> Bool {
        cells.contains { $0.count > 0 && $0.owner != nil && $0.owner != player }
    }

    private func enemyCellCount(_ board: [CascadeCell], player: Int) -> Int {
        board.count { $0.count > 0 && $0.owner != nil && $0.owner != player }
    }

    private func bestSeedMove(for player: Int, randomized: Bool) -> Int? {
        var bestIndex: Int?
        var bestScore = -Double.infinity
        for index in cells.indices {
            let cell = cells[index]
            guard !cell.isVoid, cell.owner == nil || cell.owner == player else { continue }
            var simulation = cells
            simulation[index].count += 1
            simulation[index].owner = player
            _ = CascadeEngine.resolve(
                cells: &simulation,
                adjacency: adjacency,
                crackLimit: settings.terrain.crackLimit
            )
            var mine = 0
            var others = 0
            var enemyCells = 0
            for simulatedCell in simulation where simulatedCell.count > 0 {
                if simulatedCell.owner == player {
                    mine += simulatedCell.count
                } else {
                    others += simulatedCell.count
                    enemyCells += 1
                }
            }
            var score = Double((mine - others) * 2) - Double(enemyCells) * 0.5
            if randomized { score += Double.random(in: 0..<0.8) }
            if others == 0 { score += 1_000 }
            if score > bestScore {
                bestScore = score
                bestIndex = index
            }
        }
        return bestIndex
    }

    private func pause(milliseconds: Int) async {
        guard milliseconds > 0 else { return }
        try? await Task.sleep(for: .milliseconds(milliseconds))
    }

    func startOnlineMatch(
        players: Int,
        localSeat: Int,
        currentPlayer: Int,
        seatNames: [String?] = []
    ) {
        var onlineSettings = settings
        onlineSettings.players = players
        onlineSettings.aiSeats = Array(repeating: false, count: players)
        onlineSettings.turnMemory = .off
        newGame(settings: onlineSettings)
        isOnlineGame = true
        onlineLocalSeat = localSeat
        onlineSeatNames = normalizedOnlineSeatNames(seatNames, players: players, localSeat: localSeat)
        self.currentPlayer = currentPlayer
        aiSeats = Array(repeating: false, count: players)
        beginTurnAutomation()
        refreshHint()
    }

    func applyOnline(snapshot: OnlineMatchSnapshot, localSeat: Int, seatNames: [String?] = []) {
        actionTask?.cancel()
        burstTask?.cancel()
        aiTask?.cancel()
        timerTask?.cancel()
        replayTask?.cancel()
        generation += 1
        // Board, capture, and terrain are the rules of the match and must come from the
        // snapshot. Cascade speed and hints are personal pace preferences that happen to
        // live in the same Codable struct — adopting them would let whoever moved first
        // dictate how fast everyone else's board animates. Keep the local values rather
        // than splitting GameSettings, which would break decode of existing snapshots.
        var incoming = snapshot.settings
        incoming.speed = settings.speed
        incoming.hintsEnabled = settings.hintsEnabled
        settings = incoming
        coordinates = CascadeEngine.coordinates(radius: settings.boardSize.radius)
        adjacency = CascadeEngine.adjacency(for: coordinates)
        cells = snapshot.cells
        currentPlayer = snapshot.currentPlayer
        moveCharges = snapshot.moveCharges
        hasMoved = snapshot.hasMoved
        everOwned = snapshot.everOwned
        alive = snapshot.alive
        aiSeats = Array(repeating: false, count: settings.players)
        isGameOver = snapshot.isGameOver
        winner = snapshot.winner
        status = snapshot.status
        isBusy = false
        isOnlineGame = true
        onlineLocalSeat = localSeat
        onlineSeatNames = normalizedOnlineSeatNames(
            seatNames,
            players: settings.players,
            localSeat: localSeat
        )
        isOnlineSubmitting = false
        selectedMove = .seed
        exploding = []
        flights = []
        feedback = [:]
        timerProgress = 1
        lastSeed = nil
        lastMover = nil
        lastMoveIndex = nil
        beginTurnAutomation()
        refreshHint()
    }

#if DEBUG
    /// Drops a deterministic board straight into the store for screenshot capture.
    /// Local game, no AI turn kicked off — the board holds still until tapped.
    func applyScreenshotSeed(_ seed: ScreenshotSeed) {
        actionTask?.cancel()
        burstTask?.cancel()
        aiTask?.cancel()
        timerTask?.cancel()
        replayTask?.cancel()
        generation += 1
        settings = seed.settings
        coordinates = CascadeEngine.coordinates(radius: settings.boardSize.radius)
        adjacency = CascadeEngine.adjacency(for: coordinates)
        cells = seed.cells
        currentPlayer = seed.currentPlayer
        moveCharges = seed.moveCharges
        hasMoved = seed.hasMoved
        everOwned = seed.everOwned
        alive = seed.alive
        // Keep the scenario's seat assignment so the scoreboard reads "Rose AI"
        // rather than labelling every seat "YOU". Safe because this method never
        // calls beginTurnAutomation — nothing moves until the player taps.
        aiSeats = Array(settings.aiSeats.prefix(settings.players))
        while aiSeats.count < settings.players { aiSeats.append(false) }
        isGameOver = seed.isGameOver
        winner = seed.winner
        status = seed.status
        selectedMove = seed.selectedMove
        isBusy = false
        isOnlineGame = false
        onlineLocalSeat = nil
        isOnlineSubmitting = false
        exploding = []
        flights = []
        feedback = [:]
        timerProgress = 1
        lastSeed = cells
        lastMover = seed.currentPlayer
        lastMoveIndex = nil
        refreshHint()
    }
#endif

    func onlineSnapshot() -> OnlineMatchSnapshot {
        OnlineMatchSnapshot(
            version: OnlineMatchSnapshot.currentVersion,
            settings: settings,
            cells: cells,
            currentPlayer: currentPlayer,
            moveCharges: moveCharges,
            hasMoved: hasMoved,
            everOwned: everOwned,
            alive: alive,
            isGameOver: isGameOver,
            winner: winner,
            status: status
        )
    }

    func onlineSubmissionDidFinish(message: String) {
        isOnlineSubmitting = false
        status = message
    }

    func leaveOnlineMatch() {
        // Speed and hints are this player's own; applyOnline reads them back from
        // `settings` for the next match, so a reset to the defaults here turned hints
        // off for every match opened after the first one in a session.
        var fresh = GameSettings()
        fresh.speed = settings.speed
        fresh.hintsEnabled = settings.hintsEnabled
        newGame(settings: fresh)
    }

    private func normalizedOnlineSeatNames(
        _ names: [String?],
        players: Int,
        localSeat: Int
    ) -> [String?] {
        (0..<players).map { player in
            if names.indices.contains(player) { return names[player] }
            return player == localSeat ? "You" : nil
        }
    }
}
