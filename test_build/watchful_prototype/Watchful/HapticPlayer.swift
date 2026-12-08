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

    // Live Smooth-mode driver (avoids CHHapticParameterCurve overriding sendParameters fade-outs)
    private var smoothDriverTimer: Timer?
    private var isDrivingSmooth = false
    private var smoothCues: [Int] = []
    private var smoothLoopDuration: TimeInterval = 1.0
    private var smoothLoopStart: Date = Date()
    private var smoothIntensityScale: Float = 1.0
    private var objectDynamicScale: Float = 1.0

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
        loopStart: Date = Date(),
        initialDynamicScale: Float = 1.0
    ) {
        guard isSupported else { return }
        stopObjectLoop()

        ensureEngine()
        guard let engine else { return }

        let totalLoop = max(0.2, Double(cues.count) * (max(0.1, duration) + max(0.1, gap)))
        objectDynamicScale = max(0.0, min(1.0, initialDynamicScale))

        do {
            if isSmooth {
                guard cues.contains(where: { $0 > 0 }) else { return }
                let carrierDuration: TimeInterval = 20.0
                let pattern = try Cue.makeSmoothCarrierPattern(duration: carrierDuration)
                let advPlayer = try engine.makeAdvancedPlayer(with: pattern)
                advPlayer.loopEnabled = true
                advPlayer.loopEnd = carrierDuration
                objectPlayer = advPlayer

                isDrivingSmooth = true
                smoothCues = cues
                smoothLoopDuration = totalLoop
                smoothLoopStart = loopStart
                smoothIntensityScale = max(0.0, min(1.0, intensityScale))

                try advPlayer.start(atTime: CHHapticTimeImmediate)
                applySmoothSample(at: Date())
                startSmoothDriver()
                lastError = nil
            } else {
                guard let pattern = try Cue.makeObjectLoopPattern(
                    cues: cues,
                    duration: duration,
                    gap: gap,
                    isSmooth: false,
                    intensityScale: intensityScale
                ) else {
                    return
                }
                let advPlayer = try engine.makeAdvancedPlayer(with: pattern)
                advPlayer.loopEnabled = true
                advPlayer.loopEnd = totalLoop
                objectPlayer = advPlayer
                isDrivingSmooth = false
                try advPlayer.start(atTime: CHHapticTimeImmediate)
                if objectDynamicScale < 0.999 {
                    setObjectDynamicIntensity(objectDynamicScale)
                }
                lastError = nil
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Dynamically scales the running Object loop intensity (0.0...1.0) for smooth ducking fades.
    func setObjectDynamicIntensity(_ scale: Float) {
        let clamped = max(0.0, min(1.0, scale))
        objectDynamicScale = clamped
        guard let objectPlayer else { return }

        if isDrivingSmooth {
            applySmoothSample(at: Date())
        } else {
            objectPlayer.isMuted = clamped <= 0.001
            let param = CHHapticDynamicParameter(
                parameterID: .hapticIntensityControl,
                value: clamped,
                relativeTime: 0
            )
            try? objectPlayer.sendParameters([param], atTime: CHHapticTimeImmediate)
        }
    }

    private func startSmoothDriver() {
        smoothDriverTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.applySmoothSample(at: Date())
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        smoothDriverTimer = timer
    }

    private func applySmoothSample(at now: Date) {
        guard isDrivingSmooth, let objectPlayer else { return }

        if objectDynamicScale <= 0.001 {
            if !objectPlayer.isMuted {
                let zero = CHHapticDynamicParameter(
                    parameterID: .hapticIntensityControl,
                    value: 0.0,
                    relativeTime: 0
                )
                try? objectPlayer.sendParameters([zero], atTime: CHHapticTimeImmediate)
                objectPlayer.isMuted = true
            }
            return
        }

        let elapsed = max(0.0, now.timeIntervalSince(smoothLoopStart))
        let phase = (elapsed.truncatingRemainder(dividingBy: smoothLoopDuration)) / smoothLoopDuration
        let curveLevel = Cue.sampleSmoothCurve(cues: smoothCues, loopPhase: phase)
        let finalLevel = max(0.0, min(1.0, curveLevel * smoothIntensityScale * objectDynamicScale))

        if finalLevel <= 0.002 {
            if !objectPlayer.isMuted {
                let zero = CHHapticDynamicParameter(
                    parameterID: .hapticIntensityControl,
                    value: 0.0,
                    relativeTime: 0
                )
                try? objectPlayer.sendParameters([zero], atTime: CHHapticTimeImmediate)
                objectPlayer.isMuted = true
            }
        } else {
            if objectPlayer.isMuted {
                objectPlayer.isMuted = false
            }
            let param = CHHapticDynamicParameter(
                parameterID: .hapticIntensityControl,
                value: finalLevel,
                relativeTime: 0
            )
            try? objectPlayer.sendParameters([param], atTime: CHHapticTimeImmediate)
        }
    }

    func stopObjectLoop() {
        smoothDriverTimer?.invalidate()
        smoothDriverTimer = nil
        isDrivingSmooth = false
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
        smoothDriverTimer?.invalidate()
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
                    guard let self else { return }
                    self.smoothDriverTimer?.invalidate()
                    self.smoothDriverTimer = nil
                    self.isDrivingSmooth = false
                    self.engine = nil
                    self.intervalPlayer = nil
                    self.objectPlayer = nil
                }
            }
            newEngine.resetHandler = { [weak self] in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.smoothDriverTimer?.invalidate()
                    self.smoothDriverTimer = nil
                    self.isDrivingSmooth = false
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
