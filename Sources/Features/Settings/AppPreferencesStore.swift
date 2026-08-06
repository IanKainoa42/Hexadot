import Observation
import SwiftUI

/// Persistent global defaults for new games — board size, terrain, pace, and hints.
/// These used to be a per-game draft inside the old "New Local Game" sheet; they're
/// now app-wide preferences set from the Settings tab and stamped onto every fresh
/// `GameSettings` at New Game time. Sound/music stay as plain `@AppStorage` in
/// `SettingsTabView` rather than living here, matching how the old settings sheet
/// handled them — audio prefs never touch `GameSettings`/`GameStore` (that struct
/// rides inside `OnlineMatchSnapshot` and syncs over the wire).
@MainActor
@Observable
final class AppPreferencesStore {
    private static let boardSizeKey = "hexadot.pref.boardSize"
    private static let terrainKey = "hexadot.pref.terrain"
    private static let turnMemoryKey = "hexadot.pref.turnMemory"
    private static let hintsEnabledKey = "hexadot.pref.hintsEnabled"

    var boardSize: BoardSize {
        didSet { defaults.set(boardSize.rawValue, forKey: Self.boardSizeKey) }
    }
    var terrain: TerrainMode {
        didSet { defaults.set(terrain.rawValue, forKey: Self.terrainKey) }
    }
    var turnMemory: TurnMemory {
        didSet { defaults.set(turnMemory.rawValue, forKey: Self.turnMemoryKey) }
    }
    var hintsEnabled: Bool {
        didSet { defaults.set(hintsEnabled, forKey: Self.hintsEnabledKey) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let fallback = GameSettings()
        boardSize = defaults.string(forKey: Self.boardSizeKey)
            .flatMap(BoardSize.init(rawValue:)) ?? fallback.boardSize
        terrain = defaults.string(forKey: Self.terrainKey)
            .flatMap(TerrainMode.init(rawValue:)) ?? fallback.terrain
        if defaults.object(forKey: Self.turnMemoryKey) != nil {
            turnMemory = TurnMemory(rawValue: defaults.integer(forKey: Self.turnMemoryKey)) ?? fallback.turnMemory
        } else {
            turnMemory = fallback.turnMemory
        }
        hintsEnabled = defaults.object(forKey: Self.hintsEnabledKey) != nil
            ? defaults.bool(forKey: Self.hintsEnabledKey)
            : fallback.hintsEnabled
    }

    /// Builds a fresh `GameSettings` for a New Game using these persisted defaults,
    /// plus the player count/seat configuration chosen in the New Game flow. `speed`
    /// is left at `GameSettings()`'s default — no UI control for it exists anywhere.
    func makeGameSettings(players: Int, aiSeats: [Bool]) -> GameSettings {
        GameSettings(
            players: players,
            boardSize: boardSize,
            terrain: terrain,
            hintsEnabled: hintsEnabled,
            turnMemory: turnMemory,
            aiSeats: aiSeats
        )
    }
}
