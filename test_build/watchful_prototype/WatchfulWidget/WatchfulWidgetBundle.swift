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

// MARK: - Control Center Button

struct ZenControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.smitjadav.watchful.zenControl") {
            ControlWidgetButton(action: OpenZenControlsIntent()) {
                Label("Zen", systemImage: "bell.and.waves.left.and.right")
            }
        }
        .displayName("Watchful Zen")
        .description("Turn off or pause Zen mode for 1, 2, or 3 hours.")
    }
}
