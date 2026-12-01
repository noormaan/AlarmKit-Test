import AlarmKit
import SwiftUI
import WidgetKit

@main
struct WatchfulWidgetBundle: WidgetBundle {
    var body: some Widget {
        WatchfulAlarmLiveActivity()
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
