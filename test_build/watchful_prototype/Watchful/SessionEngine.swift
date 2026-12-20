import Combine
import Foundation
import UIKit

/// Configuration captured at the start of a Zazen session.
struct ZazenSessionConfig {
    var intervalEnabled: Bool
    var intervalSeconds: TimeInterval
    var intervalCues: [Int]
    var intervalCueDuration: TimeInterval
    var intervalCueGap: TimeInterval
    var intervalSharpness: Double
    var intervalOutputMode: KeisakuOutputMode = .haptic
    var intervalSoundIDs: [String] = []

    var objectEnabled: Bool
    var objectCues: [Int]
    var objectCueDuration: TimeInterval
    var objectCueGap: TimeInterval
    var objectIsSmooth: Bool
    var objectOutputMode: KeisakuOutputMode = .haptic
    var objectSoundIDs: [String] = []

    /// One-shot burst duration of an Interval cue (gaps only between cues).
    var intervalBurstDuration: TimeInterval {
        guard !intervalCues.isEmpty else { return 0.1 }
        let d = max(0.1, intervalCueDuration)
        let g = max(0.0, intervalCueGap)
        return max(0.1, Double(intervalCues.count) * d + Double(max(0, intervalCues.count - 1)) * g)
    }

    /// Object always runs at full intensity. When paired with Strikes, no strike haptic fires;
    /// instead Object silences for `intervalBurstDuration` (with 3s fade in/out in Smooth mode,
    /// or instant stop/restart in Sharp mode).
    var objectIntensityScale: Float {
        1.00
    }

    var effectiveObjectIsSmooth: Bool {
        objectIsSmooth
    }

    var objectLoopDuration: TimeInterval {
        max(0.2, Double(objectCues.count) * (max(0.1, objectCueDuration) + max(0.0, objectCueGap)))
    }
}

/// Runs a Zazen haptic session (Interval, Object, or both together), holds the screen
/// awake via `isIdleTimerDisabled`, and blacks it out after 10 s of no touch.
@MainActor
final class SessionEngine: ObservableObject {
    enum State {
        case idle
        case running
        case paused   // app is in the background; haptics cannot fire
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var isDimmed = false
    @Published private(set) var cueCount = 0
    @Published private(set) var missedCueNotice: String?
    @Published private(set) var intervalPlayheadStart: Date?
    @Published private(set) var intervalPlayheadDuration: TimeInterval = 0

    /// Read by views to derive countdown / playhead without per-frame engine publishes.
    private(set) var cycleStart: Date?
    private(set) var nextStrikeDate: Date?
    private(set) var objectLoopStart: Date?
    private(set) var activeConfig: ZazenSessionConfig?

    var currentInterval: TimeInterval { activeConfig?.intervalSeconds ?? 60 }
    var currentCueDuration: TimeInterval { activeConfig?.intervalBurstDuration ?? Cue.defaultDuration }
    var isIntervalActive: Bool { activeConfig?.intervalEnabled ?? false }
    var isObjectActive: Bool { activeConfig?.objectEnabled ?? false }

    private static let duckedObjectScale: Float = 0.0
    private static let duckFadeDuration: TimeInterval = 3.0
    private static let duckPauseDuration: TimeInterval = 2.0
    private static let duckRampStepInterval: TimeInterval = 0.05

    private let player = HapticPlayer()
    private var cueTimer: Timer?
    private var blackoutTimer: Timer?
    private var playheadEndTimer: Timer?
    private var duckInTimer: Timer?
    private var duckOutTimer: Timer?
    private var duckRampTimer: Timer?
    private var currentObjectDuckScale: Float = 1.0
    private var stateObservers: [NSObjectProtocol] = []
    private var blackoutPaused = false

    var isSupported: Bool { player.isSupported }

    private var cycle: TimeInterval { currentCueDuration + currentInterval }

    init() {
        player.onEngineReset = { [weak self] in
            guard let self, self.state == .running, let config = self.activeConfig, config.objectEnabled else { return }
            let restartDate = Date()
            self.objectLoopStart = restartDate
            self.player.startObjectLoop(
                cues: config.objectCues,
                duration: config.objectCueDuration,
                gap: config.objectCueGap,
                isSmooth: config.effectiveObjectIsSmooth,
                intensityScale: config.objectIntensityScale,
                loopStart: restartDate,
                initialDynamicScale: self.currentObjectDuckScale
            )
        }
        observeAppLifecycle()
    }

