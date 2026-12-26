import SwiftUI
import UIKit

/// Dual-app container launcher ("Test App") hosting two fully independent apps inside one bundle
/// so both can run on a free Apple provisioning profile with full AlarmKit & iCloud access:
///   1. Keisaku  — Zazen, Zen Bells, Learning, Masters
///   2. ManageMe — Obsidian Vault Notes, Day Planner (AlarmKit), Bases
struct TestAppLauncherView: View {
    private enum HostedApp: String {
        case keisaku
        case manageMe
    }

    @State private var activeApp: HostedApp? = nil

    var body: some View {
        ZStack {
            Color.keisakuBackground.ignoresSafeArea()

            switch activeApp {
            case .keisaku:
                ContentView(onReturnToLauncher: {
                    switchToLauncher()
                })
                .transition(.opacity)

            case .manageMe:
                ManageMeAppView(onReturnToLauncher: {
                    switchToLauncher()
                })
                .transition(.opacity)

            case nil:
                launcherHome
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.24), value: activeApp)
    }

    private func switchToLauncher() {
        let fb = UIImpactFeedbackGenerator(style: .light)
        fb.impactOccurred()
        UIApplication.shared.isIdleTimerDisabled = false
        withAnimation(.easeInOut(duration: 0.24)) {
            activeApp = nil
        }
    }

    private func launch(_ app: HostedApp) {
        let fb = UIImpactFeedbackGenerator(style: .light)
        fb.impactOccurred()
        withAnimation(.easeInOut(duration: 0.24)) {
            activeApp = app
        }
    }

    // MARK: - Launcher Home

    private var launcherHome: some View {
        VStack(alignment: .leading, spacing: 24) {
            Spacer(minLength: 36)

            VStack(alignment: .leading, spacing: 6) {
                Text("TEST APP")
                    .keisakuFont(10.5, weight: .light, tracking: .micro, fixed: true)
                    .foregroundStyle(Color.keisakuAccent)

                Text("Select an app")
                    .keisakuFont(26, tracking: .text)
                    .foregroundStyle(Color.keisakuText)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 14) {
                launcherAppCard(
                    title: "Keisaku",
                    subtitle: "Zazen · Zen Bells · Learning",
                    badge: "MEDITATION",
                    icon: { KeisakuLauncherIcon() }
                ) {
                    launch(.keisaku)
                }

                launcherAppCard(
                    title: "ManageMe",
                    subtitle: "Obsidian Notes · Day Planner · Bases",
                    badge: "WORKSPACE",
                    icon: { ManageMeLauncherIcon() }
                ) {
                    launch(.manageMe)
                }
            }

            Spacer(minLength: 40)

            Text("Shared Test Container · Isolated AlarmKit & Vault Storage")
                .keisakuFont(10.5, tracking: .text)
                .foregroundStyle(Color.keisakuSub.opacity(0.7))
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.bottom, 16)
        }
        .padding(.horizontal, KeisakuStyle.sideMargin)
    }

    private func launcherAppCard<Icon: View>(
        title: String,
        subtitle: String,
        badge: String,
        @ViewBuilder icon: () -> Icon,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.keisakuCardOff)
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.keisakuAccent.opacity(0.6), lineWidth: KeisakuStyle.strokeWidth)
                    icon()
                        .frame(width: 28, height: 28)
                }
                .frame(width: 60, height: 60)

                VStack(alignment: .leading, spacing: 4) {
                    Text(badge)
                        .keisakuFont(9.5, weight: .light, tracking: .micro, fixed: true)
                        .foregroundStyle(Color.keisakuAccent)

                    Text(title)
                        .keisakuFont(20, tracking: .text)
                        .foregroundStyle(Color.keisakuText)

                    Text(subtitle)
                        .keisakuFont(12, tracking: .text)
                        .foregroundStyle(Color.keisakuSub)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                KeisakuChevron(color: .keisakuSub)
                    .rotationEffect(.degrees(-90))
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color.keisakuCard,
                in: RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous)
                    .strokeBorder(Color.keisakuDivider, lineWidth: KeisakuStyle.strokeWidth)
            )
            .contentShape(RoundedRectangle(cornerRadius: KeisakuStyle.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 1pt Minimalist Launcher Icons

private struct KeisakuLauncherIcon: View {
    var body: some View {
        KeisakuCrescentMoonShape()
            .stroke(
                Color.keisakuAccent,
                style: StrokeStyle(lineWidth: KeisakuStyle.strokeWidth, lineCap: .round, lineJoin: .round)
            )
    }
}

private struct ManageMeLauncherIcon: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let sx = w / 24.0
            let sy = h / 24.0
            let style = StrokeStyle(lineWidth: KeisakuStyle.strokeWidth, lineCap: .round, lineJoin: .round)

            let frame = Path(roundedRect: CGRect(x: 3.5 * sx, y: 3.5 * sy, width: 17 * sx, height: 17 * sy), cornerRadius: 4 * sx)
            ctx.stroke(frame, with: .color(Color.keisakuAccent), style: style)

            var lines = Path()
            // Top divider (YAML header)
            lines.move(to: CGPoint(x: 3.5 * sx, y: 9.5 * sy))
            lines.addLine(to: CGPoint(x: 20.5 * sx, y: 9.5 * sy))
            // Two minimal note lines below
            lines.move(to: CGPoint(x: 7.5 * sx, y: 13.5 * sy))
            lines.addLine(to: CGPoint(x: 16.5 * sx, y: 13.5 * sy))
            lines.move(to: CGPoint(x: 7.5 * sx, y: 16.8 * sy))
            lines.addLine(to: CGPoint(x: 13.5 * sx, y: 16.8 * sy))
            ctx.stroke(lines, with: .color(Color.keisakuSub), style: style)
        }
    }
}
