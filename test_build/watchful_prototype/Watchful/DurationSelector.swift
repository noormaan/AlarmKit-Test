import SwiftUI
import UIKit

/// Horizontal ruler row for either Minutes or Seconds (00...59 wrapping).
/// Shows 7 slots (3 on each side) when idle, or 3 slots (1 on each side) when compact/active.
private struct HorizontalRulerRow: View {
    enum Style {
        case minutes
        case seconds
    }

    let style: Style
    let isCompact: Bool
    @Binding var value: Int
    let onWillChange: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var dragStartValue: Int?
    @State private var isHorizontalDragging = false
    @State private var gestureRejected = false
    @State private var selectionFeedback = UISelectionFeedbackGenerator()

    private var offsets: [Int] {
        isCompact ? [-1, 0, 1] : [-3, -2, -1, 0, 1, 2, 3]
    }
    private let dragStepPoints: CGFloat = 34

    var body: some View {
        HStack(spacing: 0) {
            ForEach(offsets, id: \.self) { offset in
                let displayVal = ((value + offset) % 60 + 60) % 60
                Button {
                    guard isEnabled, offset != 0 else { return }
                    onWillChange()
                    selectionFeedback.selectionChanged()
                    selectionFeedback.prepare()
                    withAnimation(.easeOut(duration: 0.14)) {
                        value = displayVal
                    }
                } label: {
                    let fSize = fontSize(for: offset)
                    Text(String(format: "%02d", displayVal))
                        .keisakuFont(fSize, weight: .light, tracking: .number, fixed: true)
                        .monospacedDigit()
                        .foregroundStyle(color(for: offset))
                        .opacity(opacity(for: offset))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, style == .minutes ? 2 : 3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled)
            }
        }
        .frame(height: style == .minutes ? 40 : 28)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 10)
                .onChanged { drag in
                    guard isEnabled, !gestureRejected else { return }
                    if !isHorizontalDragging {
                        // Decide gesture axis once at drag start so vertical scrolls never alter time mid-scroll.
                        if abs(drag.translation.width) > abs(drag.translation.height) * 1.15 {
                            isHorizontalDragging = true
                            dragStartValue = value
                            selectionFeedback.prepare()
                        } else {
                            gestureRejected = true
                            return
                        }
                    }
                    guard let startVal = dragStartValue else { return }
                    // Swiping left moves higher values from the right into the center.
                    let deltaSteps = Int((-drag.translation.width / dragStepPoints).rounded())
                    let nextVal = ((startVal + deltaSteps) % 60 + 60) % 60
                    if nextVal != value {
                        onWillChange()
                        selectionFeedback.selectionChanged()
                        selectionFeedback.prepare()
                        value = nextVal
                    }
                }
                .onEnded { _ in
                    isHorizontalDragging = false
                    gestureRejected = false
                    dragStartValue = nil
                }
        )
        .onAppear {
            selectionFeedback.prepare()
        }
    }

    private func fontSize(for offset: Int) -> CGFloat {
        switch style {
        case .minutes:
            if offset == 0 { return 34 }
            if abs(offset) == 1 { return 22.5 }
            return 21
        case .seconds:
            if offset == 0 { return 21 }
            return 12.5
        }
    }

    private func color(for offset: Int) -> Color {
        switch style {
        case .minutes:
            if offset == 0 { return .keisakuAccent }
            if abs(offset) == 1 { return Color(red: 85/255, green: 85/255, blue: 90/255) }
            return Color(red: 63/255, green: 63/255, blue: 68/255)
        case .seconds:
            if offset == 0 { return .keisakuText }
            if abs(offset) == 1 { return Color(red: 79/255, green: 79/255, blue: 85/255) }
            return Color(red: 54/255, green: 54/255, blue: 58/255)
        }
    }

    private func opacity(for offset: Int) -> Double {
        guard abs(offset) == 3 else { return 1.0 }
        return style == .minutes ? 0.48 : 0.38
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
            Text("MINUTES")
                .keisakuFont(9.5, weight: .light, tracking: .micro, fixed: true)
                .foregroundStyle(Color.keisakuSub.opacity(0.78))

            HorizontalRulerRow(style: .minutes, isCompact: isCompact, value: $minutes) {
                if hours != 0 { hours = 0 }
            }

            HorizontalRulerRow(style: .seconds, isCompact: isCompact, value: $seconds) {
                if hours != 0 { hours = 0 }
            }

            Text("SECONDS")
                .keisakuFont(9.5, weight: .light, tracking: .micro, fixed: true)
                .foregroundStyle(Color.keisakuSub.opacity(0.78))
        }
        .padding(.vertical, 2)
    }
}