    deinit {
        stateObservers.forEach(NotificationCenter.default.removeObserver)
        cueTimer?.invalidate()
        blackoutTimer?.invalidate()
        playheadEndTimer?.invalidate()
        duckInTimer?.invalidate()
        duckOutTimer?.invalidate()
        duckRampTimer?.invalidate()
    }

    // MARK: - Control

    func start(config: ZazenSessionConfig) {
        guard state == .idle else { return }
        guard config.intervalEnabled || config.objectEnabled else { return }

        stopIntervalPlayhead()

        var normalized = config
        let minInterval: TimeInterval = (config.intervalEnabled && config.objectEnabled) ? 60 : 1
        normalized.intervalSeconds = max(minInterval, config.intervalSeconds)
        normalized.intervalCueDuration = max(0.1, config.intervalCueDuration)
        normalized.intervalCueGap = max(0.0, config.intervalCueGap)

        activeConfig = normalized
        cueCount = 0
        missedCueNotice = nil
        state = .running

        syncScreenAwake()
        if !blackoutPaused {
            scheduleBlackout()
        }
        beginPlayback(for: normalized)
    }

    func stop() {
        clearTimers()
        stopIntervalPlayhead()
        player.stop()
        KeisakuSoundPlayer.shared.stopAllSessionSounds()
        state = .idle
        isDimmed = false
        missedCueNotice = nil
        cycleStart = nil
        nextStrikeDate = nil
        objectLoopStart = nil
        activeConfig = nil
        syncScreenAwake()
    }

    /// Plays a one-off sample of the Interval Haptic Editor pattern when idle.
    func previewIntervalPattern(cues: [Int], duration: TimeInterval, gap: TimeInterval, sharpness: Double = Cue.defaultSharpness) {
        guard state == .idle, !cues.isEmpty else { return }
        let safeD = max(0.1, duration)
        let safeG = max(0.0, gap)
        let burst = max(0.1, Double(cues.count) * safeD + Double(max(0, cues.count - 1)) * safeG)

        player.stopPattern()
        startIntervalPlayhead(duration: burst)
        player.playIntervalBurst(
            cues: cues,
            duration: safeD,
            gap: safeG,
            sharpness: Float(sharpness)
        )
    }

    private func startIntervalPlayhead(duration burst: TimeInterval) {
        playheadEndTimer?.invalidate()
        intervalPlayheadStart = Date()
        intervalPlayheadDuration = burst

        let timer = Timer(timeInterval: burst + 0.05, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.intervalPlayheadStart = nil
                self.intervalPlayheadDuration = 0
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        playheadEndTimer = timer
    }

    private func stopIntervalPlayhead() {
        playheadEndTimer?.invalidate()
        playheadEndTimer = nil
        intervalPlayheadStart = nil
        intervalPlayheadDuration = 0
    }

    func noteInteraction() {
        if isDimmed {
            isDimmed = false
        }
        syncScreenAwake()
        if state == .running && !blackoutPaused {
            scheduleBlackout()
        }
    }

    func setBlackoutPaused(_ paused: Bool) {
        blackoutPaused = paused
        if paused {
            blackoutTimer?.invalidate()
            blackoutTimer = nil
            if isDimmed {
                isDimmed = false
            }
        } else if state == .running {
            scheduleBlackout()
        }
        syncScreenAwake()
    }

    private func beginPlayback(for config: ZazenSessionConfig) {
        if config.objectEnabled {
            let startDate = Date()
            currentObjectDuckScale = 1.0
            objectLoopStart = startDate
            if config.objectOutputMode == .sound {
                KeisakuSoundPlayer.shared.startObjectSequence(
                    soundIDs: config.objectSoundIDs,
                    cues: config.objectCues,
                    duration: config.objectCueDuration,
                    gap: config.objectCueGap,
                    isSmooth: config.effectiveObjectIsSmooth
                )
            } else {
                player.startObjectLoop(
                    cues: config.objectCues,
                    duration: config.objectCueDuration,
                    gap: config.objectCueGap,
                    isSmooth: config.effectiveObjectIsSmooth,
                    intensityScale: config.objectIntensityScale,
                    loopStart: startDate,
                    initialDynamicScale: 1.0
                )
            }
        }
        if config.intervalEnabled {
            // Wait the full defined interval before the first strike / silence window.
            let now = Date()
            let firstDelay = config.intervalSeconds
            cycleStart = now
            nextStrikeDate = now.addingTimeInterval(firstDelay)
            scheduleNextStrike(after: firstDelay)

            if config.objectEnabled && config.effectiveObjectIsSmooth {
                scheduleInitialObjectFadeOut(strikeDelay: firstDelay)
            }
        }
    }

    private func clearTimers() {
        cueTimer?.invalidate(); cueTimer = nil
        blackoutTimer?.invalidate(); blackoutTimer = nil
        clearDuckTimers()
        currentObjectDuckScale = 1.0
    }

    private func clearDuckTimers() {
        duckInTimer?.invalidate(); duckInTimer = nil
        duckOutTimer?.invalidate(); duckOutTimer = nil
        duckRampTimer?.invalidate(); duckRampTimer = nil
    }

    // MARK: - Strikes Scheduling

    private func scheduleNextStrike(after delay: TimeInterval) {
        cueTimer?.invalidate()
        let timer = Timer(timeInterval: max(0.1, delay), repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.fireIntervalCue() }
        }
        RunLoop.main.add(timer, forMode: .common)
        cueTimer = timer
    }

