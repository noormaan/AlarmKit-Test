import SwiftUI
import UIKit

// MARK: - Unified Keisaku × ManageMe Navigation Models

enum UnifiedPracticeMode: String, Equatable {
    case zazen
    case zen
}

enum UnifiedAppScreen: Equatable {
    case zazen
    case zen
    case menu
    case notes
    case learning
}

enum UnifiedRadialAction {
    case menu
    case forward
    case back
}

@MainActor
final class UnifiedLearningController: ObservableObject {
    enum Command: Equatable {
        case back
        case library
        case chapters
        case audio
    }

    @Published var pendingCommand: Command? = nil
    @Published var commandToken: Int = 0

    func send(_ command: Command) {
        pendingCommand = command
        commandToken += 1
    }
}

// MARK: - Uniform 21pt Vector Icons (Matching unified_nav_preview.html 1:1)

enum UnifiedNavIconKind {
    case menuGrid
    case notesDoc
    case backForward
    case plus
    case search
    case command
    case books
    case chapters
    case audio
    case chevronLeft
    case chevronRight
}

struct UnifiedNavVectorIcon: View {
    let kind: UnifiedNavIconKind
    var strokeWidth: CGFloat = 1.5

    var body: some View {
        Canvas { ctx, size in
            let sx = size.width / 24.0
            let sy = size.height / 24.0
            let style = StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round)

            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * sx, y: y * sy) }
            func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: x * sx, y: y * sy, width: w * sx, height: h * sy)
            }

            var p = Path()
            switch kind {
            case .menuGrid:
                let cr = CGSize(width: 1.5 * sx, height: 1.5 * sy)
                p.addRoundedRect(in: r(4, 4, 6.5, 6.5), cornerSize: cr)
                p.addRoundedRect(in: r(13.5, 4, 6.5, 6.5), cornerSize: cr)
                p.addRoundedRect(in: r(4, 13.5, 6.5, 6.5), cornerSize: cr)
                p.addRoundedRect(in: r(13.5, 13.5, 6.5, 6.5), cornerSize: cr)
                ctx.stroke(p, with: .foreground, style: style)

            case .notesDoc:
                p.move(to: pt(6, 3.5))
                p.addLine(to: pt(14.5, 3.5))
                p.addLine(to: pt(19, 8))
                p.addLine(to: pt(19, 20.5))
                p.addLine(to: pt(6, 20.5))
                p.closeSubpath()
                p.move(to: pt(14.5, 3.5))
                p.addLine(to: pt(14.5, 8))
                p.addLine(to: pt(19, 8))
                p.move(to: pt(9, 12.5))
                p.addLine(to: pt(15.5, 12.5))
                p.move(to: pt(9, 16))
                p.addLine(to: pt(13.5, 16))
                ctx.stroke(p, with: .foreground, style: style)

            case .backForward:
                p.move(to: pt(9.5, 6.5)); p.addLine(to: pt(4, 12)); p.addLine(to: pt(9.5, 17.5))
                p.move(to: pt(14.5, 6.5)); p.addLine(to: pt(20, 12)); p.addLine(to: pt(14.5, 17.5))
                ctx.stroke(p, with: .foreground, style: style)

            case .plus:
                p.move(to: pt(12, 3)); p.addLine(to: pt(12, 21))
                p.move(to: pt(3, 12)); p.addLine(to: pt(21, 12))
                ctx.stroke(p, with: .foreground, style: style)

            case .search:
                p.addEllipse(in: r(3, 3, 15, 15))
                p.move(to: pt(15.8, 15.8)); p.addLine(to: pt(21, 21))
                ctx.stroke(p, with: .foreground, style: style)

            case .command:
                p.move(to: pt(2.5, 4)); p.addLine(to: pt(10.5, 12)); p.addLine(to: pt(2.5, 20))
                p.move(to: pt(14, 20)); p.addLine(to: pt(22, 20))
                ctx.stroke(p, with: .foreground, style: style)

            case .books:
                p.move(to: pt(6.5, 3))
                p.addLine(to: pt(20, 3))
                p.addLine(to: pt(20, 20))
                p.addLine(to: pt(6.5, 20))
                p.addArc(center: pt(6.5, 17.5), radius: 2.5 * sx, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
                p.addLine(to: pt(4, 5.5))
                p.addArc(center: pt(6.5, 5.5), radius: 2.5 * sx, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
                p.move(to: pt(4, 17.5))
                p.addLine(to: pt(20, 17.5))
                ctx.stroke(p, with: .foreground, style: style)

            case .chapters:
                p.move(to: pt(8, 6)); p.addLine(to: pt(20, 6))
                p.move(to: pt(8, 12)); p.addLine(to: pt(20, 12))
                p.move(to: pt(8, 18)); p.addLine(to: pt(20, 18))
                ctx.stroke(p, with: .foreground, style: style)
                for cy in [6.0, 12.0, 18.0] as [CGFloat] {
                    let dot = Path(ellipseIn: r(3.5, cy - 1.0, 2.0, 2.0))
                    ctx.fill(dot, with: .foreground)
                }

            case .audio:
                p.move(to: pt(5, 9)); p.addLine(to: pt(9.5, 9)); p.addLine(to: pt(14.5, 5))
                p.addLine(to: pt(14.5, 19)); p.addLine(to: pt(9.5, 15)); p.addLine(to: pt(5, 15))
                p.closeSubpath()
                p.addArc(center: pt(15.2, 12), radius: 3.8 * sx, startAngle: .degrees(-52), endAngle: .degrees(52), clockwise: false)
                var outerArc = Path()
                outerArc.addArc(center: pt(15.2, 12), radius: 6.8 * sx, startAngle: .degrees(-54), endAngle: .degrees(54), clockwise: false)
                p.addPath(outerArc)
                ctx.stroke(p, with: .foreground, style: style)

            case .chevronLeft:
                p.move(to: pt(15, 6)); p.addLine(to: pt(9, 12)); p.addLine(to: pt(15, 18))
                ctx.stroke(p, with: .foreground, style: style)

            case .chevronRight:
                p.move(to: pt(9, 6)); p.addLine(to: pt(15, 12)); p.addLine(to: pt(9, 18))
                ctx.stroke(p, with: .foreground, style: style)
            }
        }
    }
}

