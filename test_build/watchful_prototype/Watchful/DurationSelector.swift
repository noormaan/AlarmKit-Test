import SwiftUI
import UIKit

/// Animatable strip that renders numbers continuously along a fractional horizontal offset,
/// smoothly interpolating X position, GPU scale, RGB color, and edge opacity on every frame.
private struct ContinuousRulerStrip: View, Animatable {
    enum Style {
        case minutes
        case seconds
    }

    let style: Style
    let isCompact: Bool
    let value: Int
    var fractionalShift: CGFloat
    let rowWidth: CGFloat

    var animatableData: CGFloat {
        get { fractionalShift }
        set { fractionalShift = newValue }
    }

    private var visibleSlots: Int { isCompact ? 3 : 7 }
    private var slotWidth: CGFloat { max(1, rowWidth / CGFloat(visibleSlots)) }
    private var halfVisible: Int { isCompact ? 1 : 3 }
    private var baseFontSize: CGFloat { style == .minutes ? 34.0 : 21.0 }

    private var renderOffsets: [Int] {
        let shiftPad = Int(ceil(abs(fractionalShift)))
        let range = halfVisible + 1 + shiftPad
        return Array((-range)...range)
    }

    var body: some View {
        let centerX = rowWidth / 2.0
        let height: CGFloat = style == .minutes ? 40 : 28

        ZStack {
            ForEach(renderOffsets, id: \.self) { offset in
                let displayVal = ((value + offset) % 60 + 60) % 60
                // Signed slot distance from center; 0.0 is dead center.
                let signedDist = CGFloat(offset) - fractionalShift
                let absDist = abs(signedDist)

                Text(String(format: "%02d", displayVal))
                    .keisakuFont(baseFontSize, weight: .light, tracking: .number, fixed: true)
                    .monospacedDigit()
                    .foregroundStyle(interpolatedColor(distance: absDist))
                    .scaleEffect(interpolatedScale(distance: absDist))
                    .opacity(interpolatedOpacity(distance: absDist))
                    .lineLimit(1)
                    .fixedSize()
                    .position(x: centerX + signedDist * slotWidth, y: height / 2.0)
            }
        }
        .frame(width: rowWidth, height: height)
        .clipped()
    }

    private func interpolatedScale(distance d: CGFloat) -> CGFloat {
        switch style {
        case .minutes:
            let size: CGFloat
            if d <= 1.0 {
                let t = smoothstep(d)
                size = lerp(34.0, 22.5, t)
            } else if d <= 2.0 {
                let t = smoothstep(d - 1.0)
                size = lerp(22.5, 21.0, t)
            } else {
                size = 21.0
            }
            return size / baseFontSize
        case .seconds:
            let t = smoothstep(min(1.0, d))
            let size = lerp(21.0, 12.5, t)
            return size / baseFontSize
        }
    }

    private func interpolatedColor(distance d: CGFloat) -> Color {
        switch style {
        case .minutes:
            // Center: #FFA600 (255,166,0) -> Near (1): #55555A (85,85,90) -> Outer (2+): #3F3F44 (63,63,68)
            if d <= 1.0 {
                let t = smoothstep(d)
                return lerpRGB((255, 166, 0), (85, 85, 90), t)
            } else if d <= 2.0 {
                let t = smoothstep(d - 1.0)
                return lerpRGB((85, 85, 90), (63, 63, 68), t)
            } else {
                return Color(red: 63/255, green: 63/255, blue: 68/255)
            }
        case .seconds:
            // Center: #B3B3B3 (179,179,179) -> Near (1): #4F4F55 (79,79,85) -> Outer (2+): #36363A (54,54,58)
            if d <= 1.0 {
                let t = smoothstep(d)
                return lerpRGB((179, 179, 179), (79, 79, 85), t)
            } else if d <= 2.0 {
                let t = smoothstep(d - 1.0)
                return lerpRGB((79, 79, 85), (54, 54, 58), t)
            } else {
                return Color(red: 54/255, green: 54/255, blue: 58/255)
            }
        }
    }

