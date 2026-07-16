import Foundation

struct OnlineMatchSnapshot: Codable, Equatable, Sendable {
    static let currentVersion = 1

    let version: Int
    let settings: GameSettings
    let cells: [CascadeCell]
    let currentPlayer: Int
    let moveCharges: [[MomentumMove: Int]]
    let hasMoved: [Bool]
    let everOwned: [Bool]
    let alive: [Bool]
    let isGameOver: Bool
    let winner: Int?
    let status: String
}
