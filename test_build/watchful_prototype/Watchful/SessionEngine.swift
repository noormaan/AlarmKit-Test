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

    var objectEnabled: Bool
    var objectCues: [Int]
    var objectCueDuration: TimeInterval
    var objectCueGap: TimeInterval
    var objectIsSmooth: Bool

    /// One-shot burst duration of an Interval cue (gaps only between cues).
    var intervalBurstDuration: TimeInterval {
        guard !intervalCues.isEmpty else { return 0.1 }
        let d = max(0.1, intervalCueDuration)
        let g = max(0.1, intervalCueGap)
        return max(0.1, Double(intervalCues.count) * d + Double(max(0, intervalCues.count - 1)) * g)
    }

    /// Object runs at full intensity; when paired with Strikes it uses Smooth mode and
    /// fades smoothly to 0% before each strike (3s fade + 2s pause), then fades back in
    /// (2s pause + 3s fade) after the strike completes.
    var objectIntensityScale: Float {
        1.00
    }

    /// Paired mode (Strikes + Object) always runs Object in Smooth mode.
    var effectiveObjectIsSmooth: Bool {
        intervalEnabled ? true : objectIsSmooth
    }

    var objectLoopDuration: TimeInterval {
        max(0.2, Double(objectCues.count) * (max(0.1, objectCueDuration) + max(0.1, objectCueGap)))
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
        normalized.intervalCueGap = max(0.1, config.intervalCueGap)

        activeConfig = normalized
        cueCount = 0
        missedCueNotice = nil
        state = .running

        setScreenAwake(true)
        scheduleBlackout()
        beginPlayback(for: normalized)
    }

    func stop() {
        clearTimers()
        stopIntervalPlayhead()
        player.stop()
        state = .idle
        isDimmed = false
        missedCueNotice = nil
        cycleStart = nil
        nextStrikeDate = nil
        objectLoopStart = nil
        activeConfig = nil
        blackoutPaused = false
        setScreenAwake(false)
    }

    /// Plays a one-off sample of the Interval Haptic Editor pattern when idle.
    func previewIntervalPattern(cues: [Int], duration: TimeInterval, gap: TimeInterval, sharpness: Double = Cue.defaultSharpness) {
        guard state == .idle, !cues.isEmpty else { return }
        let safeD = max(0.1, duration)
        let safeG = max(0.1, gap)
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
        if state == .running && !blackoutPaused {
            setScreenAwake(true)
            scheduleBlackout()
        }
    }

    func setBlackoutPaused(_ paused: Bool) {
        blackoutPaused = paused
        if paused {
            blackoutTimer?.invalidate()
            blackoutTimer = nil
        } else if state == .running {
            scheduleBlackout()
        }
    }

    private func beginPlayback(for config: ZazenSessionConfig) {
        if config.objectEnabled {
            let startDate = Date()
            currentObjectDuckScale = 1.0
            objectLoopStart = startDate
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
        if config.intervalEnabled {
            // Wait the full defined interval before the first strike hits (never fire immediately on Start).
            let now = Date()
            let firstDelay = config.intervalSeconds
            cycleStart = now
            nextStrikeDate = now.addingTimeInterval(firstDelay)
            scheduleNextStrike(after: firstDelay)

            if config.objectEnabled {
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
            schedulePostStrikeDuckCycle(for: config, nextStrikeDelay: nextDelay)
        }

        player.playIntervalBurst(
            cues: config.intervalCues,
            duration: config.intervalCueDuration,
            gap: config.intervalCueGap,
            sharpness: Float(config.intervalSharpness)
        )
    }

    // MARK: - Paired Object Fade Envelope
    // 5s before strike: 3s fade 100% -> 0%, 2s silent pause, strike hits, 2s silent pause, 3s fade 0% -> 100%.

    private func scheduleInitialObjectFadeOut(strikeDelay: TimeInterval) {
        clearDuckTimers()
        let leadTime = Self.duckFadeDuration + Self.duckPauseDuration // 5.0s
        let fadeOutDelay = max(0, strikeDelay - leadTime)
        let fadeDuration = min(Self.duckFadeDuration, max(0.1, strikeDelay - Self.duckPauseDuration))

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

    private func schedulePostStrikeDuckCycle(for config: ZazenSessionConfig, nextStrikeDelay: TimeInterval) {
        clearDuckTimers()

        // Hold Object completely silent (0%) while the strike burst plays.
        currentObjectDuckScale = Self.duckedObjectScale
        player.setObjectDynamicIntensity(Self.duckedObjectScale)

        let burst = config.intervalBurstDuration
        let fadeDuration = Self.duckFadeDuration
        let pauseDuration = Self.duckPauseDuration

        // Wait 2s after the strike ends, then fade Object back in 0% -> 100% over 3s.
        let fadeInDelay = burst + pauseDuration
        let fadeIn = Timer(timeInterval: fadeInDelay, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                guard self.state == .running else { return }
                self.rampObjectDuck(to: 1.0, over: fadeDuration)
            }
        }
        RunLoop.main.add(fadeIn, forMode: .common)
        duckInTimer = fadeIn

        // 5s before the next strike hits (3s fade + 2s silent pause), fade Object down 100% -> 0%.
        let fadeOutDelay = max(fadeInDelay + fadeDuration, nextStrikeDelay - (fadeDuration + pauseDuration))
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
        let timer = Timer(timeInterval: 10, repeats: false) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                guard self.state == .running else { return }
                self.isDimmed = true
                self.setScreenAwake(true)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        blackoutTimer = timer
    }

    // MARK: - Keep awake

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
                self.isDimmed = false
                self.setScreenAwake(false)
                if self.isIntervalActive {
                    self.missedCueNotice = "Paused after \(self.cueCount) strike(s) — iPhone stops haptics when the app is not on screen."
                } else {
                    self.missedCueNotice = "Paused — iPhone stops haptics when the app is not on screen."
                }
            }
        }

        let active = center.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                guard self.state == .paused, let config = self.activeConfig else { return }

                self.player.restart()
                self.state = .running
                self.setScreenAwake(true)
                self.scheduleBlackout()
                self.beginPlayback(for: config)
            }
        }

        stateObservers = [resign, background, active]
    }
}