    private func interpolatedOpacity(distance d: CGFloat) -> Double {
        if isCompact {
            if d <= 1.0 { return 1.0 }
            let t = min(1.0, max(0.0, (d - 1.0) / 0.75))
            return Double(1.0 - t)
        } else {
            let farAlpha: CGFloat = style == .minutes ? 0.48 : 0.38
            if d <= 2.0 { return 1.0 }
            if d <= 3.0 {
                return Double(lerp(1.0, farAlpha, d - 2.0))
            }
            let t = min(1.0, max(0.0, (d - 3.0) / 0.75))
            return Double(lerp(farAlpha, 0.0, t))
        }
    }

    private func smoothstep(_ x: CGFloat) -> CGFloat {
        let c = max(0, min(1, x))
        return c * c * (3 - 2 * c)
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    private func lerpRGB(_ c1: (CGFloat, CGFloat, CGFloat), _ c2: (CGFloat, CGFloat, CGFloat), _ t: CGFloat) -> Color {
        Color(
            red: Double(lerp(c1.0, c2.0, t) / 255.0),
            green: Double(lerp(c1.1, c2.1, t) / 255.0),
            blue: Double(lerp(c1.2, c2.2, t) / 255.0)
        )
    }
}

/// Slide-only horizontal ruler row for either Minutes or Seconds (00...59 wrapping).
/// Smoothly glides numbers in motion with live size & color transitions and settles via spring on release.
private struct HorizontalRulerRow: View {
    let style: ContinuousRulerStrip.Style
    let isCompact: Bool
    @Binding var value: Int
    let onWillChange: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var dragStartValue: Int?
    @State private var fractionalShift: CGFloat = 0
    @State private var isHorizontalDragging = false
    @State private var gestureRejected = false
    @State private var selectionFeedback = UISelectionFeedbackGenerator()

    private var visibleSlots: Int { isCompact ? 3 : 7 }
    private var rowHeight: CGFloat { style == .minutes ? 40 : 28 }

    var body: some View {
        GeometryReader { geo in
            let rowWidth = max(1, geo.size.width)
            let slotW = max(18, rowWidth / CGFloat(visibleSlots))

            ContinuousRulerStrip(
                style: style,
                isCompact: isCompact,
                value: value,
                fractionalShift: fractionalShift,
                rowWidth: rowWidth
            )
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { drag in
                        guard isEnabled, !gestureRejected else { return }
                        if !isHorizontalDragging {
                            // Decide axis once at drag start so taps & vertical scrolls never move the ruler.
                            if abs(drag.translation.width) > abs(drag.translation.height) * 1.15 {
                                isHorizontalDragging = true
                                KeisakuHorizontalSwipeLock.lock()
                                dragStartValue = value
                                selectionFeedback.prepare()
                            } else {
                                gestureRejected = true
                                return
                            }
                        }
                        guard let startVal = dragStartValue else { return }

                        // Continuous fractional position in slot units (swiping left increases value).
                        let rawSlotDelta = -drag.translation.width / slotW
                        let nearestStep = Int(rawSlotDelta.rounded())
                        let remainder = rawSlotDelta - CGFloat(nearestStep)
                        let nextVal = ((startVal + nearestStep) % 60 + 60) % 60

                        if nextVal != value {
                            onWillChange()
                            selectionFeedback.selectionChanged()
                            selectionFeedback.prepare()
                            value = nextVal
                        }
                        fractionalShift = remainder
                    }
                    .onEnded { drag in
                        defer {
                            if isHorizontalDragging {
                                KeisakuHorizontalSwipeLock.unlockDeferred()
                            }
                            isHorizontalDragging = false
                            gestureRejected = false
                            dragStartValue = nil
                        }
                        guard isHorizontalDragging, let startVal = dragStartValue else {
                            if fractionalShift != 0 {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                    fractionalShift = 0
                                }
                            }
                            return
                        }

                        // Gentle flick inertia: allow up to ±4 extra slots on a brisk swipe while animating smoothly.
                        let currentSlotDelta = -drag.translation.width / slotW
                        let predictedSlotDelta = -drag.predictedEndTranslation.width / slotW
                        let rawInertia = predictedSlotDelta - currentSlotDelta
                        let clampedInertia = max(-4.0, min(4.0, rawInertia * 0.45))
                        let finalStep = Int((currentSlotDelta + clampedInertia).rounded())
                        let finalVal = ((startVal + finalStep) % 60 + 60) % 60
                        let extraSteps = finalStep - Int(currentSlotDelta.rounded())

                        if finalVal != value {
                            onWillChange()
                            selectionFeedback.selectionChanged()
                            value = finalVal
                        }
                        // Offset fractionalShift by -extraSteps so the strip starts from its exact current visual frame
                        // and glides smoothly through every intermediate number to 0.
                        fractionalShift -= CGFloat(extraSteps)
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            fractionalShift = 0
                        }
                    }
            )
            .onAppear {
                selectionFeedback.prepare()
            }
        }
        .frame(height: rowHeight)
    }
}

