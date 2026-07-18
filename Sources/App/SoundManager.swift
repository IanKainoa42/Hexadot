import AVFoundation
import Foundation

/// Game sound effects. Each case has two interchangeable clips that are
/// chosen at random on every play so repeated bursts in a chain don't sound
/// mechanically identical.
enum GameSound {
    case place      // an orb / momentum move is committed
    case burst      // a hex detonates during a cascade wave
    case collapse   // a hex cracks through and collapses to a void

    var variants: [String] {
        switch self {
        case .place: ["click1", "click2"]
        case .burst: ["burst1", "burst2"]
        case .collapse: ["collapse1", "collapse2"]
        }
    }
}

/// Lightweight AVAudioPlayer-backed effects player.
///
/// - Each clip is preloaded into a small ring of players so overlapping bursts
///   in a fast chain reaction can all sound at once.
/// - Uses the `.ambient` audio session category: effects respect the hardware
///   mute switch and mix over (rather than interrupting) any background audio,
///   which leaves room for the ambient backtrack to be added later.
/// - The on/off preference lives in UserDefaults (key `soundEnabled`) so it is
///   independent of `GameSettings` — no Codable migration, and mute never rides
///   along in online match snapshots.
@MainActor
final class SoundManager {
    static let shared = SoundManager()

    static let enabledKey = "soundEnabled"

    var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey) }
    }

    private var pools: [String: [AVAudioPlayer]] = [:]
    private var cursor: [String: Int] = [:]
    private let poolSize = 4
    private var sessionActivated = false

    private init() {
        if UserDefaults.standard.object(forKey: Self.enabledKey) == nil {
            isEnabled = true
        } else {
            isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        }
        preloadAll()
    }

    func play(_ sound: GameSound) {
        guard isEnabled else { return }
        activateSessionIfNeeded()
        let name = sound.variants.randomElement() ?? sound.variants[0]
        guard let players = pools[name], !players.isEmpty else { return }
        let start = cursor[name] ?? 0
        var chosen = players[start % players.count]
        for offset in 0..<players.count {
            let candidate = players[(start + offset) % players.count]
            if !candidate.isPlaying { chosen = candidate; break }
        }
        cursor[name] = (start + 1) % players.count
        chosen.currentTime = 0
        chosen.play()
    }

    private func preloadAll() {
        for sound in [GameSound.place, .burst, .collapse] {
            for name in sound.variants {
                guard let url = Self.url(for: name) else { continue }
                var players: [AVAudioPlayer] = []
                for _ in 0..<poolSize {
                    if let player = try? AVAudioPlayer(contentsOf: url) {
                        player.prepareToPlay()
                        players.append(player)
                    }
                }
                pools[name] = players
                cursor[name] = 0
            }
        }
    }

    private func activateSessionIfNeeded() {
        guard !sessionActivated else { return }
        sessionActivated = true
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
    }

    private static func url(for name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "mp3", subdirectory: "Sounds")
            ?? Bundle.main.url(forResource: name, withExtension: "mp3")
    }
}
