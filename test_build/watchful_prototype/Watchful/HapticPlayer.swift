import CoreHaptics
import Foundation

/// Owns the `CHHapticEngine` and plays the cue.
///
/// The system tears the engine down whenever the app leaves the foreground, so it is
/// rebuilt lazily before each play. That is also why haptics only work while the app is on
/// screen. Playback is fire-and-forget: the session's repeating timer decides *when* the
/// next cue happens, so nothing here needs to report completion.
/// `@MainActor` because it is driven entirely from the main-actor `SessionEngine`; keeping
/// it on the same actor removes any need for cross-thread state juggling.
@MainActor
final class HapticPlayer {
    private var engine: CHHapticEngine?
    private var player: CHHapticPatternPlayer?
    private(set) var isSupported = false
    private(set) var lastError: String?

    init() {
        isSupported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    }

    /// Plays the cue. Silent no-op on hardware without haptics, so callers do not have to
    /// special-case it.
    func play(intensity: Float, sharpness: Float, duration: TimeInterval) {
        guard isSupported else { return }

        ensureEngine()
        guard let engine else { return }

        do {
            let hapticPattern = try Cue.makePattern(
                intensity: intensity,
                sharpness: sharpness,
                duration: duration
            )
            let newPlayer = try engine.makePlayer(with: hapticPattern)
            player = newPlayer
            try newPlayer.start(atTime: CHHapticTimeImmediate)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Stops only the cue currently playing, leaving the engine alive.
    /// Used on `willResignActive`, where the app may be back in a second.
    func stopPattern() {
        try? player?.cancel()
        player = nil
    }

    /// Stops everything, for when a session ends.
    func stop() {
        stopPattern()
    }

    /// Called when returning to the foreground: the engine is dead after suspension.
    /// The old one is stopped before being dropped so it is not left running.
    func restart() {
        engine?.stop(completionHandler: nil)
        engine = nil
        player = nil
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
            // These handlers arrive on an internal Core Haptics queue, not the main thread,
            // so the state they touch is only mutated after hopping back to main. Dropping
            // the reference is enough; the next `play()` rebuilds it.
            newEngine.stoppedHandler = { [weak self] _ in
                // Core Haptics calls these on its own queue, so hop to main before touching
                // state SwiftUI reads. Dropping the reference is enough — the next `play()`
                // rebuilds the engine.
                DispatchQueue.main.async {
                    self?.engine = nil
                    self?.player = nil
                }
            }
            newEngine.resetHandler = { [weak self] in
                DispatchQueue.main.async {
                    self?.engine = nil
                    self?.player = nil
                    self?.ensureEngine()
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
