import CoreHaptics

/// The single cue: one steady hum, 1 second long.
///
/// `duration` is the contract the session engine schedules against — one cycle is the cue
/// plus the user's interval — so it must match the pattern built here.
enum Cue {
    static let duration: TimeInterval = 1.0

    static func makePattern() throws -> CHHapticPattern {
        let hum = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                .init(parameterID: .hapticIntensity, value: 0.80),
                .init(parameterID: .hapticSharpness, value: 0.50)
            ],
            relativeTime: 0,
            duration: duration
        )
        return try CHHapticPattern(events: [hum], parameters: [])
    }
}
