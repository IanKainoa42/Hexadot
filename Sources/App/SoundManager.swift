import AVFoundation
import Foundation

/// Game sound effects. Each case has two interchangeable clips that are
/// chosen at random on every play so repeated bursts in a chain don't sound
/// mechanically identical.
enum GameSound {
    case click      // every hex you touch, valid move or not
    case burst      // a hex detonates during a cascade wave
    case boom       // sub double-thump under each wave, exaggerating the chain
    case collapse   // a hex cracks through and collapses to a void
    case wash       // the surf swell that builds under a cascade

    var variants: [String] {
        switch self {
        case .click: ["click1", "click2", "click3"]
        case .burst: ["burst1", "burst2"]
        case .boom: ["boom1", "boom2"]
        case .collapse: ["collapse1", "collapse2"]
        case .wash: ["wash"]
        }
    }
}

/// The pitched tone set: A minor pentatonic (A C D E G) from A2 to C5, rendered
/// from a single A440 bell source by `scripts/render_audio_assets.sh`.
///
/// Pentatonic because the six music beds carry no key metadata — a pentatonic
/// scale has no semitones, so it stays consonant against all of them without
/// knowing what key any given bed is in.
enum Tone {
    static let names = (1...12).map { String(format: "tone%02d", $0) }
    static let count = names.count

    /// Root of the scale — the note a committed move rings.
    static let root = 5          // A3
    /// Cascade waves climb from the root and hold at the top of the scale.
    static func forWave(depth: Int) -> Int { min(root + depth, count - 1) }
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
    /// 0 = fully dry, 100 = only tail. Higher = wetter / more wash. At 62 the
    /// cathedral swallowed the direct signal — transients read as distant and
    /// smeared rather than as hits.
    private let reverbWetDryMix: Float = 20
    /// Concurrent voices. Tones ring for ~2.6s and a deep chain overlaps many of
    /// them, so this is far larger than the old click-only pool needed.
    private let nodeCount = 24
    /// Dedicated voices for the surf wash, kept out of the effect pool so a busy
    /// chain can never steal them.
    private let washNodeCount = 3
    /// Voices for the touch tick. These bypass the reverb entirely — see `clickNodes`.
    private let clickNodeCount = 4
    /// Voices for the sub boom. Also dry: a long tail on sub-bass turns a deep chain
    /// to mud, and these fire on every wave.
    private let boomNodeCount = 4
    // -----------------------------------

