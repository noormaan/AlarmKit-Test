import Foundation
import SwiftUI
#if canImport(AlarmKit)
import AlarmKit
#endif

/// Dedicated AlarmKit scheduler for Obsidian Day Planner time blocks.
/// Uses its own UserDefaults ID namespace (`keisaku.planner.scheduledAlarmIDs`) so it never collides with Zen bells.
/// Each scheduled block fires with Stop and Snooze (countdown) buttons on the Lock Screen & Dynamic Island.
@MainActor
final class DayPlannerAlarmManager: ObservableObject {
    static let shared = DayPlannerAlarmManager()

    private enum Keys {
        static let enabled = "keisaku.planner.alarmsEnabled"
        static let snoozeMinutes = "keisaku.planner.snoozeMinutes"
        static let useBellSound = "keisaku.planner.useBellSound"
        static let scheduledIDs = "keisaku.planner.scheduledAlarmIDs"
    }

    @Published var isAlarmsEnabled: Bool {
        didSet { UserDefaults.standard.set(isAlarmsEnabled, forKey: Keys.enabled) }
    }

    @Published var snoozeMinutes: Int {
        didSet { UserDefaults.standard.set(snoozeMinutes, forKey: Keys.snoozeMinutes) }
    }

    @Published var useBellSound: Bool {
        didSet { UserDefaults.standard.set(useBellSound, forKey: Keys.useBellSound) }
    }

    @Published private(set) var scheduledCount: Int = 0
    @Published private(set) var nextBlockTitle: String? = nil
    @Published private(set) var nextBlockDate: Date? = nil
    @Published private(set) var errorNotice: String? = nil

    private var syncGeneration: Int = 0
    private let defaults = UserDefaults.standard

    private init() {
        let hasEnabled = UserDefaults.standard.object(forKey: Keys.enabled) != nil
        self.isAlarmsEnabled = hasEnabled ? UserDefaults.standard.bool(forKey: Keys.enabled) : true
        let savedSnooze = UserDefaults.standard.integer(forKey: Keys.snoozeMinutes)
        self.snoozeMinutes = savedSnooze > 0 ? savedSnooze : 5
        let hasBell = UserDefaults.standard.object(forKey: Keys.useBellSound) != nil
        self.useBellSound = hasBell ? UserDefaults.standard.bool(forKey: Keys.useBellSound) : true
    }

    func syncAlarms(for blocks: [DayPlannerBlock], on date: Date) async {
        syncGeneration += 1
        let generation = syncGeneration
        errorNotice = nil

        cancelPlannerAlarmsOnly()

        guard isAlarmsEnabled else {
            scheduledCount = 0
            nextBlockTitle = nil
            nextBlockDate = nil
            return
        }

        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: date)
        let now = Date()

        let upcoming: [(block: DayPlannerBlock, fireDate: Date)] = blocks
            .filter { !$0.isCompleted }
            .compactMap { block in
                guard let fire = cal.date(byAdding: .minute, value: block.startMinutes, to: dayStart),
                      fire > now else { return nil }
                return (block, fire)
            }
            .sorted { $0.fireDate < $1.fireDate }

        guard !upcoming.isEmpty else {
            scheduledCount = 0
            nextBlockTitle = nil
            nextBlockDate = nil
            return
        }

        #if canImport(AlarmKit)
        let manager = AlarmManager.shared
        do {
            let auth = try await manager.requestAuthorization()
            guard auth == .authorized else {
                errorNotice = "Allow Alarms permission in Settings to ring for Day Planner blocks."
                return
            }
        } catch {
            errorNotice = "Alarm permission error: \(error.localizedDescription)"
            return
        }

        var scheduledIDs: [String] = []
        let snoozeSeconds = TimeInterval(max(1, snoozeMinutes) * 60)

        for item in upcoming {
            guard generation == syncGeneration else {
                for rawID in scheduledIDs {
                    if let uuid = UUID(uuidString: rawID) { try? manager.cancel(id: uuid) }
                }
                return
            }

            let id = UUID()
            let titleText = item.block.title.isEmpty ? item.block.formattedTimeRange : item.block.title
            let stopBtn = AlarmButton(
                text: "Stop",
                textColor: .white,
                systemImageName: "stop.circle"
            )
            let snoozeBtn = AlarmButton(
                text: "Snooze",
                textColor: .white,
                systemImageName: "zzz"
            )
            let alert = AlarmPresentation.Alert(
                title: LocalizedStringResource(stringLiteral: titleText),
                stopButton: stopBtn,
                secondaryButton: snoozeBtn,
                secondaryButtonBehavior: .countdown
            )
            let countdown = AlarmPresentation.Countdown(
                title: LocalizedStringResource(stringLiteral: "\(titleText) (Snoozed)")
            )
            let attributes = AlarmAttributes(
                presentation: AlarmPresentation(alert: alert, countdown: countdown),
                metadata: WatchfulAlarmMetadata(label: titleText),
                tintColor: .keisakuAccent
            )
            let config = AlarmManager.AlarmConfiguration(
                countdownDuration: Alarm.CountdownDuration(preAlert: nil, postAlert: snoozeSeconds),
                schedule: .fixed(item.fireDate),
                attributes: attributes,
                stopIntent: nil,
                secondaryIntent: nil,
                sound: useBellSound ? .named("bell.caf") : .named("silence.caf")
            )

            do {
                _ = try await manager.schedule(id: id, configuration: config)
                scheduledIDs.append(id.uuidString)
            } catch {
                if scheduledIDs.isEmpty {
                    errorNotice = "Could not schedule block alarm: \(error.localizedDescription)"
                }
                break
            }
        }

        guard generation == syncGeneration else { return }
        defaults.set(scheduledIDs, forKey: Keys.scheduledIDs)
        scheduledCount = scheduledIDs.count
        nextBlockTitle = upcoming.first?.block.title
        nextBlockDate = upcoming.first?.fireDate
        #else
        // Simulator / non-AlarmKit preview fallback
        scheduledCount = upcoming.count
        nextBlockTitle = upcoming.first?.block.title
        nextBlockDate = upcoming.first?.fireDate
        #endif
    }

    func cancelPlannerAlarmsOnly() {
        #if canImport(AlarmKit)
        let manager = AlarmManager.shared
        let stored = defaults.stringArray(forKey: Keys.scheduledIDs) ?? []
        for rawID in stored {
            if let uuid = UUID(uuidString: rawID) {
                try? manager.cancel(id: uuid)
            }
        }
        #endif
        defaults.set([String](), forKey: Keys.scheduledIDs)
        scheduledCount = 0
        nextBlockTitle = nil
        nextBlockDate = nil
    }
}
