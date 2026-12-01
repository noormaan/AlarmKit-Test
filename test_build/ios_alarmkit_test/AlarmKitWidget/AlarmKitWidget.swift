import WidgetKit
import SwiftUI
import AlarmKit

@main
struct AlarmKitWidgetBundle: WidgetBundle {
    var body: some Widget {
        WatchfulAlarmLiveActivity()
    }
}

struct WatchfulAlarmLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<WatchfulAlarmMetadata>.self) { context in
            HStack {
                Image(systemName: "bell.fill")
                    .foregroundStyle(.white)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.metadata?.label ?? "Watchful")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Awareness Cue")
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
                    Text(context.attributes.metadata?.label ?? "Watchful")
                        .font(.headline)
                }
            } compactLeading: {
                Image(systemName: "bell.fill")
            } compactTrailing: {
                Text("W")
                    .font(.caption2)
            } minimal: {
                Image(systemName: "bell.fill")
            }
        }
    }
}
