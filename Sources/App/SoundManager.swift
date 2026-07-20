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

/// AVAudioEngine-backed effects player with a shared reverb tail so bursts
/// bloom and wash out like breaking surf rather than firing as dry pops.
///
/// Graph: a pool of `AVAudioPlayerNode`s → one `AVAudioUnitReverb` (cathedral,
/// the longest factory tail) → main mixer. Rotating the pool lets overlapping
/// bursts in a fast chain ring out together; interrupting a reused node only
/// stops feeding new samples — the reverb keeps ringing the tail already sent,
/// so crashes layer naturally.
///
/// Uses the `.ambient` session so effects respect the hardware mute switch and
/// mix under the ambient soundtrack. The on/off preference lives in
/// UserDefaults (key `soundEnabled`), independent of `GameSettings`.
@MainActor
final class SoundManager {
    static let shared = SoundManager()

    static let enabledKey = "soundEnabled"

    // ---- Tuning: dial these by ear ----
    /// Reverb space. Cathedral has the longest decay of the factory presets.
    private let reverbPreset: AVAudioUnitReverbPreset = .cathedral
    /// 0 = fully dry, 100 = only tail. Higher = wetter / more wash.
    private let reverbWetDryMix: Float = 62
    /// Concurrent voices; enough headroom for a long burst chain.
    private let nodeCount = 8
    // -----------------------------------

    var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey) }
    }

    private let engine = AVAudioEngine()
    private let reverb = AVAudioUnitReverb()
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var nodes: [AVAudioPlayerNode] = []
    private var cursor = 0
    private var configured = false

    private init() {
        if UserDefaults.standard.object(forKey: Self.enabledKey) == nil {
            isEnabled = true
        } else {
            isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        }
        configure()
    }

    func play(_ sound: GameSound) {
        guard isEnabled, configured else { return }
        startEngineIfNeeded()
        guard engine.isRunning, !nodes.isEmpty else { return }
        let name = sound.variants.randomElement() ?? sound.variants[0]
        guard let buffer = buffers[name] else { return }
        let node = nodes[cursor % nodes.count]
        cursor += 1
        // A running engine does not guarantee a usable node: an audio-session
        // interruption or route change can leave a player detached or unwired from
        // the reverb, and calling play() on one of those aborts the whole process
        // with 'player started when in a disconnected state'. Skip the effect
        // instead — a missing click beats a crash mid-cascade.
        guard node.engine != nil,
              !engine.outputConnectionPoints(for: node, outputBus: 0).isEmpty else { return }
        node.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        node.play()
    }

    private func configure() {
        guard !configured else { return }
        var format: AVAudioFormat?
        for sound in [GameSound.place, .burst, .collapse] {
            for name in sound.variants {
                guard let url = Self.url(for: name),
                      let file = try? AVAudioFile(forReading: url),
                      let buffer = AVAudioPCMBuffer(
                          pcmFormat: file.processingFormat,
                          frameCapacity: AVAudioFrameCount(file.length)
                      ) else { continue }
                try? file.read(into: buffer)
                buffers[name] = buffer
                format = file.processingFormat
            }
        }
        guard let format else { return }

        engine.attach(reverb)
        reverb.loadFactoryPreset(reverbPreset)
        reverb.wetDryMix = reverbWetDryMix
        engine.connect(reverb, to: engine.mainMixerNode, format: format)

        for _ in 0..<nodeCount {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: reverb, format: format)
            nodes.append(node)
        }
        configured = true
    }

    private func startEngineIfNeeded() {
        guard configured, !engine.isRunning else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        engine.prepare()
        try? engine.start()
    }

    private static func url(for name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "mp3", subdirectory: "Sounds")
            ?? Bundle.main.url(forResource: name, withExtension: "mp3")
    }
}
