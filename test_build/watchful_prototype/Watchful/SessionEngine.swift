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

    /// When both Interval and Object run together, Object scales to 50% intensity so
    /// 100% Interval cues stand out clearly.
    var objectIntensityScale: Float {
        intervalEnabled ? 0.50 : 1.00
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
    private(set) var objectLoopStart: Date?
    private(set) var activeConfig: ZazenSessionConfig?

    var currentInterval: TimeInterval { activeConfig?.intervalSeconds ?? 60 }
    var currentCueDuration: TimeInterval { activeConfig?.intervalBurstDuration ?? Cue.defaultDuration }
    var isIntervalActive: Bool { activeConfig?.intervalEnabled ?? false }
    var isObjectActive: Bool { activeConfig?.objectEnabled ?? false }

    private let player = HapticPlayer()
    private var cueTimer: Timer?
    private var blackoutTimer: Timer?
    private var playheadEndTimer: Timer?
    private var stateObservers: [NSObjectProtocol] = []
    private var blackoutPaused = false

    var isSupported: Bool { player.isSupported }

    private var cycle: TimeInterval { currentCueDuration + currentInterval }

    init() {
        player.onEngineReset = { [weak self] in
            guard let self, self.state == .running, let config = self.activeConfig, config.objectEnabled else { return }
            self.objectLoopStart = Date()
            self.player.startObjectLoop(
                cues: config.objectCues,
                duration: config.objectCueDuration,
                gap: config.objectCueGap,
                isSmooth: config.objectIsSmooth,
                intensityScale: config.objectIntensityScale
            )
        }
        observeAppLifecycle()
    }

    deinit {
        stateObservers.forEach(NotificationCenter.default.removeObserver)
        cueTimer?.invalidate()
        blackoutTimer?.invalidate()
        playheadEndTimer?.invalidate()
    }

    // MARK: - Control

    func start(config: ZazenSessionConfig) {
        guard state == .idle else { return }
        guard config.intervalEnabled || config.objectEnabled else { return }

        stopIntervalPlayhead()

        var normalized = config
        normalized.intervalSeconds = max(1, config.intervalSeconds)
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
            objectLoopStart = Date()
            player.startObjectLoop(
                cues: config.objectCues,
                duration: config.objectCueDuration,
                gap: config.objectCueGap,
                isSmooth: config.objectIsSmooth,
                intensityScale: config.objectIntensityScale
            )
        }
        if config.intervalEnabled {
            startCueTimer()
            fireIntervalCue()
        }
    }

    private func clearTimers() {
        cueTimer?.invalidate(); cueTimer = nil
        blackoutTimer?.invalidate(); blackoutTimer = nil
    }

    // MARK: - Interval Cue Scheduling

    private func startCueTimer() {
        cueTimer?.invalidate()
        let timer = Timer(timeInterval: cycle, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.fireIntervalCue() }
        }
        RunLoop.main.add(timer, forMode: .common)
        cueTimer = timer
    }

    private func fireIntervalCue() {
        guard state == .running, let config = activeConfig, config.intervalEnabled else { return }

        cueCount += 1
        cycleStart = Date()
        startIntervalPlayhead(duration: config.intervalBurstDuration)
        player.playIntervalBurst(
            cues: config.intervalCues,
            duration: config.intervalCueDuration,
            gap: config.intervalCueGap,
            sharpness: Float(config.intervalSharpness)
        )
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