/// Minimalist horizontal Minutes & Seconds ruler selector matching the Nunito design.
struct DurationSelector: View {
    @Binding var hours: Int
    @Binding var minutes: Int
    @Binding var seconds: Int
    var isCompact: Bool = false

    var totalInterval: TimeInterval {
        TimeInterval(hours * 3600 + minutes * 60 + seconds)
    }

    var body: some View {
        VStack(spacing: 6) {
            Text("MINUTE")
                .keisakuFont(9.5, weight: .light, tracking: .micro, fixed: true)
                .foregroundStyle(Color.keisakuSub.opacity(0.78))

            HorizontalRulerRow(style: .minutes, isCompact: isCompact, value: $minutes) {
                if hours != 0 { hours = 0 }
            }

            HorizontalRulerRow(style: .seconds, isCompact: isCompact, value: $seconds) {
                if hours != 0 { hours = 0 }
            }

            Text("SECOND")
                .keisakuFont(9.5, weight: .light, tracking: .micro, fixed: true)
                .foregroundStyle(Color.keisakuSub.opacity(0.78))
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Zen Bells Horizontal 5-Min Interval Ruler

private struct ZenIntervalRulerStrip: View, Animatable {
    let options: [Int]
    let selectedIndex: Int
    var fractionalShift: CGFloat
    let rowWidth: CGFloat

    var animatableData: CGFloat {
        get { fractionalShift }
        set { fractionalShift = newValue }
    }

    private let visibleSlots: Int = 7
    private let halfVisible: Int = 3
    private let baseFontSize: CGFloat = 34.0
    private var slotWidth: CGFloat { max(1, rowWidth / CGFloat(visibleSlots)) }

    private var renderOffsets: [Int] {
        let shiftPad = Int(ceil(abs(fractionalShift)))
        let range = halfVisible + 1 + shiftPad
        return Array((-range)...range)
    }

    var body: some View {
        let centerX = rowWidth / 2.0
        let height: CGFloat = 40
        let count = max(1, options.count)

        ZStack {
            ForEach(renderOffsets, id: \.self) { offset in
                let idx = ((selectedIndex + offset) % count + count) % count
                let mins = options[idx]
                let signedDist = CGFloat(offset) - fractionalShift
                let absDist = abs(signedDist)

                Text(String(format: "%02d", mins))
                    .keisakuFont(baseFontSize, weight: .light, tracking: .number, fixed: true)
                    .monospacedDigit()
                    .foregroundStyle(interpolatedColor(distance: absDist))
                    .scaleEffect(interpolatedScale(distance: absDist))
                    .opacity(interpolatedOpacity(distance: absDist))
                    .lineLimit(1)
                    .fixedSize()
                    .position(x: centerX + signedDist * slotWidth, y: height / 2.0)
            }
        }
        .frame(width: rowWidth, height: height)
        .clipped()
    }

    private func interpolatedScale(distance d: CGFloat) -> CGFloat {
        let size: CGFloat
        if d <= 1.0 {
            size = lerp(34.0, 22.5, smoothstep(d))
        } else if d <= 2.0 {
            size = lerp(22.5, 19.5, smoothstep(d - 1.0))
        } else {
            size = 19.5
        }
        return size / baseFontSize
    }

    private func interpolatedColor(distance d: CGFloat) -> Color {
        if d <= 1.0 {
            return lerpRGB((255, 166, 0), (85, 85, 90), smoothstep(d))
        } else if d <= 2.0 {
            return lerpRGB((85, 85, 90), (63, 63, 68), smoothstep(d - 1.0))
        } else {
            return Color(red: 63/255, green: 63/255, blue: 68/255)
        }
    }

    private func interpolatedOpacity(distance d: CGFloat) -> Double {
        let farAlpha: CGFloat = 0.48
        if d <= 2.0 { return 1.0 }
        if d <= 3.0 { return Double(lerp(1.0, farAlpha, d - 2.0)) }
        let t = min(1.0, max(0.0, (d - 3.0) / 0.75))
        return Double(lerp(farAlpha, 0.0, t))
    }

    private func smoothstep(_ x: CGFloat) -> CGFloat {
        let c = max(0, min(1, x))
        return c * c * (3 - 2 * c)
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    private func lerpRGB(_ c1: (CGFloat, CGFloat, CGFloat), _ c2: (CGFloat, CGFloat, CGFloat), _ t: CGFloat) -> Color {
        Color(
            red: Double(lerp(c1.0, c2.0, t) / 255.0),
            green: Double(lerp(c1.1, c2.1, t) / 255.0),
            blue: Double(lerp(c1.2, c2.2, t) / 255.0)
        )
    }
}

/// Horizontal 5-minute interval roller for Zen Bells (with "MINUTES" label on top, matching Strikes).
struct ZenIntervalRuler: View {
    let options: [Int]
    @Binding var intervalMinutes: Int
    let onCommit: () -> Void

    @State private var dragStartIndex: Int?
    @State private var fractionalShift: CGFloat = 0
    @State private var isHorizontalDragging = false
    @State private var gestureRejected = false
    @State private var selectionFeedback = UISelectionFeedbackGenerator()

    private var currentIndex: Int {
        if let exact = options.firstIndex(of: intervalMinutes) { return exact }
        return options.enumerated().min(by: { abs($0.element - intervalMinutes) < abs($1.element - intervalMinutes) })?.offset ?? 0
    }

    var body: some View {
        VStack(spacing: 6) {
            Text("MINUTES")
                .keisakuFont(9.5, weight: .light, tracking: .micro, fixed: true)
                .foregroundStyle(Color.keisakuSub.opacity(0.78))

            GeometryReader { geo in
                let rowWidth = max(1, geo.size.width)
                let slotW = max(24, rowWidth / 7.0)
                let count = max(1, options.count)

                ZenIntervalRulerStrip(
                    options: options,
                    selectedIndex: currentIndex,
                    fractionalShift: fractionalShift,
                    rowWidth: rowWidth
                )
                .contentShape(Rectangle())
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { drag in
                            guard !gestureRejected else { return }
                            if !isHorizontalDragging {
                                if abs(drag.translation.width) > abs(drag.translation.height) * 1.15 {
                                    isHorizontalDragging = true
                                    KeisakuHorizontalSwipeLock.lock()
                                    dragStartIndex = currentIndex
                                    selectionFeedback.prepare()
                                } else {
                                    gestureRejected = true
                                    return
                                }
                            }
                            guard let startIdx = dragStartIndex else { return }

                            let rawDelta = -drag.translation.width / slotW
                            let nearestStep = Int(rawDelta.rounded())
                            let remainder = rawDelta - CGFloat(nearestStep)
                            let nextIdx = ((startIdx + nearestStep) % count + count) % count
                            let nextVal = options[nextIdx]

                            if nextVal != intervalMinutes {
                                selectionFeedback.selectionChanged()
                                selectionFeedback.prepare()
                                intervalMinutes = nextVal
                            }
                            fractionalShift = remainder
                        }
                        .onEnded { drag in
                            defer {
                                if isHorizontalDragging {
                                    KeisakuHorizontalSwipeLock.unlockDeferred()
                                }
                                isHorizontalDragging = false
                                gestureRejected = false
                                dragStartIndex = nil
                            }
                            guard isHorizontalDragging, let startIdx = dragStartIndex else {
                                if fractionalShift != 0 {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                        fractionalShift = 0
                                    }
                                }
                                return
                            }

                            let currentDelta = -drag.translation.width / slotW
                            let predictedDelta = -drag.predictedEndTranslation.width / slotW
                            let rawInertia = predictedDelta - currentDelta
                            let clampedInertia = max(-4.0, min(4.0, rawInertia * 0.45))
                            let finalStep = Int((currentDelta + clampedInertia).rounded())
                            let finalIdx = ((startIdx + finalStep) % count + count) % count
                            let finalVal = options[finalIdx]
                            let extraSteps = finalStep - Int(currentDelta.rounded())

                            if finalVal != intervalMinutes {
                                selectionFeedback.selectionChanged()
                                intervalMinutes = finalVal
                            }
                            fractionalShift -= CGFloat(extraSteps)
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                                fractionalShift = 0
                            }
                            onCommit()
                        }
                )
                .onAppear { selectionFeedback.prepare() }
            }
            .frame(height: 40)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Zen Bells Vertical Time-of-Day Ruler (From / To with Vertical "between")

private struct ZenTimeVerticalStrip: View, Animatable {
    let selectedSlot: Int      // 0...47 (30-min steps across 24h)
    var fractionalShift: CGFloat
    let width: CGFloat
    let height: CGFloat

    var animatableData: CGFloat {
        get { fractionalShift }
        set { fractionalShift = newValue }
    }

    private let totalSlots = 48
    private let visibleSlots = 5
    private let halfVisible = 2
    private let baseFontSize: CGFloat = 25.0
    private var slotHeight: CGFloat { max(1, height / CGFloat(visibleSlots)) }

    private var renderOffsets: [Int] {
        let shiftPad = Int(ceil(abs(fractionalShift)))
        let range = halfVisible + 1 + shiftPad
        return Array((-range)...range)
    }

    private func formattedTime(for slot: Int) -> String {
        let totalMins = slot * 30
        let h = totalMins / 60
        let m = totalMins % 60
        return String(format: "%02d:%02d", h, m)
    }

    var body: some View {
        let centerX = width / 2.0
        let centerY = height / 2.0

        ZStack {
            ForEach(renderOffsets, id: \.self) { offset in
                let slot = ((selectedSlot + offset) % totalSlots + totalSlots) % totalSlots
                let signedDist = CGFloat(offset) - fractionalShift
                let absDist = abs(signedDist)

                Text(formattedTime(for: slot))
                    .keisakuFont(baseFontSize, weight: .light, tracking: .number, fixed: true)
                    .monospacedDigit()
                    .foregroundStyle(interpolatedColor(distance: absDist))
                    .scaleEffect(interpolatedScale(distance: absDist))
                    .opacity(interpolatedOpacity(distance: absDist))
                    .lineLimit(1)
                    .fixedSize()
                    .position(x: centerX, y: centerY + signedDist * slotHeight)
            }
        }
        .frame(width: width, height: height)
        .clipped()
    }

    private func interpolatedScale(distance d: CGFloat) -> CGFloat {
        let size: CGFloat
        if d <= 1.0 {
            size = lerp(25.0, 17.5, smoothstep(d))
        } else if d <= 2.0 {
            size = lerp(17.5, 14.5, smoothstep(d - 1.0))
        } else {
            size = 14.5
        }
        return size / baseFontSize
    }

    private func interpolatedColor(distance d: CGFloat) -> Color {
        if d <= 1.0 {
            return lerpRGB((255, 166, 0), (85, 85, 90), smoothstep(d))
        } else if d <= 2.0 {
            return lerpRGB((85, 85, 90), (58, 58, 63), smoothstep(d - 1.0))
        } else {
            return Color(red: 58/255, green: 58/255, blue: 63/255)
        }
    }

    private func interpolatedOpacity(distance d: CGFloat) -> Double {
        if d <= 1.0 { return 1.0 }
        if d <= 2.0 { return Double(lerp(1.0, 0.42, d - 1.0)) }
        let t = min(1.0, max(0.0, (d - 2.0) / 0.7))
        return Double(lerp(0.42, 0.0, t))
    }

    private func smoothstep(_ x: CGFloat) -> CGFloat {
        let c = max(0, min(1, x))
        return c * c * (3 - 2 * c)
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    private func lerpRGB(_ c1: (CGFloat, CGFloat, CGFloat), _ c2: (CGFloat, CGFloat, CGFloat), _ t: CGFloat) -> Color {
        Color(
            red: Double(lerp(c1.0, c2.0, t) / 255.0),
            green: Double(lerp(c1.1, c2.1, t) / 255.0),
            blue: Double(lerp(c1.2, c2.2, t) / 255.0)
        )
    }
}

/// Vertical time-of-day roller (30-min steps across 00:00...23:30) for Zen Bells active window.
struct ZenTimeVerticalRuler: View {
    @Binding var minutesOfDay: Int
    let onCommit: () -> Void

    @State private var dragStartSlot: Int?
    @State private var fractionalShift: CGFloat = 0
    @State private var isDragging = false
    @State private var selectionFeedback = UISelectionFeedbackGenerator()

    private let totalSlots = 48
    private let rulerHeight: CGFloat = 152

    private var currentSlot: Int {
        let clamped = ((minutesOfDay % 1440) + 1440) % 1440
        return Int((Double(clamped) / 30.0).rounded()) % totalSlots
    }

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let slotH = max(24, h / 5.0)

            ZenTimeVerticalStrip(
                selectedSlot: currentSlot,
                fractionalShift: fractionalShift,
                width: w,
                height: h
            )
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { drag in
                        if !isDragging {
                            isDragging = true
                            dragStartSlot = currentSlot
                            selectionFeedback.prepare()
                        }
                        guard let startSlot = dragStartSlot else { return }

                        let rawDelta = -drag.translation.height / slotH
                        let nearestStep = Int(rawDelta.rounded())
                        let remainder = rawDelta - CGFloat(nearestStep)
                        let nextSlot = ((startSlot + nearestStep) % totalSlots + totalSlots) % totalSlots
                        let nextMins = nextSlot * 30

                        if nextMins != minutesOfDay {
                            selectionFeedback.selectionChanged()
                            selectionFeedback.prepare()
                            minutesOfDay = nextMins
                        }
                        fractionalShift = remainder
                    }
                    .onEnded { drag in
                        defer {
                            isDragging = false
                            dragStartSlot = nil
                        }
                        guard let startSlot = dragStartSlot else {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                fractionalShift = 0
                            }
                            return
                        }

                        let currentDelta = -drag.translation.height / slotH
                        let predictedDelta = -drag.predictedEndTranslation.height / slotH
                        let rawInertia = predictedDelta - currentDelta
                        let clampedInertia = max(-4.0, min(4.0, rawInertia * 0.4))
                        let finalStep = Int((currentDelta + clampedInertia).rounded())
                        let finalSlot = ((startSlot + finalStep) % totalSlots + totalSlots) % totalSlots
                        let finalMins = finalSlot * 30
                        let extraSteps = finalStep - Int(currentDelta.rounded())

                        if finalMins != minutesOfDay {
                            selectionFeedback.selectionChanged()
                            minutesOfDay = finalMins
                        }
                        fractionalShift -= CGFloat(extraSteps)
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            fractionalShift = 0
                        }
                        onCommit()
                    }
            )
            .onAppear { selectionFeedback.prepare() }
        }
        .frame(height: rulerHeight)
    }
}

