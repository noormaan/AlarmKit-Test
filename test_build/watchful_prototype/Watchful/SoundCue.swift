import AVFoundation
import Foundation

// MARK: - Output Mode (Haptic vs Sound)

enum KeisakuOutputMode: String, Codable, CaseIterable, Identifiable {
    case haptic
    case sound

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .haptic: return "Haptic"
        case .sound:  return "Sound"
        }
    }
}

// MARK: - Keisaku Bundled Sound Library

enum KeisakuSoundCategory: String, CaseIterable, Identifiable, Hashable {
    case pianos = "Pianos & Keys"
    case guitars = "Guitars & Plucked"
    case bells = "Bells & Mallets"
    case stringsWinds = "Strings, Choir & Winds"
    case custom = "Custom Library"

    var id: String { rawValue }
}

struct KeisakuSound: Identifiable, Hashable {
    let id: String          // filename stem (e.g. "chime_soft")
    let name: String        // Display name
    let subtitle: String    // Short descriptor
    let category: KeisakuSoundCategory
    let resourceName: String
    let fileExtension: String

    static let builtIn: [KeisakuSound] = [
        // Pianos & Keys
        KeisakuSound(id: "the_gentleman", name: "The Gentleman",   subtitle: "NI vintage upright piano",   category: .pianos,       resourceName: "the_gentleman", fileExtension: "caf"),
        KeisakuSound(id: "stage_piano",   name: "Stage Piano",     subtitle: "Akai acoustic grand piano",  category: .pianos,       resourceName: "stage_piano",   fileExtension: "caf"),
        KeisakuSound(id: "stage_ep",      name: "Stage EP",        subtitle: "Warm electric piano",        category: .pianos,       resourceName: "stage_ep",      fileExtension: "caf"),
        KeisakuSound(id: "celeste",       name: "Celeste",         subtitle: "Soft bell key",              category: .pianos,       resourceName: "celeste",       fileExtension: "caf"),
        KeisakuSound(id: "tine",          name: "Electric Tine",   subtitle: "Crisp EP pluck",             category: .pianos,       resourceName: "tine",          fileExtension: "caf"),
        // Guitars & Plucked
        KeisakuSound(id: "guitar",        name: "Acoustic Guitar", subtitle: "Warm plucked string",        category: .guitars,      resourceName: "guitar",        fileExtension: "caf"),
        KeisakuSound(id: "kalimba",       name: "Kalimba",         subtitle: "Gentle thumb pluck",         category: .guitars,      resourceName: "kalimba",       fileExtension: "caf"),
        // Bells & Mallets
        KeisakuSound(id: "chime_soft",    name: "Soft Chime",      subtitle: "Resonant metallic chime",    category: .bells,        resourceName: "chime_soft",    fileExtension: "caf"),
        KeisakuSound(id: "chime_crisp",   name: "Crisp Chime",     subtitle: "Short bright chime",         category: .bells,        resourceName: "chime_crisp",   fileExtension: "caf"),
        KeisakuSound(id: "bell",          name: "Temple Bell",     subtitle: "Classic Keisaku bell",       category: .bells,        resourceName: "bell",          fileExtension: "caf"),
        KeisakuSound(id: "glass",         name: "Singing Glass",   subtitle: "Pure harmonic tone",         category: .bells,        resourceName: "glass",         fileExtension: "caf"),
        KeisakuSound(id: "agogo",         name: "Agogo Bell",      subtitle: "Warm struck bell",           category: .bells,        resourceName: "agogo",         fileExtension: "caf"),
        KeisakuSound(id: "vibes",         name: "Vibraphone",      subtitle: "Deep sustained bar",         category: .bells,        resourceName: "vibes",         fileExtension: "caf"),
        KeisakuSound(id: "marimba",       name: "Marimba",         subtitle: "Warm wooden strike",         category: .bells,        resourceName: "marimba",       fileExtension: "caf"),
        KeisakuSound(id: "xylophone",     name: "Xylophone",       subtitle: "Clear wooden mallet",        category: .bells,        resourceName: "xylophone",     fileExtension: "caf"),
        KeisakuSound(id: "music_box",     name: "Music Box",       subtitle: "Delicate tine",              category: .bells,        resourceName: "music_box",     fileExtension: "caf"),
        KeisakuSound(id: "cymbal_ping",   name: "Cymbal Ping",     subtitle: "Delicate shimmer",           category: .bells,        resourceName: "cymbal_ping",   fileExtension: "caf"),
        KeisakuSound(id: "windchime",     name: "Windchime",       subtitle: "Gentle breeze",              category: .bells,        resourceName: "windchime",     fileExtension: "caf"),
        // Strings, Choir & Winds
        KeisakuSound(id: "strings",       name: "Warm Strings",    subtitle: "Sustained bow swell",        category: .stringsWinds, resourceName: "strings",       fileExtension: "caf"),
        KeisakuSound(id: "choir",         name: "Soft Choir",      subtitle: "Ethereal vocal pad",         category: .stringsWinds, resourceName: "choir",         fileExtension: "caf"),
        KeisakuSound(id: "pan_flute",     name: "Pan Flute",       subtitle: "Airy breath note",           category: .stringsWinds, resourceName: "pan_flute",     fileExtension: "caf"),
        KeisakuSound(id: "drone",         name: "Ambient Drone",   subtitle: "Continuous stillness",       category: .stringsWinds, resourceName: "drone",         fileExtension: "caf")
    ]

