import Combine
import Foundation
import UIKit

/// Configuration captured at the start of a Zazen session.
struct ZazenSessionConfig {
    var intervalEnabled: Bool
    var intervalSeconds: TimeInterval
    var intervalCueDuration: TimeInterval
    var intervalIntensity: Double
    var intervalSharpness: Double

    var objectEnabled: Bool
    var objectCues: [Int]
    var objectCueDuration: TimeInterval
    var objectCueGap: TimeInterval
    var objectIsSmooth: Bool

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

    /// Read by views to derive countdown / playhead without per-frame engine publishes.
    private(set) var cycleStart: Date?
    private(set) var objectLoopStart: Date?
    private(set) var activeConfig: ZazenSessionConfig?

    var currentInterval: TimeInterval { activeConfig?.intervalSeconds ?? 60 }
    var currentCueDuration: TimeInterval { activeConfig?.intervalCueDuration ?? Cue.defaultDuration }
    var isIntervalActive: Bool { activeConfig?.intervalEnabled ?? false }
    var isObjectActive: Bool { activeConfig?.objectEnabled ?? false }

    private let player = HapticPlayer()
    private var cueTimer: Timer?
    private var blackoutTimer: Timer?
    private var stateObservers: [NSObjectProtocol] = []
    private var blackoutPaused = false

    var isSupported: Bool { player.isSupported }

    private var cycle: TimeInterval { currentCueDuration + currentInterval }

    init() {
        observeAppLifecycle()
    }

    deinit {
        stateObservers.forEach(NotificationCenter.default.removeObserver)
        cueTimer?.invalidate()
        blackoutTimer?.invalidate()
    }

    // MARK: - Control

    func start(config: ZazenSessionConfig) {
        guard state == .idle else { return }
        guard config.intervalEnabled || config.objectEnabled else { return }

        var normalized = config
        normalized.intervalSeconds = max(1, config.intervalSeconds)
        normalized.intervalCueDuration = max(0.1, config.intervalCueDuration)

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

    /// Plays a one-off sample haptic so the user can feel Duration adjustments immediately.
    func previewCue(intensity: Double, sharpness: Double, duration: TimeInterval) {
        guard state == .idle else { return }
        player.play(
            intensity: Float(intensity),
            sharpness: Float(sharpness),
            duration: max(0.1, duration)
        )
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
        player.play(
            intensity: Float(config.intervalIntensity),
            sharpness: Float(config.intervalSharpness),
            duration: config.intervalCueDuration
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
                self.player.stop()
                self.isDimmed = false
                self.setScreenAwake(false)
                if self.isIntervalActive {
                    self.missedCueNotice = "Paused after \(self.cueCount) cue(s) — iPhone stops haptics when the app is not on screen."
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
