import SwiftUI
import UIKit

// MARK: - Keisaku Design Tokens

extension Color {
    static let keisakuBackground = Color(red: 12/255, green: 12/255, blue: 13/255)      // #0C0C0D
    static let keisakuCard = Color(red: 19/255, green: 19/255, blue: 21/255)            // #131315
    static let keisakuCardOff = Color(red: 15/255, green: 15/255, blue: 17/255)         // #0F0F11
    static let keisakuChartBg = Color(red: 15/255, green: 15/255, blue: 17/255)         // #0F0F11
    static let keisakuDivider = Color.white.opacity(0.06)                               // rgba(255,255,255,0.06)
    static let keisakuText = Color(red: 179/255, green: 179/255, blue: 179/255)         // #B3B3B3 (30% gray light grey)
    static let keisakuSub = Color(red: 122/255, green: 122/255, blue: 128/255)          // #7A7A80
    static let keisakuGrey = Color(red: 99/255, green: 99/255, blue: 99/255)            // #636363
    static let keisakuStrokeMuted = Color(red: 77/255, green: 77/255, blue: 77/255)     // #4D4D4D
    static let keisakuTitleOff = Color(red: 110/255, green: 110/255, blue: 115/255)     // #6E6E73
}

enum KeisakuStyle {
    static let strokeWidth: CGFloat = 1.0
    static let cardRadius: CGFloat = 24
    static let cardPadding: CGFloat = 16
    static let cardGap: CGFloat = 14
    static let rowGap: CGFloat = 14
    static let sideMargin: CGFloat = 16
    static let topMargin: CGFloat = 14
    static let chartHeight: CGFloat = 156
    static let chartPadding: CGFloat = 12
    static let chartRadius: CGFloat = 14
    static let dockHeight: CGFloat = 56
    static let dockGap: CGFloat = 10
    static let toggleWidth: CGFloat = 48
    static let toggleHeight: CGFloat = 26
}

// MARK: - Nunito Typography

enum KeisakuFontWeight {
    case extraLight
    case light
    case regular
    case medium
    case semiBold

    var postScriptName: String {
        switch self {
        case .extraLight: return "Nunito-ExtraLight"
        case .light:      return "Nunito-Light"
        case .regular:    return "Nunito-Regular"
        case .medium:     return "Nunito-Medium"
        case .semiBold:   return "Nunito-SemiBold"
        }
    }
}

enum KeisakuTracking {
    /// 5% of font size (0.05em / Illustrator +50) — all regular UI text
    case text
    /// 2.5% of font size (0.025em / Illustrator +25) — numeric values & ruler digits
    case number
    /// 25% of font size (0.25em / Illustrator +250) — MINUTES / SECONDS labels
    case micro
    case none

    func points(for fontSize: CGFloat) -> CGFloat {
        switch self {
        case .text:   return fontSize * 0.05
        case .number: return fontSize * 0.025
        case .micro:  return fontSize * 0.25
        case .none:   return 0
        }
    }
}

extension Font {
    static func keisaku(
        _ size: CGFloat,
        weight: KeisakuFontWeight = .light,
        fixed: Bool = false
    ) -> Font {
        if fixed {
            return .custom(weight.postScriptName, fixedSize: size)
        } else {
            return .custom(weight.postScriptName, size: size)
        }
    }
}

extension View {
    func keisakuFont(
        _ size: CGFloat,
        weight: KeisakuFontWeight = .light,
        tracking: KeisakuTracking = .text,
        fixed: Bool = false
    ) -> some View {
        self
            .font(.keisaku(size, weight: weight, fixed: fixed))
            .tracking(tracking.points(for: size))
    }
}

// MARK: - Hairline Card Divider

struct KeisakuDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.keisakuDivider)
            .frame(height: KeisakuStyle.strokeWidth)
    }
}

// MARK: - Thin SVG-Style Chevron (matches Asset 1.svg polyline)

struct KeisakuChevronShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let sx = rect.width / 12.0
        let sy = rect.height / 12.0
        path.move(to: CGPoint(x: rect.minX + 2.0 * sx, y: rect.minY + 4.25 * sy))
        path.addLine(to: CGPoint(x: rect.minX + 6.0 * sx, y: rect.minY + 8.25 * sy))
        path.addLine(to: CGPoint(x: rect.minX + 10.0 * sx, y: rect.minY + 4.25 * sy))
        return path
    }
}

struct KeisakuChevron: View {
    var color: Color = .keisakuSub
    var rotated: Bool = false

