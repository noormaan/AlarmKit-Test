import AlarmKit
import SwiftUI
import WidgetKit

@main
struct WatchfulWidgetBundle: WidgetBundle {
    var body: some Widget {
        WatchfulAlarmLiveActivity()
        ZenLockScreenWidget()
        ZenControlWidget()
    }
}

// MARK: - AlarmKit Live Activity (required for Zen alarms)

struct WatchfulAlarmLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<WatchfulAlarmMetadata>.self) { context in
            HStack {
                Image(systemName: "bell.fill")
                    .foregroundStyle(.white)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.metadata?.label ?? "I am Awareness")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Watchful")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()
            .activityBackgroundTint(.black)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "bell.fill")
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.metadata?.label ?? "I am Awareness")
                        .font(.headline)
                }
            } compactLeading: {
                Image(systemName: "bell.fill")
            } compactTrailing: {
                Text("Z")
                    .font(.caption2)
            } minimal: {
                Image(systemName: "bell.fill")
            }
        }
    }
}

// MARK: - 12-Tick Radial Watchful Ring (exact proportions from App_Icon.svg)

struct WatchfulRadialRing: View {
    let size: CGFloat
    let completedTicks: Int
    let isActive: Bool

    var body: some View {
        // App_Icon.svg normalized to tight outer diameter (~700 units):
        // capsule width = 50, capsule length = 166.7, outer edge = 347.6 from center.
        let scale = size / 700.0
        let capsuleW = 50.0 * scale
        let capsuleH = 166.7 * scale
        let centerOffset = (347.6 - 166.7 / 2.0) * scale

        ZStack {
            ForEach(0..<12, id: \.self) { index in
                let isLit = isActive && index < completedTicks
                Capsule()
                    .fill(.primary)
                    .opacity(isLit ? 1.0 : 0.26)
                    .frame(width: capsuleW, height: capsuleH)
                    .offset(y: -centerOffset)
                    .rotationEffect(.degrees(Double(index) * 30.0))
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Lock Screen Widget (2 of 4 slots: accessoryRectangular)

struct ZenStatusEntry: TimelineEntry {
    let date: Date
    let snapshot: ZenLockScreenSnapshot
}

struct ZenStatusTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> ZenStatusEntry {
        ZenStatusEntry(
            date: Date(),
            snapshot: ZenLockScreenSnapshot(
                status: "Active",
                subtitle: "Next cue at 7:15 PM",
                isActive: true,
                completedTicks: 7
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (ZenStatusEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        Task { @MainActor in
            let now = Date()
            let snapshot = ZenManager.shared.lockScreenSnapshot(at: now)
            completion(ZenStatusEntry(date: now, snapshot: snapshot))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ZenStatusEntry>) -> Void) {
        Task { @MainActor in
            let now = Date()
            let upcoming = ZenManager.shared.upcomingAlarmDatesFromSystem(after: now)
            let intervalSec = ZenManager.shared.inferredIntervalSeconds(from: upcoming)

            var entryDates: [Date] = [now]

            // Pre-schedule 12 ticking steps across the next 3 cues so the ring ticks
            // clockwise cleanly on the Lock Screen without waking the app.
            for fireDate in upcoming.prefix(3) {
                let cycleStart = fireDate.addingTimeInterval(-intervalSec)
                for step in 0...12 {
                    let tickDate = cycleStart.addingTimeInterval((Double(step) / 12.0) * intervalSec)
                    if tickDate > now && tickDate < fireDate {
                        entryDates.append(tickDate)
                    }
                }
                entryDates.append(fireDate.addingTimeInterval(2))
            }

            // Also include transitions for subsequent cues beyond the first 3.
            for fireDate in upcoming.dropFirst(3).prefix(10) {
                entryDates.append(fireDate.addingTimeInterval(2))
            }

            let sortedDates = Array(Set(entryDates)).sorted()
            let entries = sortedDates.map { date in
                ZenStatusEntry(
                    date: date,
                    snapshot: ZenManager.shared.lockScreenSnapshot(at: date, upcomingDates: upcoming)
                )
            }

            completion(Timeline(entries: entries, policy: .atEnd))
        }
    }
}

struct ZenLockScreenWidgetView: View {
    let entry: ZenStatusEntry

    var body: some View {
        HStack(spacing: 8) {
            WatchfulRadialRing(
                size: 48,
                completedTicks: entry.snapshot.completedTicks,
                isActive: entry.snapshot.isActive
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.snapshot.status)
                    .font(.system(size: 24, weight: .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(entry.snapshot.subtitle)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) {
            Color.clear
        }
    }
}

struct ZenLockScreenWidget: Widget {
    let kind: String = "com.smitjadav.watchful.zenLockScreen"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ZenStatusTimelineProvider()) { entry in
            ZenLockScreenWidgetView(entry: entry)
        }
        .configurationDisplayName("Zen Status")
        .description("Shows Zen status and a 12-tick cue progress ring on your Lock Screen.")
        .supportedFamilies([.accessoryRectangular])
    }
}

// MARK: - Control Center Silent Tap-to-Cycle Button

struct ZenControlValueProvider: ControlValueProvider {
    var previewValue: ZenControlSnapshot {
        ZenControlSnapshot(title: "Zen · On", symbol: "bell.and.waves.left.and.right")
    }

    func currentValue() async throws -> ZenControlSnapshot {
        await MainActor.run {
            ZenManager.shared.controlSnapshot()
        }
    }
}

struct ZenControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(
            kind: zenControlWidgetKind,
            provider: ZenControlValueProvider()
        ) { snapshot in
            ControlWidgetButton(action: CycleZenStateIntent()) {
                Label(snapshot.title, systemImage: snapshot.symbol)
            }
        }
        .displayName("Watchful Zen")
        .description("Tap to cycle Zen: On → 1h → 2h → 3h → Off without opening the app.")
    }
}
