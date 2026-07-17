import SwiftUI

struct AxialCoordinate: Hashable, Codable, Sendable {
    let q: Int
    let r: Int
}

struct CascadeCell: Equatable, Codable, Sendable {
    var owner: Int?
    var count = 0
    var cracks = 0
    var isVoid = false
    var frozenTurns = 0
    var wallTurns = 0

    static let empty = CascadeCell(owner: nil)
}

enum CaptureMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case clash
    case instant

    var id: Self { self }
    var title: String { rawValue.capitalized }
}

enum BoardSize: String, CaseIterable, Identifiable, Codable, Sendable {
    case small
    case medium
    case large

    var id: Self { self }
    var radius: Int {
        switch self {
        case .small: 2
        case .medium: 3
        case .large: 4
        }
    }

    var title: String {
        switch self {
        case .small: "Small · 19"
        case .medium: "Medium · 37"
        case .large: "Large · 61"
        }
    }
}

enum TerrainMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case stable
    case normal
    case brittle

    var id: Self { self }
    var title: String { rawValue.capitalized }
    var crackLimit: Int {
        switch self {
        case .stable: 99
        case .normal: 3
        case .brittle: 2
        }
    }
}

enum GameSpeed: String, CaseIterable, Identifiable, Codable, Sendable {
    case calm
    case normal
    case fast

    var id: Self { self }
    var title: String { rawValue.capitalized }
    var waveDelay: Duration {
        switch self {
        case .calm: .milliseconds(300)
        case .normal: .milliseconds(185)
        case .fast: .milliseconds(105)
        }
    }

    var waveMilliseconds: Int {
        switch self {
        case .calm: 300
        case .normal: 185
        case .fast: 105
        }
    }
}

enum TurnMemory: Int, CaseIterable, Identifiable, Codable, Sendable {
    case off = 0
    case fiveSeconds = 5
    case eightSeconds = 8

    var id: Self { self }
    var title: String {
        switch self {
        case .off: "Off"
        case .fiveSeconds: "5s"
        case .eightSeconds: "8s"
        }
    }
}

enum MomentumMove: String, CaseIterable, Identifiable, Codable, Sendable {
    case seed
    case catalyst
    case dampen
    case siphon
    case bulwark

    var id: Self { self }
    var name: String { rawValue.capitalized }
    var glyph: String {
        switch self {
        case .seed: "plus"
        case .catalyst: "bolt.fill"
        case .dampen: "snowflake"
        case .siphon: "diamond"
        case .bulwark: "rectangle.split.3x1"
        }
    }

    var initialCharges: Int? {
        switch self {
        case .seed: nil
        case .catalyst, .bulwark: 2
        case .dampen, .siphon: 3
        }
    }

    var color: Color {
        switch self {
        case .seed: Color(red: 0.62, green: 0.70, blue: 0.85)
        case .catalyst: Color(red: 0.96, green: 0.71, blue: 0.24)
        case .dampen: Color(red: 0.50, green: 0.82, blue: 1)
        case .siphon: Color(red: 0.54, green: 1, blue: 0.76)
        case .bulwark: Color(red: 0.79, green: 0.71, blue: 1)
        }
    }

    var actionLabel: String {
        switch self {
        case .seed: "placed an orb"
        case .catalyst: "catalyzed a hex to critical"
        case .dampen: "froze a hex"
        case .siphon: "siphoned an orb"
        case .bulwark: "raised a bulwark"
        }
    }

    var description: String {
        switch self {
        case .seed: "Drop one orb on an empty or your own hex."
        case .catalyst: "BUILD — supercharge your hex straight to critical mass."
        case .dampen: "EBB — freeze any loaded hex for three rounds."
        case .siphon: "EBB — pull one orb off any loaded hex."
        case .bulwark: "REDIRECT — wall an empty hex for three rounds."
        }
    }
}

struct GameSettings: Equatable, Codable, Sendable {
    var players = 2
    var boardSize = BoardSize.large
    var captureMode = CaptureMode.clash
    var terrain = TerrainMode.normal
    var speed = GameSpeed.normal
    var hintsEnabled = false
    var turnMemory = TurnMemory.off
    var aiSeats = [false, true, false, false]
}

struct WaveResult: Equatable, Sendable {
    var chain = 0
    var collapses = 0
}

struct PlayerTheme: Identifiable, Sendable {
    let id: Int
    let name: String
    let color: Color

    static let all = [
        PlayerTheme(id: 0, name: "Cyan", color: Color(red: 0.13, green: 0.83, blue: 0.93)),
        PlayerTheme(id: 1, name: "Rose", color: Color(red: 0.98, green: 0.44, blue: 0.52)),
        PlayerTheme(id: 2, name: "Amber", color: Color(red: 0.96, green: 0.71, blue: 0.24)),
        PlayerTheme(id: 3, name: "Violet", color: Color(red: 0.65, green: 0.55, blue: 0.98))
    ]
}