    var body: some View {
        KeisakuChevronShape()
            .stroke(
                color,
                style: StrokeStyle(
                    lineWidth: KeisakuStyle.strokeWidth,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
            .frame(width: 11, height: 11)
            .rotationEffect(.degrees(rotated ? 180 : 0))
            .animation(.easeInOut(duration: 0.22), value: rotated)
    }
}

// MARK: - Minimal Outline Toggle (no fill, no glow)

struct KeisakuToggle: View {
    @Binding var isOn: Bool
    var isDisabled: Bool = false
    var isCompact: Bool = false

    @Environment(\.isEnabled) private var envEnabled
    private var effectivelyDisabled: Bool { isDisabled || !envEnabled }

    var body: some View {
        let w: CGFloat = isCompact ? 40 : KeisakuStyle.toggleWidth
        let h: CGFloat = isCompact ? 22 : KeisakuStyle.toggleHeight
        let knobSize = h - 8.0
        let travel = (w - h) / 2.0

        Button {
            guard !effectivelyDisabled else { return }
            let feedback = UISelectionFeedbackGenerator()
            feedback.selectionChanged()
            withAnimation(.easeInOut(duration: 0.2)) {
                isOn.toggle()
            }
        } label: {
            ZStack {
                Capsule()
                    .strokeBorder(
                        isOn ? Color.keisakuAccent : Color.keisakuStrokeMuted,
                        lineWidth: KeisakuStyle.strokeWidth
                    )
                    .background(Color.clear)

                Circle()
                    .fill(isOn ? Color.keisakuAccent : Color.keisakuGrey)
                    .frame(width: knobSize, height: knobSize)
                    .offset(x: isOn ? travel : -travel)
            }
            .frame(width: w, height: h)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(effectivelyDisabled)
        .opacity(effectivelyDisabled ? 0.55 : 1.0)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

// MARK: - Horizontal Gesture Coordination (prevents tab swipe during slider/ruler drags)

enum KeisakuHorizontalSwipeLock {
    private static var activeCount = 0
    static var isLocked: Bool { activeCount > 0 }

    static func lock() {
        activeCount += 1
    }

    static func unlockDeferred() {
        DispatchQueue.main.async {
            activeCount = max(0, activeCount - 1)
        }
    }
}

// MARK: - Toggle-Style Outline Slider (matches KeisakuToggle)

struct KeisakuSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var isDisabled: Bool = false

    @Environment(\.isEnabled) private var envEnabled
    @State private var dragStartValue: Double?
    @State private var isHorizontalDragging = false
    @State private var gestureRejected = false
    @State private var selectionFeedback = UISelectionFeedbackGenerator()

    private var effectivelyDisabled: Bool { isDisabled || !envEnabled }

    private let trackHeight: CGFloat = 22
    private let knobSize: CGFloat = 14

    private var normalizedFraction: CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        let clamped = max(range.lowerBound, min(range.upperBound, value))
        return CGFloat((clamped - range.lowerBound) / span)
    }

    var body: some View {
        GeometryReader { geo in
            let inset = (trackHeight - knobSize) / 2.0
            let usableTravel = max(1, geo.size.width - inset * 2 - knobSize)
            let knobX = inset + normalizedFraction * usableTravel

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.keisakuChartBg)
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
                    )

                Circle()
                    .fill(Color.keisakuChartBg)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                effectivelyDisabled ? Color.keisakuGrey : Color.keisakuAccent,
                                lineWidth: KeisakuStyle.strokeWidth
                            )
                    )
                    .frame(width: knobSize, height: knobSize)
                    .offset(x: knobX)
            }
            .frame(width: geo.size.width, height: trackHeight)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { drag in
                        guard !effectivelyDisabled, !gestureRejected else { return }
                        if !isHorizontalDragging {
                            // Slide-only: require horizontal slide intent so taps and vertical scrolls never move the knob.
                            if abs(drag.translation.width) >= abs(drag.translation.height) {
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
                        let span = range.upperBound - range.lowerBound
                        let deltaValue = Double(drag.translation.width / usableTravel) * span
                        let rawValue = max(range.lowerBound, min(range.upperBound, startVal + deltaValue))
                        let snapped: Double
                        if step > 0 {
                            let steps = ((rawValue - range.lowerBound) / step).rounded()
                            snapped = max(range.lowerBound, min(range.upperBound, range.lowerBound + steps * step))
                        } else {
                            snapped = rawValue
                        }
                        if abs(snapped - value) > 0.0001 {
                            selectionFeedback.selectionChanged()
                            selectionFeedback.prepare()
                            value = snapped
                        }
                    }
                    .onEnded { _ in
                        if isHorizontalDragging {
                            KeisakuHorizontalSwipeLock.unlockDeferred()
                        }
                        isHorizontalDragging = false
                        gestureRejected = false
                        dragStartValue = nil
                    }
            )
            .onAppear {
                selectionFeedback.prepare()
            }
        }
        .frame(height: trackHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(String(format: "%.1f", value))
        .accessibilityAdjustableAction { direction in
            guard !effectivelyDisabled else { return }
            let delta = step > 0 ? step : (range.upperBound - range.lowerBound) / 10.0
            switch direction {
            case .increment:
                value = min(range.upperBound, value + delta)
            case .decrement:
                value = max(range.lowerBound, value - delta)
            @unknown default:
                break
            }
        }
    }
}