    private func fireIntervalCue() {
        guard state == .running, let config = activeConfig, config.intervalEnabled else { return }

        let now = Date()
        let nextDelay = config.intervalBurstDuration + config.intervalSeconds
        cueCount += 1
        cycleStart = now
        nextStrikeDate = now.addingTimeInterval(nextDelay)
        startIntervalPlayhead(duration: config.intervalBurstDuration)

        scheduleNextStrike(after: nextDelay)

        if config.objectEnabled {
            // Paired mode: no strike haptic fires; silence Object for Total Duration of Strikes.
            if config.objectOutputMode == .sound {
                KeisakuSoundPlayer.shared.setObjectSequenceMuted(true)
                let silenceDur = config.intervalBurstDuration
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(max(0.1, silenceDur) * 1_000_000_000))
                    guard let self, self.state == .running else { return }
                    KeisakuSoundPlayer.shared.setObjectSequenceMuted(false)
                }
            } else {
                schedulePairedObjectSilence(for: config, nextStrikeDelay: nextDelay)
            }
        } else {
            if config.intervalOutputMode == .sound {
                KeisakuSoundPlayer.shared.playStrikeSequence(
                    soundIDs: config.intervalSoundIDs,
                    cues: config.intervalCues,
                    duration: config.intervalCueDuration,
                    gap: config.intervalCueGap
                )
            } else {
                player.playIntervalBurst(
                    cues: config.intervalCues,
                    duration: config.intervalCueDuration,
                    gap: config.intervalCueGap,
                    sharpness: Float(config.intervalSharpness)
                )
            }
        }
    }

    // MARK: - Paired Object Silence Window
    // Sharp: instant stop for `intervalBurstDuration`, then instant restart.
    // Smooth: 3s fade-out -> silent for `intervalBurstDuration` -> 3s fade-in.

    private func scheduleInitialObjectFadeOut(strikeDelay: TimeInterval) {
        clearDuckTimers()
        let fadeDuration = min(Self.duckFadeDuration, max(0.1, strikeDelay))
        let fadeOutDelay = max(0, strikeDelay - fadeDuration)

        let fadeOut = Timer(timeInterval: fadeOutDelay, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                guard self.state == .running else { return }
                self.rampObjectDuck(to: Self.duckedObjectScale, over: fadeDuration)
            }
        }
        RunLoop.main.add(fadeOut, forMode: .common)
        duckOutTimer = fadeOut
    }

    private func schedulePairedObjectSilence(for config: ZazenSessionConfig, nextStrikeDelay: TimeInterval) {
        clearDuckTimers()

        // Hold Object completely silent (0% / hardware-muted) for Total Duration of Strikes.
        currentObjectDuckScale = Self.duckedObjectScale
        player.setObjectDynamicIntensity(Self.duckedObjectScale)

        let silenceDuration = config.intervalBurstDuration
        let isSmooth = config.effectiveObjectIsSmooth
        let fadeDuration = Self.duckFadeDuration

        // After Total Duration elapses, resume Object (gradual 3s fade-in for Smooth, instant for Sharp).
        let resumeTimer = Timer(timeInterval: silenceDuration, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                guard self.state == .running else { return }
                if isSmooth {
                    self.rampObjectDuck(to: 1.0, over: fadeDuration)
                } else {
                    self.currentObjectDuckScale = 1.0
                    self.player.setObjectDynamicIntensity(1.0)
                }
            }
        }
        RunLoop.main.add(resumeTimer, forMode: .common)
        duckInTimer = resumeTimer

        // For Smooth mode only, begin a 3s fade-out 3s before the next silence window starts.
        if isSmooth {
            let fadeOutDelay = max(silenceDuration + fadeDuration, nextStrikeDelay - fadeDuration)
            let fadeOut = Timer(timeInterval: fadeOutDelay, repeats: false) { [weak self] _ in
                guard let self else { return }
                Task { @MainActor in
                    guard self.state == .running else { return }
                    self.rampObjectDuck(to: Self.duckedObjectScale, over: fadeDuration)
                }
            }
            RunLoop.main.add(fadeOut, forMode: .common)
            duckOutTimer = fadeOut
        }
    }

    private func rampObjectDuck(to target: Float, over duration: TimeInterval) {
        duckRampTimer?.invalidate()
        duckRampTimer = nil

        let startScale = currentObjectDuckScale
        guard duration > 0.05, abs(target - startScale) > 0.001 else {
            currentObjectDuckScale = target
            player.setObjectDynamicIntensity(target)
            return
        }

        let startTime = Date()
        let timer = Timer(timeInterval: Self.duckRampStepInterval, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            Task { @MainActor in
                guard self.state == .running else {
                    self.duckRampTimer?.invalidate()
                    self.duckRampTimer = nil
                    return
                }
                let elapsed = Date().timeIntervalSince(startTime)
                let progress = min(1.0, max(0.0, elapsed / duration))
                // Smooth cosine ease-in-out for an organic slide.
                let eased = Float(0.5 - 0.5 * cos(Double.pi * progress))
                let value = startScale + (target - startScale) * eased
                self.currentObjectDuckScale = value
                self.player.setObjectDynamicIntensity(value)

                if progress >= 1.0 {
                    self.duckRampTimer?.invalidate()
                    self.duckRampTimer = nil
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        duckRampTimer = timer
    }

    // MARK: - Blackout

    private func scheduleBlackout() {
        blackoutTimer?.invalidate()
        blackoutTimer = nil
        guard !blackoutPaused else { return }
        let timer = Timer(timeInterval: 10, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                guard self.state == .running, !self.blackoutPaused else { return }
                self.isDimmed = true
                self.syncScreenAwake()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        blackoutTimer = timer
    }

    // MARK: - Keep awake

    /// Keep iPhone awake whenever Zazen is running OR when viewing any non-Zazen screen.
    private func syncScreenAwake() {
        setScreenAwake(state == .running || blackoutPaused)
    }

    private func setScreenAwake(_ awake: Bool) {
        guard UIApplication.shared.isIdleTimerDisabled != awake else { return }
        UIApplication.shared.isIdleTimerDisabled = awake
    }

    // MARK: - Lifecycle

    private func observeAppLifecycle() {
        let center = NotificationCenter.default

        let resign = center.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.player.stopPattern() }
        }

        let background = center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                guard self.state == .running else { return }
                self.state = .paused
                self.clearTimers()
                self.stopIntervalPlayhead()
                self.player.stop()
                KeisakuSoundPlayer.shared.stopAllSessionSounds()
                self.isDimmed = false
                self.setScreenAwake(false)
                if self.isIntervalActive {
                    self.missedCueNotice = "Paused after \(self.cueCount) strike(s) — iPhone stops haptics when the app is not on screen."
                } else {
                    self.missedCueNotice = "Paused — iPhone stops haptics when the app is not on screen."
                }

                // Automatically resume Zen bells while the app is in the background.
                // Guard with a background task so AlarmKit finishes scheduling before iOS suspends.
                var bgTask: UIBackgroundTaskIdentifier = .invalid
                bgTask = UIApplication.shared.beginBackgroundTask(withName: "KeisakuResumeZenOnBackground") {
                    if bgTask != .invalid {
                        UIApplication.shared.endBackgroundTask(bgTask)
                        bgTask = .invalid
                    }
                }
                await ZenManager.shared.resumeFromZazen()
                if bgTask != .invalid {
                    UIApplication.shared.endBackgroundTask(bgTask)
                    bgTask = .invalid
                }
            }
        }

        let active = center.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                guard self.state == .paused, let config = self.activeConfig else {
                    self.syncScreenAwake()
                    return
                }

                // Re-pause Zen while Zazen resumes in the foreground.
                ZenManager.shared.pauseForZazen()
                self.player.restart()
                self.state = .running
                self.syncScreenAwake()
                if !self.blackoutPaused {
                    self.scheduleBlackout()
                }
                self.beginPlayback(for: config)
            }
        }

        stateObservers = [resign, background, active]
    }
}
