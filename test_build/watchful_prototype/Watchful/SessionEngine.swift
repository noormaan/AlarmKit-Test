import Foundation
import Combine
import UIKit

/// Runs a haptic session: plays the cue at a fixed interval, and blacks the
/// screen out after 10 s of no interaction.
///
/// **Cycle timing.** One cycle = the 1 s cue plus the user's interval, so cue *n+1* begins
/// `interval + 1 s` after cue *n* began. Because that is a constant, it is driven by a
/// single repeating timer. An earlier version chained each cue off the previous cue's
/// completion callback; that was fragile, because any code path that cancelled the
/// callback silently ended the schedule while the UI still claimed to be running.
///
/// **Screen awake.** The screen is held awake for the whole session via
/// `isIdleTimerDisabled`. Without it the phone auto-locks, iOS suspends the app, and
/// haptics stop — they cannot fire in the background. The blackout is a power
/// optimisation layered on top, not a replacement for this.
/// `@MainActor` because every piece of state here drives SwiftUI, and all the `UIApplication`
/// properties it touches (notably `isIdleTimerDisabled`) are main-actor isolated.
@MainActor
final class SessionEngine: ObservableObject {
    enum State {
        case idle
        case running
        case paused   // app is in the background; cues cannot fire
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var isDimmed = false
    @Published private(set) var cueCount = 0

    /// Set when a session was interrupted, so the UI can be honest about what was missed.
    @Published private(set) var missedCueNotice: String?

    /// Read by the status view to derive its own countdown. Deliberately *not* `@Published`:
    /// a per-second engine-wide publish rebuilt the whole form — wheel pickers included —
    /// and made them stop responding mid-scroll.
    private(set) var cycleStart: Date?
    private(set) var currentInterval: TimeInterval = 60
    private(set) var currentIntensity: Float = Float(Cue.defaultIntensity)
    private(set) var currentSharpness: Float = Float(Cue.defaultSharpness)
    private(set) var currentCueDuration: TimeInterval = Cue.defaultDuration

    private let player = HapticPlayer()
    private var cueTimer: Timer?
    private var blackoutTimer: Timer?
    private var stateObservers: [NSObjectProtocol] = []
    private var blackoutPaused = false

    var isSupported: Bool { player.isSupported }

    /// The whole cycle: the cue's own duration plus the user's interval.
    private var cycle: TimeInterval { currentCueDuration + currentInterval }

    init() {
        observeAppLifecycle()
    }

    deinit {
        stateObservers.forEach(NotificationCenter.default.removeObserver)
        cueTimer?.invalidate()
        blackoutTimer?.invalidate()
        // No `UIApplication` access here on purpose: `deinit` is not guaranteed to run on
        // the main thread. Every path that ends a session restores the idle timer instead.
    }

    // MARK: - Control

    func start(
        interval: TimeInterval,
        intensity: Double,
        sharpness: Double,
        duration: TimeInterval
    ) {
        guard state == .idle else { return }

        currentInterval = max(1, interval)
        currentIntensity = Float(intensity)
        currentSharpness = Float(sharpness)
        currentCueDuration = max(0.1, duration)
        cueCount = 0
        missedCueNotice = nil
        state = .running

        setScreenAwake(true)
        scheduleBlackout()
        startCueTimer()
        fireCue()
    }

    /// Plays a one-off sample haptic so the user can feel slider adjustments immediately.
    func previewCue(intensity: Double, sharpness: Double, duration: TimeInterval) {
        guard state == .idle else { return }
        player.play(
            intensity: Float(intensity),
            sharpness: Float(sharpness),
            duration: max(0.1, duration)
        )
    }

    func stop() {
        clearTimers()
        player.stop()
        state = .idle
        isDimmed = false
        missedCueNotice = nil
        cycleStart = nil
        blackoutPaused = false
        setScreenAwake(false)
    }

    /// Any touch cancels the blackout and restarts its timer.
    func noteInteraction() {
        if isDimmed {
            isDimmed = false
        }
        if state == .running && !blackoutPaused {
            setScreenAwake(true)
            scheduleBlackout()
        }
    }

    /// Suppresses the blackout while a sheet covers the screen, so it cannot dim behind it.
    func setBlackoutPaused(_ paused: Bool) {
        blackoutPaused = paused
        if paused {
            blackoutTimer?.invalidate()
            blackoutTimer = nil
        } else if state == .running {
            scheduleBlackout()
        }
    }

    private func clearTimers() {
        cueTimer?.invalidate(); cueTimer = nil
        blackoutTimer?.invalidate(); blackoutTimer = nil
    }

    // MARK: - Cue scheduling

    private func startCueTimer() {
        cueTimer?.invalidate()
        let timer = Timer(timeInterval: cycle, repeats: true) { [weak self] _ in
            // Timers on the main run loop already fire on main; hopping through the actor
            // keeps that guarantee explicit rather than assumed.
            guard let self else { return }
            Task { @MainActor in self.fireCue() }
        }
        RunLoop.main.add(timer, forMode: .common)
        cueTimer = timer
    }

    private func fireCue() {
        guard state == .running else { return }

        cueCount += 1
        cycleStart = Date()
        player.play(
            intensity: currentIntensity,
            sharpness: currentSharpness,
            duration: currentCueDuration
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
                // Pure black on an OLED iPhone means those pixels are genuinely off, which
                // is the real saving here (unlike the watch's always-on IPS backlight).
                self.setScreenAwake(true)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        blackoutTimer = timer
    }

    // MARK: - Keep awake

    /// Idempotent so repeated calls do not thrash the property.
    private func setScreenAwake(_ awake: Bool) {
        guard UIApplication.shared.isIdleTimerDisabled != awake else { return }
        UIApplication.shared.isIdleTimerDisabled = awake
    }

    // MARK: - Lifecycle

    private func observeAppLifecycle() {
        let center = NotificationCenter.default

        // `willResignActive` fires for Control Centre, the notification shade and incoming
        // call banners as well as for real backgrounding. The in-flight cue may be cut
        // by those, so it is stopped — but the cue timer keeps running, otherwise merely
        // dismissing Control Centre would end the session.
        let resign = center.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.player.stopPattern() }
        }

        // The genuine "now in the background" signal. Cues cannot fire from here on.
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
                self.missedCueNotice = "Paused after \(self.cueCount) cue(s) — iPhone stops haptics when the app is not on screen."
            }
        }

        let active = center.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                guard self.state == .paused else { return }

                // The haptic engine is dead after suspension; rebuild it before the next cue.
                self.player.restart()
                self.state = .running
                self.setScreenAwake(true)
                self.scheduleBlackout()
                self.startCueTimer()
                self.fireCue()
            }
        }

        stateObservers = [resign, background, active]
    }
}
