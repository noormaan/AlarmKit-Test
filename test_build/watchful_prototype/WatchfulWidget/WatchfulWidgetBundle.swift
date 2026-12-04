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
                    .foregroundStyle(Color.keisakuAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.metadata?.label ?? "Be Conscious")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Keisaku")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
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
                        .foregroundStyle(Color.keisakuAccent)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.metadata?.label ?? "Be Conscious")
                        .font(.headline)
                        .foregroundStyle(.white)
                }
            } compactLeading: {
                Image(systemName: "bell.fill")
                    .foregroundStyle(Color.keisakuAccent)
            } compactTrailing: {
                Text("K")
                    .font(.caption2)
                    .foregroundStyle(.white)
            } minimal: {
                Image(systemName: "bell.fill")
                    .foregroundStyle(Color.keisakuAccent)
            }
        }
    }
}

// MARK: - Lock Screen Widget (2 of 4 slots: accessoryRectangular, text-only)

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
                isActive: true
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
            for fireDate in upcoming.prefix(16) {
                // Transition smoothly from Paused -> Active when a pause window ends.
                let activeTransition = fireDate.addingTimeInterval(-intervalSec)
                if activeTransition > now {
                    entryDates.append(activeTransition)
                }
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
        HStack(spacing: 12) {
            Capsule()
                .fill(.primary)
                .opacity(entry.snapshot.isActive ? 1.0 : 0.30)
                .frame(width: 4, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.snapshot.status)
                    .font(.system(size: 30, weight: .regular))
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
        .description("Shows whether Keisaku Zen is Active, Paused, or Inactive on your Lock Screen.")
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
        .displayName("Keisaku Zen")
        .description("Tap to cycle Zen: On → 1h → 2h → 3h → Off without opening Keisaku.")
    }
}