    var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey) }
    }

    private let engine = AVAudioEngine()
    private let reverb = AVAudioUnitReverb()
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var nodes: [AVAudioPlayerNode] = []
    /// When each effect voice is expected to fall silent. Scheduling is driven off
    /// this rather than completion callbacks so voice picking stays synchronous and
    /// off the audio thread.
    private var freeAt: [Date] = []
    private var washNodes: [AVAudioPlayerNode] = []
    private var washCursor = 0
    /// The tick is wired straight to the main mixer, bypassing the cathedral. A 45ms
    /// transient sent through a 62%-wet reverb loses most of its directness and lands
    /// under the 2.6s bell a committed move rings — measured as playing correctly while
    /// being completely inaudible. Dry is also simply what makes a tick read as touch.
    private var clickNodes: [AVAudioPlayerNode] = []
    private var clickCursor = 0
    private var boomNodes: [AVAudioPlayerNode] = []
    private var boomCursor = 0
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
        let name = sound.variants.randomElement() ?? sound.variants[0]
        if case .click = sound {
            fireClick(name)
            return
        }
        fire(name)
    }

    /// The tick, straight to the mixer with no reverb. Its own pool, so a cascade in
    /// flight can never steal the voice out from under a tap.
    private func fireClick(_ name: String) {
        guard isEnabled, configured, !clickNodes.isEmpty else { return }
        startEngineIfNeeded()
        guard engine.isRunning, let buffer = buffers[name] else { return }
        let node = clickNodes[clickCursor % clickNodes.count]
        clickCursor += 1
        guard isUsable(node) else { return }
        node.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        node.play()
    }

    /// The sub double-thump under a cascade wave, at `gain` (0...1). Dry and on its own
    /// pool for the same reasons as the tick: sub-bass through a long reverb turns a
    /// deep chain to mud, and this fires on every wave.
    func playBoom(gain: Float) {
        guard isEnabled, configured, !boomNodes.isEmpty else { return }
        startEngineIfNeeded()
        let name = GameSound.boom.variants[boomCursor % GameSound.boom.variants.count]
        guard engine.isRunning, let buffer = buffers[name] else { return }
        let node = boomNodes[boomCursor % boomNodes.count]
        boomCursor += 1
        guard isUsable(node) else { return }
        node.volume = min(max(gain, 0), 1)
        node.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        node.play()
    }

    /// Play one degree of the pentatonic scale. Index is clamped, so callers can
    /// walk a chain upward without bounds-checking every step.
    func play(tone index: Int) {
        fire(Tone.names[min(max(index, 0), Tone.count - 1)])
    }

    /// Trigger one surf swell at `gain` (0...1). Successive calls layer rather than
    /// restart, so a deepening cascade builds by overlapping waves the way real
    /// surf does. The source is a single 6.7s arc with under a second of steady
    /// material, which is why this is a layered one-shot and not a gain-rode loop.
    func playWash(gain: Float) {
        guard isEnabled, configured, !washNodes.isEmpty else { return }
        startEngineIfNeeded()
        guard engine.isRunning, let buffer = buffers["wash"] else { return }
        let node = washNodes[washCursor % washNodes.count]
        washCursor += 1
        guard isUsable(node) else { return }
        node.volume = min(max(gain, 0), 1)
        node.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        node.play()
    }

    private func fire(_ name: String) {
        guard isEnabled, configured else { return }
        startEngineIfNeeded()
        guard engine.isRunning, !nodes.isEmpty, let buffer = buffers[name] else { return }

        // Prefer a voice that has already finished. The old code rotated blindly
        // and passed .interrupts, so the 9th sound of a fast chain cut off the 1st
        // mid-clip — that is why hits went missing while the reverb tail carried on.
        let now = Date()
        let index = freeAt.firstIndex { $0 <= now }
            ?? freeAt.indices.min { freeAt[$0] < freeAt[$1] }
            ?? 0
        let node = nodes[index]

        // A running engine does not guarantee a usable node: an audio-session
        // interruption or route change can leave a player detached or unwired from
        // the reverb, and calling play() on one of those aborts the whole process
        // with 'player started when in a disconnected state'. Skip the effect
        // instead — a missing note beats a crash mid-cascade.
        guard isUsable(node) else { return }

        let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
        freeAt[index] = now.addingTimeInterval(seconds)
        // .interrupts still applies, but only ever to a voice that has finished or
        // is the oldest still ringing — never to a fresh one with headroom left.
        node.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        node.play()
    }

    private func isUsable(_ node: AVAudioPlayerNode) -> Bool {
        node.engine != nil && !engine.outputConnectionPoints(for: node, outputBus: 0).isEmpty
    }

    private func configure() {
        guard !configured else { return }
        var format: AVAudioFormat?
        let names = [GameSound.click, .burst, .boom, .collapse, .wash].flatMap(\.variants) + Tone.names
        for name in names {
            guard let url = Self.url(for: name),
                  let file = try? AVAudioFile(forReading: url),
                  let buffer = AVAudioPCMBuffer(
                      pcmFormat: file.processingFormat,
                      frameCapacity: AVAudioFrameCount(file.length)
                  ) else { continue }
            try? file.read(into: buffer)
            // Every asset must share one format — the player nodes are wired with a
            // single one, and scheduling a mismatched buffer onto them is fatal.
            // scripts/render_audio_assets.sh normalizes this; drop anything that
            // slipped through rather than trusting it.
            if let format, file.processingFormat != format {
                #if DEBUG
                print("[audio] DROPPED \(name): \(file.processingFormat) != \(format)")
                #endif
                continue
            }
            buffers[name] = buffer
            format = file.processingFormat
        }
        #if DEBUG
        let missing = names.filter { buffers[$0] == nil }
        print("[audio] loaded \(buffers.count)/\(names.count)"
              + (missing.isEmpty ? "" : " — MISSING \(missing)"))
        for name in ["click1", "click2", "click3"] {
            if let b = buffers[name] {
                print("[audio] \(name): \(b.frameLength) frames @ \(b.format.sampleRate)Hz")
            }
        }
        #endif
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
            freeAt.append(.distantPast)
        }

        // Per-swell gain rides AVAudioPlayerNode's own volume — no extra mixer per
        // voice. That gain is what makes a deepening cascade build rather than just
        // repeating at one level.
        for _ in 0..<washNodeCount {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: reverb, format: format)
            washNodes.append(node)
        }

        // Straight to the mixer, deliberately skipping the reverb.
        for _ in 0..<clickNodeCount {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            clickNodes.append(node)
        }

        for _ in 0..<boomNodeCount {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            boomNodes.append(node)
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
