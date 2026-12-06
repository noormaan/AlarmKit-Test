import CoreHaptics
import Foundation

/// The single cue: one steady hum with user-tunable intensity, sharpness, and duration.
enum Cue {
    static let defaultIntensity: Double = 0.80
    static let defaultSharpness: Double = 0.50
    static let defaultDuration: TimeInterval = 1.0

    static func makePattern(
        intensity: Float,
        sharpness: Float,
        duration: TimeInterval
    ) throws -> CHHapticPattern {
        let clampedIntensity = max(0.05, min(1.0, intensity))
        let clampedSharpness = max(0.0, min(1.0, sharpness))
        let clampedDuration = max(0.1, min(5.0, duration))

        let hum = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                .init(parameterID: .hapticIntensity, value: clampedIntensity),
                .init(parameterID: .hapticSharpness, value: clampedSharpness)
            ],
            relativeTime: 0,
            duration: clampedDuration
        )
        return try CHHapticPattern(events: [hum], parameters: [])
    }
}
