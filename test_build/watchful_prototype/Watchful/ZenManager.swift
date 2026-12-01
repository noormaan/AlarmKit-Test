import ActivityKit
import AlarmKit
import Combine
import Foundation
import SwiftUI

enum ZenSoundMode: String, CaseIterable, Identifiable {
    case silent
    case bell

    var id: String { rawValue }

    var title: String {
        switch self {
        case .silent: return "Haptic only"
        case .bell: return "Watchful Bell"
        }
    }

    var alertSound: AlertConfiguration.AlertSound {
        switch self {
        case .silent: return .named("silence.caf")
        case .bell: return .named("bell.caf")
        }
    }
}

/// Manages Zen mode: AlarmKit alarms at a fixed 5–120 min interval inside the user's
/// active daily window, with support for temporary pauses (1h / 2h / 3h) and automatic
/// pausing while Zazen is running.
@MainActor
final class ZenManager: ObservableObject {
    static let intervalOptions: [Int] = Array(stride(from: 5, through: 120, by: 5))
    private static let maxScheduledBatch = 64

    @Published var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Keys.isEnabled) }
    }

    @Published var intervalMinutes: Int {
        didSet { defaults.set(intervalMinutes, forKey: Keys.intervalMinutes) }
    }

    /// Minutes since midnight (0...1439)
    @Published var startMinutesOfDay: Int {
        didSet { defaults.set(startMinutesOfDay, forKey: Keys.startMinutesOfDay) }
    }

    /// Minutes since midnight (0...1439)
    @Published var endMinutesOfDay: Int {
        didSet { defaults.set(endMinutesOfDay, forKey: Keys.endMinutesOfDay) }
    }

    @Published var soundMode: ZenSoundMode {
        didSet { defaults.set(soundMode.rawValue, forKey: Keys.soundMode) }
    }

    @Published private(set) var pausedUntil: Date? {
        didSet {
            if let pausedUntil {
                defaults.set(pausedUntil.timeIntervalSince1970, forKey: Keys.pausedUntil)
            } else {
                defaults.removeObject(forKey: Keys.pausedUntil)
            }
        }
    }

    @Published private(set) var pausedForZazen: Bool = false
    @Published private(set) var nextFireDate: Date?
    @Published private(set) var scheduledCount: Int = 0
    @Published private(set) var errorNotice: String?

    private let manager = AlarmManager.shared
    private let defaults = UserDefaults.standard

    private enum Keys {
        static let isEnabled = "zen.isEnabled"
        static let intervalMinutes = "zen.intervalMinutes"
        static let startMinutesOfDay = "zen.startMinutesOfDay"
        static let endMinutesOfDay = "zen.endMinutesOfDay"
        static let soundMode = "zen.soundMode"
        static let pausedUntil = "zen.pausedUntil"
        static let scheduledIDs = "zen.scheduledIDs"
    }

    init() {
        let d = UserDefaults.standard
        self.isEnabled = d.bool(forKey: Keys.isEnabled)

        let savedInterval = d.integer(forKey: Keys.intervalMinutes)
        self.intervalMinutes = Self.intervalOptions.contains(savedInterval) ? savedInterval : 15

        if d.object(forKey: Keys.startMinutesOfDay) != nil {
            self.startMinutesOfDay = d.integer(forKey: Keys.startMinutesOfDay)
        } else {
            self.startMinutesOfDay = 7 * 60 // 07:00
        }

        if d.object(forKey: Keys.endMinutesOfDay) != nil {
            self.endMinutesOfDay = d.integer(forKey: Keys.endMinutesOfDay)
        } else {
            self.endMinutesOfDay = 22 * 60 // 22:00
        }

        if let raw = d.string(forKey: Keys.soundMode), let mode = ZenSoundMode(rawValue: raw) {
            self.soundMode = mode
        } else {
            self.soundMode = .silent
        }

        if d.object(forKey: Keys.pausedUntil) != nil {
            let date = Date(timeIntervalSince1970: d.double(forKey: Keys.pausedUntil))
            self.pausedUntil = date > Date() ? date : nil
        } else {
            self.pausedUntil = nil
        }
    }

    // MARK: - DatePicker bindings

    var startTimeDate: Date {
        get { dateFromMinutesOfDay(startMinutesOfDay) }
        set { startMinutesOfDay = minutesOfDay(from: newValue) }
    }

    var endTimeDate: Date {
        get { dateFromMinutesOfDay(endMinutesOfDay) }
        set { endMinutesOfDay = minutesOfDay(from: newValue) }
    }

    var isTemporarilyPaused: Bool {
        guard let pausedUntil else { return false }
        return pausedUntil > Date()
    }

    var statusSummary: String {
        if !isEnabled {
            return "Off"
        }
        if pausedForZazen {
            return "Paused while Zazen is running"
        }
        if let pausedUntil, pausedUntil > Date() {
            return "Paused until \(formattedTime(pausedUntil))"
        }
        if let nextFireDate {
            return "Next cue at \(formattedTime(nextFireDate))"
        }
        return "Active"
    }

    // MARK: - User Actions

    func setEnabled(_ enabled: Bool) async {
        errorNotice = nil
        isEnabled = enabled
        if !enabled {
            pausedUntil = nil
            cancelAllScheduledAlarms()
            return
        }
        pausedUntil = nil
        await reconcileSchedule()
    }

    func pause(hours: Int) async {
        errorNotice = nil
        isEnabled = true
        pausedUntil = Date().addingTimeInterval(TimeInterval(hours * 3600))
        await reconcileSchedule()
    }

    func resumeNow() async {
        errorNotice = nil
        isEnabled = true
        pausedUntil = nil
        await reconcileSchedule()
    }

    func turnOff() async {
        errorNotice = nil
        isEnabled = false
        pausedUntil = nil
        cancelAllScheduledAlarms()
    }

    func pauseForZazen() {
        pausedForZazen = true
        cancelAllScheduledAlarms()
    }

    func resumeFromZazen() async {
        pausedForZazen = false
        if isEnabled {
            await reconcileSchedule()
        }
    }

    func applySettingsChange() async {
        guard isEnabled else { return }
        await reconcileSchedule()
    }

    func refreshOnForeground() async {
        if let pausedUntil, pausedUntil <= Date() {
            self.pausedUntil = nil
        }
        guard isEnabled, !pausedForZazen else { return }
        await reconcileSchedule()
    }

    // MARK: - AlarmKit Scheduling

    private func ensureAuthorized() async -> Bool {
        switch manager.authorizationState {
        case .authorized:
            return true
        case .notDetermined:
            do {
                let state = try await manager.requestAuthorization()
                if state == .authorized {
                    return true
                }
                errorNotice = "Alarm permission was not granted."
                return false
            } catch {
                errorNotice = "Alarm permission error: \(error.localizedDescription)"
                return false
            }
        case .denied:
            errorNotice = "Alarm permission is off. Enable it in iPhone Settings."
            return false
        @unknown default:
            errorNotice = "Unable to check alarm permission."
            return false
        }
    }

    private func reconcileSchedule() async {
        cancelAllScheduledAlarms()

        guard isEnabled, !pausedForZazen else { return }
        guard await ensureAuthorized() else {
            isEnabled = false
            return
        }

        let now = Date()
        if let pausedUntil, pausedUntil <= now {
            self.pausedUntil = nil
        }

        let earliest = max(now.addingTimeInterval(5), pausedUntil ?? now)
        let fireDates = computeUpcomingFireDates(
            now: now,
            earliestAllowed: earliest,
            maxCount: Self.maxScheduledBatch
        )

        guard !fireDates.isEmpty else {
            nextFireDate = nil
            scheduledCount = 0
            return
        }

        let stopButton = AlarmButton(
            text: "Aware",
            textColor: .white,
            systemImageName: "circle.inset.filled"
        )
        let alert = AlarmPresentation.Alert(
            title: "I am Awareness",
            stopButton: stopButton
        )
        let attributes = AlarmAttributes(
            presentation: AlarmPresentation(alert: alert),
            metadata: WatchfulAlarmMetadata(label: "I am Awareness"),
            tintColor: .white
        )

        var newIDs: [UUID] = []
        for fireDate in fireDates {
            let id = UUID()
            let config = AlarmManager.AlarmConfiguration.alarm(
                schedule: .fixed(fireDate),
                attributes: attributes,
                stopIntent: nil,
                secondaryIntent: nil,
                sound: soundMode.alertSound
            )
            do {
                _ = try await manager.schedule(id: id, configuration: config)
                newIDs.append(id)
            } catch {
                // Stop gracefully if we hit iOS's internal alarm cap, keeping already-scheduled slots.
                if newIDs.isEmpty {
                    errorNotice = "Could not schedule Zen alarms: \(error.localizedDescription)"
                }
                break
            }
        }

        saveScheduledIDs(newIDs)
        scheduledCount = newIDs.count
        nextFireDate = newIDs.isEmpty ? nil : fireDates.first
    }

    private func cancelAllScheduledAlarms() {
        var idsToCancel = Set(loadScheduledIDs())
        if let systemAlarms = try? manager.alarms {
            for alarm in systemAlarms {
                idsToCancel.insert(alarm.id)
            }
        }
        for id in idsToCancel {
            try? manager.cancel(id: id)
        }
        saveScheduledIDs([])
        scheduledCount = 0
        nextFireDate = nil
    }

    // MARK: - Window Calculation

    private func computeUpcomingFireDates(
        now: Date,
        earliestAllowed: Date,
        maxCount: Int
    ) -> [Date] {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let stepSeconds = TimeInterval(max(5, intervalMinutes) * 60)
        var results: [Date] = []

        if startMinutesOfDay < endMinutesOfDay {
            // Standard daytime window (e.g., 07:00 – 22:00)
            for dayOffset in 0...3 {
                guard let day = cal.date(byAdding: .day, value: dayOffset, to: todayStart) else { continue }
                let windowStart = day.addingTimeInterval(TimeInterval(startMinutesOfDay * 60))
                let windowEnd = day.addingTimeInterval(TimeInterval(endMinutesOfDay * 60))
                var cursor = windowStart
                while cursor <= windowEnd {
                    if cursor >= earliestAllowed {
                        results.append(cursor)
                        if results.count >= maxCount { return results }
                    }
                    cursor = cursor.addingTimeInterval(stepSeconds)
                }
            }
        } else if startMinutesOfDay > endMinutesOfDay {
            // Overnight window (e.g., 22:00 – 07:00)
            for dayOffset in -1...2 {
                guard let day = cal.date(byAdding: .day, value: dayOffset, to: todayStart),
                      let nextDay = cal.date(byAdding: .day, value: 1, to: day) else { continue }
                let windowStart = day.addingTimeInterval(TimeInterval(startMinutesOfDay * 60))
                let windowEnd = nextDay.addingTimeInterval(TimeInterval(endMinutesOfDay * 60))
                var cursor = windowStart
                while cursor <= windowEnd {
                    if cursor >= earliestAllowed {
                        results.append(cursor)
                        if results.count >= maxCount { return results }
                    }
                    cursor = cursor.addingTimeInterval(stepSeconds)
                }
            }
        } else {
            // Equal start & end = 24-hour continuous window
            var cursor = todayStart.addingTimeInterval(TimeInterval(startMinutesOfDay * 60))
            while cursor < earliestAllowed {
                cursor = cursor.addingTimeInterval(stepSeconds)
            }
            for _ in 0..<maxCount {
                results.append(cursor)
                cursor = cursor.addingTimeInterval(stepSeconds)
            }
        }

        return results
    }

    // MARK: - Helpers

    private func dateFromMinutesOfDay(_ minutes: Int) -> Date {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return today.addingTimeInterval(TimeInterval(minutes * 60))
    }

    private func minutesOfDay(from date: Date) -> Int {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
    }

    private func formattedTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: date)
    }

    private func loadScheduledIDs() -> [UUID] {
        guard let strings = defaults.stringArray(forKey: Keys.scheduledIDs) else { return [] }
        return strings.compactMap(UUID.init(uuidString:))
    }

    private func saveScheduledIDs(_ ids: [UUID]) {
        defaults.set(ids.map(\.uuidString), forKey: Keys.scheduledIDs)
    }
}
