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
                isInactive: false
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
            var entries: [ZenStatusEntry] = [
                ZenStatusEntry(
                    date: now,
                    snapshot: ZenManager.shared.lockScreenSnapshot(at: now, upcomingDates: upcoming)
                )
            ]

            // Add timeline transitions right after each upcoming alarm so the next cue
            // time updates automatically on the Lock Screen without waking the app.
            for fireDate in upcoming.prefix(16) {
                let afterFire = fireDate.addingTimeInterval(2)
                entries.append(
                    ZenStatusEntry(
                        date: afterFire,
                        snapshot: ZenManager.shared.lockScreenSnapshot(at: afterFire, upcomingDates: upcoming)
                    )
                )
            }

            completion(Timeline(entries: entries, policy: .atEnd))
        }
    }
}

struct ZenLockScreenWidgetView: View {
    let entry: ZenStatusEntry

    var body: some View {
        Group {
            if entry.snapshot.isInactive {
                Button(intent: ResumeZenIntent()) {
                    labelContent
                }
                .buttonStyle(.plain)
            } else {
                labelContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) {
            Color.clear
        }
    }

    private var labelContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.snapshot.status)
                .font(.system(size: 24, weight: .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(entry.snapshot.subtitle)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ZenLockScreenWidget: Widget {
    let kind: String = "com.smitjadav.watchful.zenLockScreen"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ZenStatusTimelineProvider()) { entry in
            ZenLockScreenWidgetView(entry: entry)
        }
        .configurationDisplayName("Zen Status")
        .description("Shows whether Zen is Active, Paused, or Inactive on your Lock Screen.")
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
