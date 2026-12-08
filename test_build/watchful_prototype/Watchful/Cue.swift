import CoreHaptics
import Foundation

/// Builds Core Haptics patterns for both Zazen Interval cues and Zazen Object loops.
enum Cue {
    static let defaultIntensity: Double = 1.00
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

    /// Builds a one-shot Sharp multi-cue pattern for Zazen Interval cues (1...10 cues, 0...100%).
    static func makeIntervalBurstPattern(
        cues: [Int],
        duration: TimeInterval,
        gap: TimeInterval,
        sharpness: Float = Float(defaultSharpness)
    ) throws -> CHHapticPattern? {
        guard !cues.isEmpty else { return nil }
        let safeDuration = max(0.1, duration)
        let safeGap = max(0.1, gap)
        let clampedSharpness = max(0.0, min(1.0, sharpness))
        let step = safeDuration + safeGap

        var events: [CHHapticEvent] = []
        for (index, pct) in cues.enumerated() {
            guard pct > 0 else { continue }
            let level = max(0.02, min(1.0, Float(pct) / 100.0))
            let startTime = Double(index) * step
            let event = CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    .init(parameterID: .hapticIntensity, value: level),
                    .init(parameterID: .hapticSharpness, value: clampedSharpness)
                ],
                relativeTime: startTime,
                duration: safeDuration
            )
            events.append(event)
        }
        guard !events.isEmpty else { return nil }
        return try CHHapticPattern(events: events, parameters: [])
    }

    /// Pure continuous carrier pattern for Smooth Object mode (no internal `CHHapticParameterCurve`),
    /// so live `sendParameters(.hapticIntensityControl)` has uncontested real-time control for both
    /// the smooth Catmull-Rom wave and 0% strike fade-outs.
    static func makeSmoothCarrierPattern(duration: TimeInterval = 20.0) throws -> CHHapticPattern {
        let clamped = max(1.0, min(25.0, duration))
        let carrier = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                .init(parameterID: .hapticIntensity, value: 1.0),
                .init(parameterID: .hapticSharpness, value: 0.45)
            ],
            relativeTime: 0,
            duration: clamped
        )
        return try CHHapticPattern(events: [carrier], parameters: [])
    }

    /// Evaluates the periodic Catmull-Rom smooth curve (0.0...1.0) for `cues` (0...100%)
    /// at normalized `loopPhase` in [0, 1), matching the visual Smooth chart in `ObjectPatternChart`.
    static func sampleSmoothCurve(cues: [Int], loopPhase: Double) -> Float {
        let n = cues.count
        guard n > 0 else { return 0 }
        if n == 1 { return max(0, min(1, Float(cues[0]) / 100.0)) }

        let phase = loopPhase - floor(loopPhase) // [0, 1)
        var pos = phase * Double(n) - 0.5
        pos = pos.truncatingRemainder(dividingBy: Double(n))
        if pos < 0 { pos += Double(n) }

        let i1 = Int(floor(pos)) % n
        let t = pos - floor(pos)
        let i0 = (i1 - 1 + n) % n
        let i2 = (i1 + 1) % n
        let i3 = (i1 + 2) % n

        let y0 = Double(max(0, min(100, cues[i0]))) / 100.0
        let y1 = Double(max(0, min(100, cues[i1]))) / 100.0
        let y2 = Double(max(0, min(100, cues[i2]))) / 100.0
        let y3 = Double(max(0, min(100, cues[i3]))) / 100.0

        let t2 = t * t
        let t3 = t2 * t
        let raw = 0.5 * (
            (2.0 * y1) +
            (-y0 + y2) * t +
            (2.0 * y0 - 5.0 * y1 + 4.0 * y2 - y3) * t2 +
            (-y0 + 3.0 * y1 - 3.0 * y2 + y3) * t3
        )
        return Float(max(0.0, min(1.0, raw)))
    }

    /// Builds a single loop of an Object meditation pattern.
    /// - Parameters:
    ///   - cues: Intensity percentages (0...100), count 2...10.
    ///   - duration: Per-cue duration in seconds.
    ///   - gap: Per-cue gap in seconds.
    ///   - isSmooth: `false` = Sharp discrete blocks with silent gaps; `true` = continuous smooth glide.
    ///   - intensityScale: `1.0` when Object runs alone; `0.5` when paired with Interval mode.
    static func makeObjectLoopPattern(
        cues: [Int],
        duration: TimeInterval,
        gap: TimeInterval,
        isSmooth: Bool,
        intensityScale: Float
    ) throws -> CHHapticPattern? {
        guard !cues.isEmpty else { return nil }
        let safeDuration = max(0.1, duration)
        let safeGap = max(0.1, gap)
        let step = safeDuration + safeGap
        let totalLoop = Double(cues.count) * step
        let scale = max(0.0, min(1.0, intensityScale))

        if !isSmooth {
            // Sharp mode: discrete centered blocks, silent gaps.
            var events: [CHHapticEvent] = []
            for (index, pct) in cues.enumerated() {
                guard pct > 0 else { continue }
                let level = max(0.02, min(1.0, (Float(pct) / 100.0) * scale))
                let startTime = Double(index) * step + (safeGap / 2.0)
                let event = CHHapticEvent(
                    eventType: .hapticContinuous,
                    parameters: [
                        .init(parameterID: .hapticIntensity, value: level),
                        .init(parameterID: .hapticSharpness, value: Float(defaultSharpness))
                    ],
                    relativeTime: startTime,
                    duration: safeDuration
                )
                events.append(event)
            }
            guard !events.isEmpty else { return nil }
            return try CHHapticPattern(events: events, parameters: [])
        } else {
            // Smooth mode: continuous motor glide driven by a parameter curve across the full loop.
            // If every cue is 0%, stay silent.
            guard cues.contains(where: { $0 > 0 }) else { return nil }

            // Core Haptics clamps a single continuous event to ~30s, so tile segments <= 25s.
            var events: [CHHapticEvent] = []
            var cursor: TimeInterval = 0
            while cursor < totalLoop {
                let segDuration = min(25.0, totalLoop - cursor)
                let event = CHHapticEvent(
                    eventType: .hapticContinuous,
                    parameters: [
                        .init(parameterID: .hapticIntensity, value: 1.0),
                        .init(parameterID: .hapticSharpness, value: 0.45)
                    ],
                    relativeTime: cursor,
                    duration: segDuration
                )
                events.append(event)
                cursor += segDuration
            }

            // Build control points (max 12 points for 10 cues — safely below Apple's 16-point limit).
            let levels: [Float] = cues.map { max(0.0, min(1.0, (Float($0) / 100.0) * scale)) }
            let boundaryValue: Float = ((levels.first ?? 0) + (levels.last ?? 0)) / 2.0

            var controlPoints: [CHHapticParameterCurve.ControlPoint] = [
                .init(relativeTime: 0, value: boundaryValue)
            ]
            for (index, level) in levels.enumerated() {
                let centerTime = (Double(index) + 0.5) * step
                controlPoints.append(.init(relativeTime: centerTime, value: level))
            }
            controlPoints.append(.init(relativeTime: totalLoop, value: boundaryValue))

            let curve = CHHapticParameterCurve(
                parameterID: .hapticIntensityControl,
                controlPoints: controlPoints,
                relativeTime: 0
            )
            return try CHHapticPattern(events: events, parameterCurves: [curve])
        }
    }
}