// MARK: - Zen Bells Vertical 5-Min Interval Ruler (Centered Between From & Till)

private struct ZenIntervalVerticalStrip: View, Animatable {
    let options: [Int]
    let selectedIndex: Int
    var fractionalShift: CGFloat
    let width: CGFloat
    let height: CGFloat

    var animatableData: CGFloat {
        get { fractionalShift }
        set { fractionalShift = newValue }
    }

    private let visibleSlots = 5
    private let halfVisible = 2
    private let baseFontSize: CGFloat = 27.0
    private var slotHeight: CGFloat { max(1, height / CGFloat(visibleSlots)) }

    private var renderOffsets: [Int] {
        let shiftPad = Int(ceil(abs(fractionalShift)))
        let range = halfVisible + 1 + shiftPad
        return Array((-range)...range)
    }

    var body: some View {
        let centerX = width / 2.0
        let centerY = height / 2.0
        let count = max(1, options.count)

        ZStack {
            ForEach(renderOffsets, id: \.self) { offset in
                let idx = ((selectedIndex + offset) % count + count) % count
                let mins = options[idx]
                let signedDist = CGFloat(offset) - fractionalShift
                let absDist = abs(signedDist)

                Text(String(format: "%02d", mins))
                    .keisakuFont(baseFontSize, weight: .light, tracking: .number, fixed: true)
                    .monospacedDigit()
                    .foregroundStyle(interpolatedColor(distance: absDist))
                    .scaleEffect(interpolatedScale(distance: absDist))
                    .opacity(interpolatedOpacity(distance: absDist))
                    .lineLimit(1)
                    .fixedSize()
                    .position(x: centerX, y: centerY + signedDist * slotHeight)
            }
        }
        .frame(width: width, height: height)
        .clipped()
    }