    /// All bundled built-in sounds (whose .caf exists in the app bundle) plus any extra `.caf` files placed into `Watchful/Sounds/`.
    static var allSounds: [KeisakuSound] {
        var list = builtIn.filter { $0.bundleURL != nil }
        var seen = Set(list.map(\.id))
        let excluded: Set<String> = ["silence"]

        let urls = (Bundle.main.urls(forResourcesWithExtension: "caf", subdirectory: "Sounds") ?? [])
            + (Bundle.main.urls(forResourcesWithExtension: "caf", subdirectory: nil) ?? [])

        var discovered: [KeisakuSound] = []
        for url in urls {
            let stem = url.deletingPathExtension().lastPathComponent
            guard !seen.contains(stem), !excluded.contains(stem) else { continue }
            seen.insert(stem)
            let pretty = stem
                .replacingOccurrences(of: "_", with: " ")
                .replacingOccurrences(of: "-", with: " ")
                .capitalized
            discovered.append(
                KeisakuSound(id: stem, name: pretty, subtitle: "Custom library sound", category: .custom, resourceName: stem, fileExtension: "caf")
            )
        }
        discovered.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        list.append(contentsOf: discovered)
        return list
    }

    static func groupedSounds() -> [(category: KeisakuSoundCategory, sounds: [KeisakuSound])] {
        let all = allSounds
        return KeisakuSoundCategory.allCases.compactMap { cat in
            let matches = all.filter { $0.category == cat }
            return matches.isEmpty ? nil : (cat, matches)
        }
    }

    static func lookup(_ id: String) -> KeisakuSound? {
        allSounds.first(where: { $0.id == id })
    }

    var bundleURL: URL? {
        Bundle.main.url(forResource: resourceName, withExtension: fileExtension, subdirectory: "Sounds")
            ?? Bundle.main.url(forResource: resourceName, withExtension: fileExtension)
    }
}

// MARK: - Polyphonic Multi-Instrument Musical Note Engine
// Maps 0...100 block/curve point heights onto a serene 10-note pentatonic scale,
// layering all selected instruments together at the pace controlled by Duration & Gap sliders.

@MainActor
final class KeisakuSoundPlayer {
    static let shared = KeisakuSoundPlayer()

    /// 10-step contemplative C-major pentatonic scale (in semitones relative to root sample).
    /// 0% = silent rest; 10%...100% map cleanly to indices 0...9.
    private static let pentatonicSemitones: [Float] = [
        -5, -3, 0, 2, 4, 7, 9, 12, 14, 16
    ]

    static func semitones(for level: Int) -> Float? {
        guard level > 0 else { return nil }
        let idx = max(0, min(pentatonicSemitones.count - 1, (level - 1) / 10))
        return pentatonicSemitones[idx]
    }

    private let engine = AVAudioEngine()
    private var voicePool: [(player: AVAudioPlayerNode, pitch: AVAudioUnitTimePitch)] = []
    private var nextVoiceIndex: Int = 0
    private var bufferCache: [String: AVAudioPCMBuffer] = [:]
    private var engineReady = false

    private var previewPlayer: AVAudioPlayer?
    private var strikeTask: Task<Void, Never>?
    private var objectTask: Task<Void, Never>?
    private var isObjectMuted: Bool = false

    private init() {}

    // MARK: - Engine Setup