// MARK: - Outline Dock Icons (25% Crescent Moon for Zazen & 12-Ray Sun for Zen)

struct KeisakuCrescentMoonShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24.0
        let ox = rect.midX - 12.0 * s
        let oy = rect.midY - 12.0 * s

        // 25% crescent: outer R=8 at (14.2, 12), inner r=10 at (20.2, 12) -> width 4 = 25% of 16 diameter.
        var base = Path()
        let outerCenter = CGPoint(x: 14.2, y: 12.0)
        let innerCenter = CGPoint(x: 20.2, y: 12.0)
        let innerHalfAngle = atan2(8.0, -6.0) // ~126.87 deg

        base.addArc(
            center: outerCenter,
            radius: 8.0,
            startAngle: .degrees(-90),
            endAngle: .degrees(90),
            clockwise: true
        )
        base.addArc(
            center: innerCenter,
            radius: 10.0,
            startAngle: .radians(innerHalfAngle),
            endAngle: .radians(2.0 * .pi - innerHalfAngle),
            clockwise: false
        )
        base.closeSubpath()

        // Rotate -28° around (12, 12), nudge +0.8y for optical centering, then scale into rect.
        var transform = CGAffineTransform.identity
        transform = transform.translatedBy(x: ox, y: oy)
        transform = transform.scaledBy(x: s, y: s)
        transform = transform.translatedBy(x: 12.0, y: 12.8)
        transform = transform.rotated(by: -28.0 * .pi / 180.0)
        transform = transform.translatedBy(x: -12.0, y: -12.0)

        return base.applying(transform)
    }
}

struct KeisakuSunRaysShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24.0
        let cx = rect.midX
        let cy = rect.midY
        let rIn = 4.6 * s
        let rOut = 9.2 * s

        var path = Path()
        for i in 0..<12 {
            let angle = (Double(i) * 30.0 - 90.0) * .pi / 180.0
            let cosA = CGFloat(cos(angle))
            let sinA = CGFloat(sin(angle))
            path.move(to: CGPoint(x: cx + rIn * cosA, y: cy + rIn * sinA))
            path.addLine(to: CGPoint(x: cx + rOut * cosA, y: cy + rOut * sinA))
        }
        return path
    }
}