    private func interpolatedScale(distance d: CGFloat) -> CGFloat {
        let size: CGFloat
        if d <= 1.0 {
            size = lerp(27.0, 18.5, smoothstep(d))
        } else if d <= 2.0 {
            size = lerp(18.5, 15.0, smoothstep(d - 1.0))
        } else {
            size = 15.0
        }
        return size / baseFontSize
    }

    private func interpolatedColor(distance d: CGFloat) -> Color {
        if d <= 1.0 {
            return lerpRGB((255, 166, 0), (85, 85, 90), smoothstep(d))
        } else if d <= 2.0 {
            return lerpRGB((85, 85, 90), (58, 58, 63), smoothstep(d - 1.0))
        } else {
            return Color(red: 58/255, green: 58/255, blue: 63/255)
        }
    }

    private func interpolatedOpacity(distance d: CGFloat) -> Double {
        if d <= 1.0 { return 1.0 }
        if d <= 2.0 { return Double(lerp(1.0, 0.42, d - 1.0)) }
        let t = min(1.0, max(0.0, (d - 2.0) / 0.7))
        return Double(lerp(0.42, 0.0, t))
    }

    private func smoothstep(_ x: CGFloat) -> CGFloat {
        let c = max(0, min(1, x))
        return c * c * (3 - 2 * c)
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    private func lerpRGB(_ c1: (CGFloat, CGFloat, CGFloat), _ c2: (CGFloat, CGFloat, CGFloat), _ t: CGFloat) -> Color {
        Color(
            red: Double(lerp(c1.0, c2.0, t) / 255.0),
            green: Double(lerp(c1.1, c2.1, t) / 255.0),
            blue: Double(lerp(c1.2, c2.2, t) / 255.0)
        )
    }
}

/// Vertical 5-minute interval roller for Zen Bells (placed vertically between FROM and TILL).
struct ZenIntervalVerticalRuler: View {
    let options: [Int]
    @Binding var intervalMinutes: Int
    let onCommit: () -> Void

