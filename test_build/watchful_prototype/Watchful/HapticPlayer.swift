import CoreHaptics
import Foundation

/// Owns the `CHHapticEngine` and plays both Interval cues and looping Object patterns.
///
/// The system tears the engine down whenever the app leaves the foreground, so it is
/// rebuilt lazily before each play. Both players share the same engine so Interval (100%)
/// and Object (50% when paired) can run cleanly together.
@MainActor
final class HapticPlayer {
    private var engine: CHHapticEngine?
    private var intervalPlayer: CHHapticPatternPlayer?
    private var objectPlayer: CHHapticAdvancedPatternPlayer?
    private(set) var isSupported = false
    private(set) var lastError: String?
    /// Invoked on the main actor if iOS resets Core Haptics mid-session (e.g. phone call / audio interruption).
    var onEngineReset: (() -> Void)?

    init() {
        isSupported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    }

    /// Plays a one-shot Interval cue burst (Sharp-only, 1...10 cues).
    func playIntervalBurst(
        cues: [Int],
        duration: TimeInterval,
        gap: TimeInterval,
        sharpness: Float = Float(Cue.defaultSharpness)
    ) {
        guard isSupported else { return }

        ensureEngine()
        guard let engine else { return }

        do {
            guard let hapticPattern = try Cue.makeIntervalBurstPattern(
                cues: cues,
                duration: duration,
                gap: gap,
                sharpness: sharpness
            ) else {
                return
            }
            let newPlayer = try engine.makePlayer(with: hapticPattern)
            intervalPlayer = newPlayer
            try newPlayer.start(atTime: CHHapticTimeImmediate)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Starts a hardware-looped Object pattern (`CHHapticAdvancedPatternPlayer.loopEnabled = true`).
    func startObjectLoop(
        cues: [Int],
        duration: TimeInterval,
        gap: TimeInterval,
        isSmooth: Bool,
        intensityScale: Float,
        initialDynamicScale: Float = 1.0
    ) {
        guard isSupported else { return }
        stopObjectLoop()

        ensureEngine()
        guard let engine else { return }

        do {
            guard let pattern = try Cue.makeObjectLoopPattern(
                cues: cues,
                duration: duration,
                gap: gap,
                isSmooth: isSmooth,
                intensityScale: intensityScale
            ) else {
                return
            }
            let totalLoop = Double(cues.count) * (max(0.1, duration) + max(0.1, gap))
            let advPlayer = try engine.makeAdvancedPlayer(with: pattern)
            advPlayer.loopEnabled = true
            advPlayer.loopEnd = totalLoop
            objectPlayer = advPlayer
            try advPlayer.start(atTime: CHHapticTimeImmediate)
            if initialDynamicScale < 0.999 {
                setObjectDynamicIntensity(initialDynamicScale)
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Dynamically scales the running Object loop intensity (0.0...1.0) for smooth ducking fades.
    func setObjectDynamicIntensity(_ scale: Float) {
        guard let objectPlayer else { return }
        let clamped = max(0.0, min(1.0, scale))
        let param = CHHapticDynamicParameter(
            parameterID: .hapticIntensityControl,
            value: clamped,
            relativeTime: 0
        )
        try? objectPlayer.sendParameters([param], atTime: CHHapticTimeImmediate)
    }

    func stopObjectLoop() {
        try? objectPlayer?.stop(atTime: CHHapticTimeImmediate)
        objectPlayer = nil
    }

    /// Stops only the in-flight interval cue, leaving the engine alive.
    func stopPattern() {
        try? intervalPlayer?.cancel()
        intervalPlayer = nil
    }

    /// Stops both Interval and Object players when a session ends or backgrounds.
    func stop() {
        stopPattern()
        stopObjectLoop()
    }

    /// Called when returning to the foreground: the engine is dead after suspension.
    func restart() {
        stop()
        engine?.stop(completionHandler: nil)
        engine = nil
        ensureEngine()
    }

    deinit {
        engine?.stop(completionHandler: nil)
    }

    private func ensureEngine() {
        if engine != nil { return }

        do {
            let newEngine = try CHHapticEngine()
            newEngine.playsHapticsOnly = true
            newEngine.isMutedForHaptics = false
            newEngine.stoppedHandler = { [weak self] _ in
                DispatchQueue.main.async {
                    self?.engine = nil
                    self?.intervalPlayer = nil
                    self?.objectPlayer = nil
                }
            }
            newEngine.resetHandler = { [weak self] in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.engine = nil
                    self.intervalPlayer = nil
                    self.objectPlayer = nil
                    self.ensureEngine()
                    self.onEngineReset?()
                }
            }
            try newEngine.start()
            engine = newEngine
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            engine = nil
        }
    }
}