    private func configureAudioSessionIfNeeded() {
        do {
            try AVAudioSession.sharedInstance().setCategory(
                .playback,
                mode: .default,
                options: [.mixWithOthers]
            )
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {}
    }

    private func ensureEngineRunning() {
        configureAudioSessionIfNeeded()
        if voicePool.isEmpty {
            let mainMixer = engine.mainMixerNode
            let poolSize = 12
            for _ in 0..<poolSize {
                let player = AVAudioPlayerNode()
                let pitch = AVAudioUnitTimePitch()
                engine.attach(player)
                engine.attach(pitch)
                engine.connect(player, to: pitch, format: nil)
                engine.connect(pitch, to: mainMixer, format: nil)
                voicePool.append((player, pitch))
            }
            engine.prepare()
        }
        if !engine.isRunning {
            do {
                try engine.start()
                engineReady = true
            } catch {
                engineReady = false
            }
        }
    }

    private func loadBuffer(for soundID: String) -> AVAudioPCMBuffer? {
        if let cached = bufferCache[soundID] { return cached }
        guard let url = KeisakuSound.lookup(soundID)?.bundleURL,
              let file = try? AVAudioFile(forReading: url) else {
            return nil
        }
        let format = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)
        guard frameCount > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return nil
        }
        do {
            try file.read(into: buffer)
            bufferCache[soundID] = buffer
            return buffer
        } catch {
            return nil
        }
    }

    // MARK: - Audition Preview

    func playPreview(soundID: String) {
        previewPlayer?.stop()
        previewPlayer = nil
        guard !soundID.isEmpty, let url = KeisakuSound.lookup(soundID)?.bundleURL else { return }
        configureAudioSessionIfNeeded()
        if let player = try? AVAudioPlayer(contentsOf: url) {
            player.volume = 0.85
            player.prepareToPlay()
            player.play()
            previewPlayer = player
        }
    }

    func stopPreview() {
        previewPlayer?.stop()
        previewPlayer = nil
    }

    // MARK: - Layered Note Trigger

    func triggerLayeredNote(soundIDs: [String], level: Int, volumeScale: Float = 1.0) {
        guard !soundIDs.isEmpty, let semis = Self.semitones(for: level) else { return }
        ensureEngineRunning()
        guard engineReady, !voicePool.isEmpty else { return }

        let activeIDs = soundIDs.filter { !$0.isEmpty }
        guard !activeIDs.isEmpty else { return }

        // Balanced gain so layering multiple instruments stays warm and never clips
        let perVoiceGain = min(0.95, (0.76 * volumeScale) / sqrt(Float(activeIDs.count)))
        let levelVelocity = 0.45 + 0.55 * (Float(min(100, max(10, level))) / 100.0)
        let finalVolume = perVoiceGain * levelVelocity

        for soundID in activeIDs {
            guard let buffer = loadBuffer(for: soundID) else { continue }
            let voice = voicePool[nextVoiceIndex % voicePool.count]
            nextVoiceIndex = (nextVoiceIndex + 1) % voicePool.count

            voice.player.stop()
            voice.pitch.pitch = semis * 100.0 // cents
            voice.player.volume = finalVolume
            voice.player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
            voice.player.play()
        }
    }

    // MARK: - Strike Musical Sequence (One-Shot Phrase Mapped to Strike Blocks)

    func playStrikeSequence(soundIDs: [String], cues: [Int], duration: TimeInterval, gap: TimeInterval) {
        strikeTask?.cancel()
        let activeIDs = soundIDs.filter { !$0.isEmpty }
        guard !activeIDs.isEmpty, !cues.isEmpty else { return }

        let stepSec = max(0.12, duration + max(0, gap))
        strikeTask = Task { @MainActor [weak self] in
            for (idx, level) in cues.enumerated() {
                guard !Task.isCancelled, let self else { return }
                self.triggerLayeredNote(soundIDs: activeIDs, level: level, volumeScale: 1.0)
                if idx < cues.count - 1 {
                    let nanos = UInt64(stepSec * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: nanos)
                }
            }
        }
    }

    // MARK: - Object Musical Loop (Continuous Phrase Mapped to Object Blocks / Curve Points)

    func startObjectSequence(
        soundIDs: [String],
        cues: [Int],
        duration: TimeInterval,
        gap: TimeInterval,
        isSmooth: Bool
    ) {
        stopObjectSequence()
        let activeIDs = soundIDs.filter { !$0.isEmpty }
        guard !activeIDs.isEmpty, !cues.isEmpty else { return }

        isObjectMuted = false
        let stepSec = max(0.14, isSmooth ? max(0.18, duration) : (duration + max(0, gap)))

        objectTask = Task { @MainActor [weak self] in
            var idx = 0
            while !Task.isCancelled {
                guard let self else { return }
                if !self.isObjectMuted {
                    let level = cues[idx % cues.count]
                    self.triggerLayeredNote(soundIDs: activeIDs, level: level, volumeScale: 0.72)
                }
                idx = (idx + 1) % cues.count
                let nanos = UInt64(stepSec * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
            }
        }
    }

    func setObjectSequenceMuted(_ muted: Bool) {
        isObjectMuted = muted
    }

    func stopObjectSequence() {
        objectTask?.cancel()
        objectTask = nil
        isObjectMuted = false
    }

    func stopAllSessionSounds() {
        strikeTask?.cancel()
        strikeTask = nil
        stopObjectSequence()
        for voice in voicePool {
            voice.player.stop()
        }
    }
}