struct ZazenDockIcon: View {
    var body: some View {
        KeisakuCrescentMoonShape()
            .stroke(
                style: StrokeStyle(
                    lineWidth: KeisakuStyle.strokeWidth,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
            .frame(width: 20, height: 20)
    }
}

struct ZenDockIcon: View {
    var body: some View {
        KeisakuSunRaysShape()
            .stroke(
                style: StrokeStyle(
                    lineWidth: KeisakuStyle.strokeWidth,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
            .frame(width: 20, height: 20)
    }
}

// MARK: - Thin 1pt Linked / Unlinked Chain Icon (Proportional Points Resampling)

struct KeisakuLinkShape: Shape {
    let isLinked: Bool

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }

        let r: CGFloat = 4.5
        let k: CGFloat = r * 0.55228475
        let leftCenterX: CGFloat = isLinked ? 7.0 : 6.0
        let leftEndX: CGFloat = isLinked ? 9.5 : 8.5
        let rightCenterX: CGFloat = isLinked ? 17.0 : 18.0
        let rightEndX: CGFloat = isLinked ? 14.5 : 15.5

        var path = Path()

        // Left half-capsule link
        path.move(to: pt(leftEndX, 16.5))
        path.addLine(to: pt(leftCenterX, 16.5))
        path.addCurve(
            to: pt(leftCenterX - r, 12.0),
            control1: pt(leftCenterX - k, 16.5),
            control2: pt(leftCenterX - r, 12.0 + k)
        )
        path.addCurve(
            to: pt(leftCenterX, 7.5),
            control1: pt(leftCenterX - r, 12.0 - k),
            control2: pt(leftCenterX - k, 7.5)
        )
        path.addLine(to: pt(leftEndX, 7.5))

        // Right half-capsule link
        path.move(to: pt(rightEndX, 7.5))
        path.addLine(to: pt(rightCenterX, 7.5))
        path.addCurve(
            to: pt(rightCenterX + r, 12.0),
            control1: pt(rightCenterX + k, 7.5),
            control2: pt(rightCenterX + r, 12.0 - k)
        )
        path.addCurve(
            to: pt(rightCenterX, 16.5),
            control1: pt(rightCenterX + r, 12.0 + k),
            control2: pt(rightCenterX + k, 16.5)
        )
        path.addLine(to: pt(rightEndX, 16.5))

        if isLinked {
            // Center connecting bridge
            path.move(to: pt(8.5, 12.0))
            path.addLine(to: pt(15.5, 12.0))
        } else {
            // Clean diagonal unlink slash
            path.move(to: pt(14.0, 6.0))
            path.addLine(to: pt(10.0, 18.0))
        }

        return path
    }
}

struct KeisakuLinkIcon: View {
    let isLinked: Bool

    var body: some View {
        KeisakuLinkShape(isLinked: isLinked)
            .stroke(
                isLinked ? Color.keisakuAccent : Color.keisakuSub,
                style: StrokeStyle(
                    lineWidth: KeisakuStyle.strokeWidth,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
            .frame(width: 16, height: 16)
    }
}

// MARK: - Unified Keisaku Sheet / Menu Styling (Replaces Default iOS List/NavigationStack Sheets)

struct KeisakuSheetContainer<Leading: View, Content: View>: View {
    let title: String
    let onDone: () -> Void
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let content: () -> Content

    init(
        title: String,
        onDone: @escaping () -> Void,
        @ViewBuilder leading: @escaping () -> Leading = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.onDone = onDone
        self.leading = leading
        self.content = content
    }

    var body: some View {
        ZStack {
            Color.keisakuBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                // Custom Keisaku Sheet Header
                HStack(spacing: 12) {
                    Text(title)
                        .keisakuFont(19)
                        .foregroundStyle(Color.keisakuText)
                        .lineLimit(1)

                    Spacer(minLength: 8)

                    leading()

                    Button(action: onDone) {
                        Text("Done")
                            .keisakuFont(13)
                            .foregroundStyle(Color.keisakuAccent)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(Color.keisakuCard, in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(Color.keisakuAccent, lineWidth: KeisakuStyle.strokeWidth)
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, KeisakuStyle.sideMargin)
                .padding(.top, 18)
                .padding(.bottom, 14)

                KeisakuDivider()
                    .padding(.horizontal, KeisakuStyle.sideMargin)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        content()
                    }
                    .padding(.horizontal, KeisakuStyle.sideMargin)
                    .padding(.top, 16)
                    .padding(.bottom, 28)
                }
            }
        }
        .presentationBackground(Color.keisakuBackground)
        .presentationDragIndicator(.visible)
    }
}

struct KeisakuSheetCard<Content: View>: View {
    var borderColor: Color = .keisakuDivider
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.keisakuCard,
            in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                .strokeBorder(borderColor, lineWidth: KeisakuStyle.strokeWidth)
        )
    }
}

struct KeisakuSheetSectionLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text.uppercased())
            .keisakuFont(10, weight: .light, tracking: .micro, fixed: true)
            .foregroundStyle(Color.keisakuSub)
            .padding(.horizontal, 6)
    }
}

struct KeisakuSheetFooterNote: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .keisakuFont(11)
            .foregroundStyle(Color.keisakuSub.opacity(0.85))
            .lineSpacing(3)
            .padding(.horizontal, 6)
    }
}

struct KeisakuSheetCheckmark: View {
    let isSelected: Bool

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(
                    isSelected ? Color.keisakuAccent : Color.keisakuStrokeMuted,
                    lineWidth: KeisakuStyle.strokeWidth
                )
                .frame(width: 18, height: 18)

            if isSelected {
                Circle()
                    .fill(Color.keisakuAccent)
                    .frame(width: 8, height: 8)
            }
        }
    }
}