    @State private var dragStartIndex: Int?
    @State private var fractionalShift: CGFloat = 0
    @State private var isDragging = false
    @State private var selectionFeedback = UISelectionFeedbackGenerator()

    private let rulerHeight: CGFloat = 152

    private var currentIndex: Int {
        if let exact = options.firstIndex(of: intervalMinutes) { return exact }
        return options.enumerated().min(by: { abs($0.element - intervalMinutes) < abs($1.element - intervalMinutes) })?.offset ?? 0
    }

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let slotH = max(24, h / 5.0)
            let count = max(1, options.count)

            ZenIntervalVerticalStrip(
                options: options,
                selectedIndex: currentIndex,
                fractionalShift: fractionalShift,
                width: w,
                height: h
            )
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { drag in
                        if !isDragging {
                            isDragging = true
                            dragStartIndex = currentIndex
                            selectionFeedback.prepare()
                        }
                        guard let startIdx = dragStartIndex else { return }

                        let rawDelta = -drag.translation.height / slotH
                        let nearestStep = Int(rawDelta.rounded())
                        let remainder = rawDelta - CGFloat(nearestStep)
                        let nextIdx = ((startIdx + nearestStep) % count + count) % count
                        let nextVal = options[nextIdx]

                        if nextVal != intervalMinutes {
                            selectionFeedback.selectionChanged()
                            selectionFeedback.prepare()
                            intervalMinutes = nextVal
                        }
                        fractionalShift = remainder
                    }
                    .onEnded { drag in
                        defer {
                            isDragging = false
                            dragStartIndex = nil
                        }
                        guard let startIdx = dragStartIndex else {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                fractionalShift = 0
                            }
                            return
                        }

                        let currentDelta = -drag.translation.height / slotH
                        let predictedDelta = -drag.predictedEndTranslation.height / slotH
                        let rawInertia = predictedDelta - currentDelta
                        let clampedInertia = max(-4.0, min(4.0, rawInertia * 0.4))
                        let finalStep = Int((currentDelta + clampedInertia).rounded())
                        let finalIdx = ((startIdx + finalStep) % count + count) % count
                        let finalVal = options[finalIdx]
                        let extraSteps = finalStep - Int(currentDelta.rounded())

                        if finalVal != intervalMinutes {
                            selectionFeedback.selectionChanged()
                            intervalMinutes = finalVal
                        }
                        fractionalShift -= CGFloat(extraSteps)
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                            fractionalShift = 0
                        }
                        onCommit()
                    }
            )
            .onAppear { selectionFeedback.prepare() }
        }
        .frame(height: rulerHeight)
    }
}
