import SwiftUI
import UIKit

// MARK: - Keisaku Design Tokens

extension Color {
    static let keisakuBackground = Color(red: 12/255, green: 12/255, blue: 13/255)      // #0C0C0D
    static let keisakuCard = Color(red: 19/255, green: 19/255, blue: 21/255)            // #131315
    static let keisakuCardOff = Color(red: 15/255, green: 15/255, blue: 17/255)         // #0F0F11
    static let keisakuChartBg = Color(red: 15/255, green: 15/255, blue: 17/255)         // #0F0F11
    static let keisakuDivider = Color.white.opacity(0.06)                               // rgba(255,255,255,0.06)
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

    @Environment(\.isEnabled) private var envEnabled
    private var effectivelyDisabled: Bool { isDisabled || !envEnabled }

    var body: some View {
        let w = KeisakuStyle.toggleWidth
        let h = KeisakuStyle.toggleHeight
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

// MARK: - Toggle-Style Outline Slider (matches KeisakuToggle)

struct KeisakuSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var isDisabled: Bool = false

    @Environment(\.isEnabled) private var envEnabled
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
                    .strokeBorder(Color.keisakuStrokeMuted, lineWidth: KeisakuStyle.strokeWidth)
                    .background(Color.clear)

                Circle()
                    .fill(effectivelyDisabled ? Color.keisakuGrey : Color.keisakuAccent)
                    .frame(width: knobSize, height: knobSize)
                    .offset(x: knobX)
            }
            .frame(width: geo.size.width, height: trackHeight)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard !effectivelyDisabled else { return }
                        let rawX = drag.location.x - inset - knobSize / 2.0
                        let fraction = max(0, min(1, rawX / usableTravel))
                        let span = range.upperBound - range.lowerBound
                        let rawValue = range.lowerBound + Double(fraction) * span
                        let snapped: Double
                        if step > 0 {
                            let steps = ((rawValue - range.lowerBound) / step).rounded()
                            snapped = max(range.lowerBound, min(range.upperBound, range.lowerBound + steps * step))
                        } else {
                            snapped = max(range.lowerBound, min(range.upperBound, rawValue))
                        }
                        if abs(snapped - value) > 0.0001 {
                            selectionFeedback.selectionChanged()
                            selectionFeedback.prepare()
                            value = snapped
                        }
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

// MARK: - Thin 1pt Dock Icons (matching SVG preview)

struct ZazenDockIcon: View {
    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(lineWidth: KeisakuStyle.strokeWidth)
                .frame(width: 15, height: 15)
            Circle()
                .fill()
                .frame(width: 5.5, height: 5.5)
        }
        .frame(width: 19, height: 19)
    }
}

struct ZenBellShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }

        var path = Path()
        // Bell dome & flare (Lucide 24x24 bell geometry using explicit Beziers)
        path.move(to: pt(18, 8))
        path.addCurve(to: pt(12, 2), control1: pt(18, 4.686), control2: pt(15.314, 2))
        path.addCurve(to: pt(6, 8), control1: pt(8.686, 2), control2: pt(6, 4.686))
        path.addCurve(to: pt(3, 17), control1: pt(6, 15), control2: pt(3, 17))
        path.addLine(to: pt(21, 17))
        path.addCurve(to: pt(18, 8), control1: pt(21, 17), control2: pt(18, 15))

        // Clapper arc at bottom
        path.move(to: pt(13.73, 21))
        path.addCurve(to: pt(10.27, 21), control1: pt(13.0, 22.2), control2: pt(11.0, 22.2))

        return path
    }
}

struct ZenDockIcon: View {
    var body: some View {
        ZenBellShape()
            .stroke(
                style: StrokeStyle(
                    lineWidth: KeisakuStyle.strokeWidth,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
            .frame(width: 19, height: 19)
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