struct UnifiedNavIconButtonStyle: ButtonStyle {
    var active: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(
                (active || configuration.isPressed) ? Color.keisakuAccent : Color.keisakuText
            )
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Mode A: Default Nav Bar (Zazen / Zen / Keisaku Menu)
// Left 2/5: Menu Circle + Notes Circle | Right 3/5: Yellow Start/Stop Pill with Zazen (left) & Zen (right) inside

struct UnifiedDefaultNavBar: View {
    let activeScreen: UnifiedAppScreen
    let activePracticeMode: UnifiedPracticeMode
    let actionLabel: String
    let isActionDisabled: Bool
    let onTapMenu: () -> Void
    let onTapNotes: () -> Void
    let onSelectPracticeMode: (UnifiedPracticeMode) -> Void
    let onToggleStartStop: () -> Void

    private let barHeight: CGFloat = KeisakuStyle.dockHeight // 50pt
    private let gap: CGFloat = KeisakuStyle.dockGap          // 10pt
    private let darkInk = Color(red: 8/255, green: 8/255, blue: 10/255)

    var body: some View {
        GeometryReader { geo in
            let totalW = max(240, geo.size.width)
            let rightPillW = totalW * 0.60                                   // Exact 3/5 of nav bar width
            let equalGap = max(8, (totalW - rightPillW - barHeight * 2) / 2) // Equal spacing between circles & pill

            HStack(spacing: equalGap) {
                // Left 2/5: Two exact 50×50 circular buttons (Menu left, Notes right)
                circleNavButton(
                    icon: .menuGrid,
                    isActive: activeScreen == .menu,
                    accessibilityLabel: "Menu",
                    action: onTapMenu
                )
                circleNavButton(
                    icon: .notesDoc,
                    isActive: activeScreen == .notes,
                    accessibilityLabel: "Notes",
                    action: onTapNotes
                )

                // Right 3/5: Yellow Start/Stop Pill with Zazen (left) & Zen (right) icons inside
                HStack(spacing: 4) {
                    // Left inside pill: Keisaku Zazen Crescent
                    Button {
                        onSelectPracticeMode(.zazen)
                    } label: {
                        let selected = activePracticeMode == .zazen
                        KeisakuCrescentMoonShape()
                            .stroke(
                                selected ? darkInk : darkInk.opacity(0.48),
                                style: StrokeStyle(lineWidth: 1.55, lineCap: .round, lineJoin: .round)
                            )
                            .frame(width: 19, height: 19)
                            .frame(width: 42, height: 42)
                            .background(
                                selected ? darkInk.opacity(0.16) : Color.clear,
                                in: Circle()
                            )
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Zazen")

                    // Center inside pill: Start / Stop / Paused
                    Button(action: onToggleStartStop) {
                        Text(actionLabel)
                            .keisakuFont(14.5, weight: .medium, tracking: .text, fixed: true)
                            .foregroundStyle(darkInk.opacity(isActionDisabled ? 0.4 : 1.0))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.horizontal, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isActionDisabled)

                    // Right inside pill: Keisaku 12-Ray Zen Sun
                    Button {
                        onSelectPracticeMode(.zen)
                    } label: {
                        let selected = activePracticeMode == .zen
                        KeisakuSunRaysShape()
                            .stroke(
                                selected ? darkInk : darkInk.opacity(0.48),
                                style: StrokeStyle(lineWidth: 1.55, lineCap: .round, lineJoin: .round)
                            )
                            .frame(width: 19, height: 19)
                            .frame(width: 42, height: 42)
                            .background(
                                selected ? darkInk.opacity(0.16) : Color.clear,
                                in: Circle()
                            )
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Zen")
                }
                .padding(.horizontal, 4)
                .frame(width: rightPillW, height: barHeight)
                .background(
                    Color.keisakuAccent.opacity(isActionDisabled ? 0.45 : 1.0),
                    in: Capsule(style: .continuous)
                )
                .shadow(color: Color.keisakuAccent.opacity(0.22), radius: 12, y: 6)
            }
        }
        .frame(height: barHeight)
    }

    private func circleNavButton(
        icon: UnifiedNavIconKind,
        isActive: Bool,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            UnifiedNavVectorIcon(kind: icon, strokeWidth: 1.5)
                .frame(width: 21, height: 21)
                .foregroundStyle(isActive ? Color.keisakuAccent : Color.keisakuText)
                .frame(width: barHeight, height: barHeight)
                .background(
                    isActive ? Color.keisakuAccent.opacity(0.08) : Color.keisakuCard,
                    in: Circle()
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            isActive ? Color.keisakuAccent.opacity(0.65) : Color.keisakuDivider,
                            lineWidth: KeisakuStyle.strokeWidth
                        )
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

// MARK: - Mode B Right 1/5 Button: Circular Yellow Start/Stop with Crisp White Play / Stop Icon

struct UnifiedMiniStartButton: View {
    let isRunning: Bool
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color.keisakuAccent.opacity(isDisabled ? 0.42 : 1.0))
                    .shadow(color: Color.keisakuAccent.opacity(0.24), radius: 11, y: 6)

                if isRunning {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(Color.white)
                        .frame(width: 11.5, height: 11.5)
                } else {
                    UnifiedPlayTriangleShape()
                        .fill(Color.white)
                        .frame(width: 13, height: 14)
                        .offset(x: 1.2)
                }
            }
            .frame(width: KeisakuStyle.dockHeight, height: KeisakuStyle.dockHeight)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(isRunning ? "Stop Session" : "Start Session")
    }
}

private struct UnifiedPlayTriangleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: - 3-Button Vertical Stacked Popup above Slot 1 (Menu Top / Forward Mid / Back Bottom)

struct UnifiedBackForwardStackPopup: View {
    let onAction: (UnifiedRadialAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            stackRow(icon: .menuGrid, label: "Menu", action: .menu)
            stackRow(icon: .chevronRight, label: "Forward", action: .forward)
            stackRow(icon: .chevronLeft, label: "Back", action: .back)
        }
        .transition(
            .opacity
                .combined(with: .scale(scale: 0.94, anchor: .bottomLeading))
                .combined(with: .offset(y: 8))
        )
    }

