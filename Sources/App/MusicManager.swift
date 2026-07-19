import AVFoundation
import Foundation

/// Ambient soundtrack player.
///
/// Plays the bundled beds as a shuffled, continuous playlist that reshuffles
/// each full pass. Sits quietly under the sound effects and shares the same
/// `.ambient` session so it respects the hardware mute switch. As a courtesy it
/// will NOT start its own soundtrack when the player already has audio going
/// (their own music/podcast) — the effects still fire, just no competing bed.
///
/// The on/off preference lives in UserDefaults (key `musicEnabled`), separate
/// from both `GameSettings` and the effects toggle.
@MainActor
final class MusicManager {
    static let shared = MusicManager()

    static let enabledKey = "musicEnabled"

    var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled { start() } else { stop() }
        }
    }

    private let trackNames = ["resolve1", "resolve2", "drift1", "drift2", "garden1", "garden2"]
    private var queue: [URL] = []
    private var index = 0
    private var player: AVAudioPlayer?
    private var loopTask: Task<Void, Never>?
    private let volume: Float = 0.45

    private init() {
        if UserDefaults.standard.object(forKey: Self.enabledKey) == nil {
            isEnabled = true
        } else {
            isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        }
    }

    /// Begin (or resume) the playlist. No-op if disabled, already running, or if
    /// the player already has their own audio playing.
    func start() {
        guard isEnabled, loopTask == nil else { return }
        let session = AVAudioSession.sharedInstance()
        if session.isOtherAudioPlaying { return }
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        buildQueue()
        guard !queue.isEmpty else { return }
        loopTask = Task { @MainActor [weak self] in
            await self?.run()
        }
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
        player?.stop()
        player = nil
    }

    private func buildQueue() {
        queue = trackNames.compactMap { Self.url(for: $0) }.shuffled()
        index = 0
    }

    private func run() async {
        while !Task.isCancelled, isEnabled, !queue.isEmpty {
            let url = queue[index % queue.count]
            index += 1
            guard let track = try? AVAudioPlayer(contentsOf: url) else { continue }
            track.volume = volume
            player = track
            track.prepareToPlay()
            track.play()
            let remaining = max(0.1, track.duration - track.currentTime)
            try? await Task.sleep(for: .seconds(remaining + 0.25))
            if index >= queue.count { buildQueue() }   // reshuffle each full pass
        }
    }

    private static func url(for name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "mp3", subdirectory: "Music")
            ?? Bundle.main.url(forResource: name, withExtension: "mp3")
    }
}