    private func stackRow(icon: UnifiedNavIconKind, label: String, action: UnifiedRadialAction) -> some View {
        Button {
            onAction(action)
        } label: {
            HStack(spacing: 10) {
                UnifiedNavVectorIcon(kind: icon, strokeWidth: 1.55)
                    .frame(width: 18, height: 18)
                    .foregroundStyle(Color(red: 230/255, green: 230/255, blue: 234/255))
                    .frame(width: 46, height: 46)
                    .background(Color(red: 23/255, green: 23/255, blue: 27/255), in: Circle())
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: KeisakuStyle.strokeWidth)
                    )
                    .shadow(color: Color.black.opacity(0.65), radius: 12, y: 6)

                Text(label)
                    .font(.custom("Nunito-Light", size: 11.5))
                    .foregroundStyle(Color.keisakuSub)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color(red: 23/255, green: 23/255, blue: 27/255), in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: KeisakuStyle.strokeWidth)
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Mode B: Sub-Screen Nav Bar for Learning (4/5 Left Capsule + 1/5 Yellow Start/Stop Circle)

struct UnifiedLearningNavBar: View {
    @Binding var isRadialOpen: Bool
    let isSessionRunning: Bool
    let isStartDisabled: Bool
    let onTapLibrary: () -> Void
    let onTapChapters: () -> Void
    let onTapAudio: () -> Void
    let onToggleStartStop: () -> Void

    var body: some View {
        HStack(spacing: KeisakuStyle.dockGap) {
            HStack(spacing: 0) {
                subIconButton(.backForward, isActive: isRadialOpen) {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                        isRadialOpen.toggle()
                    }
                }
                subIconButton(.books) {
                    isRadialOpen = false
                    onTapLibrary()
                }
                subIconButton(.chapters) {
                    isRadialOpen = false
                    onTapChapters()
                }
                subIconButton(.audio) {
                    isRadialOpen = false
                    onTapAudio()
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: KeisakuStyle.dockHeight)
            .background(Color.keisakuCard, in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
            )

            UnifiedMiniStartButton(
                isRunning: isSessionRunning,
                isDisabled: isStartDisabled,
                action: onToggleStartStop
            )
        }
    }

    private func subIconButton(
        _ kind: UnifiedNavIconKind,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            UnifiedNavVectorIcon(kind: kind, strokeWidth: 1.5)
                .frame(width: 21, height: 21)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(UnifiedNavIconButtonStyle(active: isActive))
    }
}
