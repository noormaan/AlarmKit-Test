import ActivityKit
import AlarmKit
import Combine
import Foundation
import SwiftUI
import WidgetKit

public let zenControlWidgetKind = "com.smitjadav.watchful.zenControl"

public extension Color {
    /// Keisaku brand accent: HSB (39.06°, 100%, 100%) = #FFA600.
    static let keisakuAccent = Color(red: 1.0, green: 166.0 / 255.0, blue: 0.0)
}

public enum ZenSoundMode: String, CaseIterable, Identifiable {
    case silent
    case bell

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .silent: return "Haptic only"
        case .bell: return "Keisaku Bell"
        }
    }

    public var alertSound: AlertConfiguration.AlertSound {
        switch self {
        case .silent: return .named("silence.caf")
        case .bell: return .named("bell.caf")
        }
    }
}

public struct ZenLockScreenSnapshot: Sendable {
    public let status: String
    public let subtitle: String
    public let isActive: Bool
    public let intervalMinutes: Int

    public init(status: String, subtitle: String, isActive: Bool, intervalMinutes: Int = 15) {
        self.status = status
        self.subtitle = subtitle
        self.isActive = isActive
        self.intervalMinutes = intervalMinutes
    }
}

public struct ZenControlSnapshot: Sendable {
    public let title: String
    public let symbol: String

    public init(title: String, symbol: String) {
        self.title = title
        self.symbol = symbol
    }
}

public struct ZenTitleItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var text: String
    public var isBuiltIn: Bool

    public init(id: UUID = UUID(), text: String, isBuiltIn: Bool = false) {
        self.id = id
        self.text = text
        self.isBuiltIn = isBuiltIn
    }

    public static let defaults: [ZenTitleItem] = [
        ZenTitleItem(
            id: UUID(uuidString: "30000000-0000-0000-0000-000000000001")!,
            text: "Conscious Now",
            isBuiltIn: true
        ),
        ZenTitleItem(
            id: UUID(uuidString: "30000000-0000-0000-0000-000000000002")!,
            text: "Be Present",
            isBuiltIn: true
        ),
        ZenTitleItem(
            id: UUID(uuidString: "30000000-0000-0000-0000-000000000003")!,
            text: "Return to Now",
            isBuiltIn: true
        ),
        ZenTitleItem(
            id: UUID(uuidString: "30000000-0000-0000-0000-000000000004")!,
            text: "Just This Breath",
            isBuiltIn: true
        )
    ]
}

/// Manages Zen mode: AlarmKit alarms at a fixed 5–120 min interval inside the user's
/// active daily window, with support for temporary pauses (1h / 2h / 3h), silent
/// Control Center cycling, Shortcuts actions, and automatic pausing while Zazen runs.
@MainActor
public final class ZenManager: ObservableObject {
    public static let shared = ZenManager()
    public static let intervalOptions: [Int] = Array(stride(from: 5, through: 120, by: 5))
    private static let maxScheduledBatch = 64

    @Published public var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Keys.isEnabled) }
    }

    @Published public var intervalMinutes: Int {
        didSet { defaults.set(intervalMinutes, forKey: Keys.intervalMinutes) }
    }

    /// Minutes since midnight (0...1439)
    @Published public var startMinutesOfDay: Int {
        didSet { defaults.set(startMinutesOfDay, forKey: Keys.startMinutesOfDay) }
    }

    /// Minutes since midnight (0...1439)
    @Published public var endMinutesOfDay: Int {
        didSet { defaults.set(endMinutesOfDay, forKey: Keys.endMinutesOfDay) }
    }

    @Published public var soundMode: ZenSoundMode {
        didSet { defaults.set(soundMode.rawValue, forKey: Keys.soundMode) }
    }

    @Published public private(set) var savedTitles: [ZenTitleItem]
    @Published public private(set) var activeTitleID: UUID

    public var activeAlarmTitle: String {
        if let match = savedTitles.first(where: { $0.id == activeTitleID }) {
            return match.text
        }
        return savedTitles.first?.text ?? "Conscious Now"
    }

    @Published public private(set) var pausedUntil: Date? {
        didSet {
            if let pausedUntil {
                defaults.set(pausedUntil.timeIntervalSince1970, forKey: Keys.pausedUntil)
            } else {
                defaults.removeObject(forKey: Keys.pausedUntil)
            }
        }
    }

    @Published public private(set) var pausedHoursSelection: Int {
        didSet { defaults.set(pausedHoursSelection, forKey: Keys.pausedHoursSelection) }
    }

    /// Temporary off-hours override when the user explicitly resumes Zen outside the daily
    /// From–To window (early morning bridges to `From`; late night runs for +1 hour).
    private var overrideActiveUntil: Date? {
        didSet {
            if let overrideActiveUntil {
                defaults.set(overrideActiveUntil.timeIntervalSince1970, forKey: Keys.overrideActiveUntil)
            } else {
                defaults.removeObject(forKey: Keys.overrideActiveUntil)
            }
        }
    }

    @Published public private(set) var pausedForZazen: Bool = false
    @Published public private(set) var nextFireDate: Date?
    @Published public private(set) var scheduledCount: Int = 0
    @Published public private(set) var errorNotice: String?

    private let manager = AlarmManager.shared
    private let defaults = UserDefaults.standard
    private var scheduleGeneration: Int = 0

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter
    }()

    private enum Keys {
        static let isEnabled = "zen.isEnabled"
        static let intervalMinutes = "zen.intervalMinutes"
        static let startMinutesOfDay = "zen.startMinutesOfDay"
        static let endMinutesOfDay = "zen.endMinutesOfDay"
        static let soundMode = "zen.soundMode"
        static let pausedUntil = "zen.pausedUntil"
        static let pausedHoursSelection = "zen.pausedHoursSelection"
        static let overrideActiveUntil = "zen.overrideActiveUntil"
        static let scheduledIDs = "zen.scheduledIDs"
        static let lastObservedIntervalMinutes = "zen.lastObservedIntervalMinutes"
        static let savedTitles = "zen.savedTitles.v1"
        static let activeTitleID = "zen.activeTitleID"
    }

    private init() {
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
            if date > Date() {
                self.pausedUntil = date
                self.pausedHoursSelection = d.integer(forKey: Keys.pausedHoursSelection)
            } else {
                self.pausedUntil = nil
                self.pausedHoursSelection = 0
            }
        } else {
            self.pausedUntil = nil
            self.pausedHoursSelection = 0
        }

        if d.object(forKey: Keys.overrideActiveUntil) != nil {
            let date = Date(timeIntervalSince1970: d.double(forKey: Keys.overrideActiveUntil))
            self.overrideActiveUntil = date > Date() ? date : nil
        } else {
            self.overrideActiveUntil = nil
        }

        let loadedTitles: [ZenTitleItem]
        if let data = d.data(forKey: Keys.savedTitles),
           let decoded = try? JSONDecoder().decode([ZenTitleItem].self, from: data),
           !decoded.isEmpty {
            loadedTitles = decoded
        } else {
            loadedTitles = ZenTitleItem.defaults
        }
        self.savedTitles = loadedTitles

        if let idStr = d.string(forKey: Keys.activeTitleID),
           let uuid = UUID(uuidString: idStr),
           loadedTitles.contains(where: { $0.id == uuid }) {
            self.activeTitleID = uuid
        } else {
            self.activeTitleID = loadedTitles[0].id
        }
    }

    // MARK: - Alarm Titles

    public func selectTitle(_ item: ZenTitleItem) async {
        guard savedTitles.contains(where: { $0.id == item.id }) else { return }
        let changed = activeTitleID != item.id
        activeTitleID = item.id
        persistTitles()
        if changed && isEnabled {
            await reconcileSchedule()
            reloadControlCenter()
        }
    }

    public func addTitle(_ rawText: String) async {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let limited = String(trimmed.prefix(32))

        if let existing = savedTitles.first(where: { $0.text.caseInsensitiveCompare(limited) == .orderedSame }) {
            await selectTitle(existing)
            return
        }

        let created = ZenTitleItem(id: UUID(), text: limited, isBuiltIn: false)
        savedTitles.append(created)
        activeTitleID = created.id
        persistTitles()
        if isEnabled {
            await reconcileSchedule()
            reloadControlCenter()
        }
    }

    public func moveTitles(from source: IndexSet, to destination: Int) {
        savedTitles.move(fromOffsets: source, toOffset: destination)
        persistTitles()
    }

    public func deleteTitles(at offsets: IndexSet) async {
        let prevActive = activeTitleID
        for index in offsets.sorted(by: >) {
            guard savedTitles.indices.contains(index), !savedTitles[index].isBuiltIn else { continue }
            savedTitles.remove(at: index)
        }
        if !savedTitles.contains(where: { $0.id == activeTitleID }), let first = savedTitles.first {
            activeTitleID = first.id
        }
        persistTitles()
        if prevActive != activeTitleID && isEnabled {
            await reconcileSchedule()
            reloadControlCenter()
        }
    }

    private func persistTitles() {
        if let data = try? JSONEncoder().encode(savedTitles) {
            defaults.set(data, forKey: Keys.savedTitles)
        }
        defaults.set(activeTitleID.uuidString, forKey: Keys.activeTitleID)
    }

    // MARK: - DatePicker bindings

    public var startTimeDate: Date {
        get { dateFromMinutesOfDay(startMinutesOfDay) }
        set { startMinutesOfDay = minutesOfDay(from: newValue) }
    }

    public var endTimeDate: Date {
        get { dateFromMinutesOfDay(endMinutesOfDay) }
        set { endMinutesOfDay = minutesOfDay(from: newValue) }
    }

    public var isTemporarilyPaused: Bool {
        guard let pausedUntil else { return false }
        return pausedUntil > Date()
    }

    public var statusSummary: String {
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
            return "Next strike at \(formattedTime(nextFireDate))"
        }
        return "Active"
    }

    /// Snapshot for the Control Center tile. Uses AlarmManager directly as well so
    /// the widget extension can reflect On vs Off even without App Groups.
    public func controlSnapshot() -> ZenControlSnapshot {
        let now = Date()
        if let pausedUntil, pausedUntil > now {
            let h = pausedHoursSelection > 0 ? pausedHoursSelection : max(1, Int(ceil(pausedUntil.timeIntervalSince(now) / 3600)))
            return ZenControlSnapshot(title: "Zen · \(h)h", symbol: "moon.zzz.fill")
        }
        if isEnabled {
            return ZenControlSnapshot(title: "Zen · On", symbol: "bell.and.waves.left.and.right")
        }
        if let alarms = try? manager.alarms, !alarms.isEmpty {
            return ZenControlSnapshot(title: "Zen · On", symbol: "bell.and.waves.left.and.right")
        }
        return ZenControlSnapshot(title: "Zen · Off", symbol: "bell.slash")
    }

    /// Reads upcoming Zen alarm fire dates directly from AlarmManager (works in the
    /// Widget Extension even without App Groups) to build timeline entries for the
    /// 2-slot Lock Screen widget (`accessoryRectangular`).
    public func upcomingAlarmDatesFromSystem(after referenceDate: Date = Date()) -> [Date] {
        guard let alarms = try? manager.alarms else { return [] }
        var dates: [Date] = []
        for alarm in alarms {
            if let schedule = alarm.schedule, case .fixed(let fireDate) = schedule, fireDate > referenceDate {
                dates.append(fireDate)
            }
        }
        return dates.sorted()
    }

    public func inferredIntervalSeconds(from upcomingDates: [Date]) -> TimeInterval {
        if upcomingDates.count >= 2 {
            // Find the smallest consecutive gap between scheduled alarms (filters out
            // 1-hour auto-pause gaps and overnight sleep gaps).
            var minGap: TimeInterval = .greatestFiniteMagnitude
            for i in 0..<(upcomingDates.count - 1) {
                let gap = upcomingDates[i + 1].timeIntervalSince(upcomingDates[i])
                if gap >= 5 * 60 && gap < minGap {
                    minGap = gap
                }
            }
            if minGap <= 120 * 60 {
                let mins = max(5, Int((minGap / 60.0).rounded()))
                defaults.set(mins, forKey: Keys.lastObservedIntervalMinutes)
                return minGap
            }
        }
        let observed = defaults.integer(forKey: Keys.lastObservedIntervalMinutes)
        if Self.intervalOptions.contains(observed) {
            return TimeInterval(observed * 60)
        }
        return TimeInterval(max(5, intervalMinutes) * 60)
    }

    public func lockScreenSnapshot(at date: Date = Date(), upcomingDates: [Date]? = nil) -> ZenLockScreenSnapshot {
        let allUpcoming = upcomingDates ?? upcomingAlarmDatesFromSystem(after: date)
        let futureDates = allUpcoming.filter { $0 > date }
        let intervalSec = inferredIntervalSeconds(from: allUpcoming)
        let displayMins = max(5, Int((intervalSec / 60.0).rounded()))

        if pausedForZazen {
            return ZenLockScreenSnapshot(
                status: "Paused",
                subtitle: "Paused for Zazen",
                isActive: false,
                intervalMinutes: displayMins
            )
        }

        if let pausedUntil, pausedUntil > date {
            return ZenLockScreenSnapshot(
                status: "Paused",
                subtitle: "Paused till \(formattedTime(pausedUntil))",
                isActive: false,
                intervalMinutes: displayMins
            )
        }

        guard let nextFire = futureDates.first else {
            return ZenLockScreenSnapshot(
                status: "Inactive",
                subtitle: "Zen at Rest",
                isActive: false,
                intervalMinutes: displayMins
            )
        }

        let secondsUntilNext = nextFire.timeIntervalSince(date)

        // If the next strike is beyond one regular interval (manual pause, 3-miss 1h rest,
        // or outside daily timeframe), show Paused with translucent dial.
        if secondsUntilNext > intervalSec + 10 * 60 {
            return ZenLockScreenSnapshot(
                status: "Paused",
                subtitle: "Paused till \(formattedTime(nextFire))",
                isActive: false,
                intervalMinutes: displayMins
            )
        }

        return ZenLockScreenSnapshot(
            status: "Active",
            subtitle: "Strike at \(formattedTime(nextFire))",
            isActive: true,
            intervalMinutes: displayMins
        )
    }

    // MARK: - User Actions

    public func setEnabled(_ enabled: Bool) async {
        errorNotice = nil
        isEnabled = enabled
        pausedUntil = nil
        pausedHoursSelection = 0
        if !enabled {
            overrideActiveUntil = nil
            scheduleGeneration += 1
            cancelAllScheduledAlarms()
        } else {
            applyOffHoursOverrideIfNeeded(now: Date())
            await reconcileSchedule()
        }
        reloadControlCenter()
    }

    public func pause(minutes: Int) async {
        errorNotice = nil
        isEnabled = true
        overrideActiveUntil = nil
        pausedHoursSelection = max(1, Int((Double(minutes) / 60.0).rounded()))
        pausedUntil = Date().addingTimeInterval(TimeInterval(minutes * 60))
        await reconcileSchedule()
        reloadControlCenter()
    }

    public func pause(hours: Int) async {
        await pause(minutes: hours * 60)
    }

    public func resumeNow() async {
        errorNotice = nil
        isEnabled = true
        pausedUntil = nil
        pausedHoursSelection = 0
        applyOffHoursOverrideIfNeeded(now: Date())
        await reconcileSchedule()
        reloadControlCenter()
    }

    public func turnOff() async {
        errorNotice = nil
        isEnabled = false
        pausedUntil = nil
        pausedHoursSelection = 0
        overrideActiveUntil = nil
        scheduleGeneration += 1
        cancelAllScheduledAlarms()
        reloadControlCenter()
    }

    /// Silent Control Center tap cycle: On -> Pause 1h -> Pause 2h -> Pause 3h -> Off -> On
    @discardableResult
    public func cycleState() async -> String {
        let now = Date()
        if !isEnabled {
            await resumeNow()
            return "Zen On"
        }
        if let pausedUntil, pausedUntil > now {
            switch pausedHoursSelection {
            case 1:
                await pause(hours: 2)
                return "Zen Paused 2h"
            case 2:
                await pause(hours: 3)
                return "Zen Paused 3h"
            default:
                await turnOff()
                return "Zen Off"
            }
        } else {
            await pause(hours: 1)
            return "Zen Paused 1h"
        }
    }

    public func pauseForZazen() {
        pausedForZazen = true
        scheduleGeneration += 1
        cancelAllScheduledAlarms()
        reloadControlCenter()
    }

    public func resumeFromZazen() async {
        pausedForZazen = false
        if isEnabled {
            await reconcileSchedule()
        }
        reloadControlCenter()
    }

    public func applySettingsChange() async {
        guard isEnabled else { return }
        if overrideActiveUntil != nil {
            applyOffHoursOverrideIfNeeded(now: Date())
        }
        await reconcileSchedule()
        reloadControlCenter()
    }

    public func setInterval(minutes: Int) async {
        guard Self.intervalOptions.contains(minutes) else { return }
        intervalMinutes = minutes
        if isEnabled {
            await reconcileSchedule()
        }
        reloadControlCenter()
    }

    public func refreshOnForeground() async {
        if let pausedUntil, pausedUntil <= Date() {
            self.pausedUntil = nil
            self.pausedHoursSelection = 0
        }
        guard isEnabled, !pausedForZazen else {
            reloadControlCenter()
            return
        }
        await reconcileSchedule()
        reloadControlCenter()
    }

    /// Called silently in the background when the user taps "Aware" on a ringing Zen alarm.
    /// Resets the 3-alarm auto-pause window so regular intervals continue seamlessly.
    public func handleUserAcknowledged(stoppedAlarmID: UUID?) async {
        guard isEnabled, !pausedForZazen else { return }
        if let pausedUntil, pausedUntil <= Date() {
            self.pausedUntil = nil
            self.pausedHoursSelection = 0
        }
        await reconcileSchedule(excluding: stoppedAlarmID)
        reloadControlCenter()
    }

    private func reloadControlCenter() {
        ControlCenter.shared.reloadControls(ofKind: zenControlWidgetKind)
        WidgetCenter.shared.reloadAllTimelines()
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

    private func reconcileSchedule(excluding excludedID: UUID? = nil) async {
        scheduleGeneration += 1
        let generation = scheduleGeneration

        cancelAllScheduledAlarms(excluding: excludedID)

        guard isEnabled, !pausedForZazen else { return }
        guard await ensureAuthorized() else {
            isEnabled = false
            return
        }
        guard generation == scheduleGeneration else { return }

        let now = Date()
        if let pausedUntil, pausedUntil <= now {
            self.pausedUntil = nil
            self.pausedHoursSelection = 0
        }
        if let overrideActiveUntil, overrideActiveUntil <= now {
            self.overrideActiveUntil = nil
        }

        let earliest = max(now.addingTimeInterval(2), pausedUntil ?? now)
        let fireDates = computeUpcomingFireDates(
            now: now,
            earliestAllowed: earliest,
            overrideUntil: overrideActiveUntil,
            maxCount: Self.maxScheduledBatch
        )

        guard !fireDates.isEmpty else {
            nextFireDate = nil
            scheduledCount = 0
            return
        }

        let alarmTitle = activeAlarmTitle
        let stopButton = AlarmButton(
            text: "Aware",
            textColor: .white,
            systemImageName: "circle.inset.filled"
        )
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: alarmTitle),
            stopButton: stopButton
        )
        let attributes = AlarmAttributes(
            presentation: AlarmPresentation(alert: alert),
            metadata: WatchfulAlarmMetadata(label: alarmTitle),
            tintColor: .keisakuAccent
        )

        var newIDs: [UUID] = []
        for fireDate in fireDates {
            guard generation == scheduleGeneration else {
                for id in newIDs { try? manager.cancel(id: id) }
                return
            }
            let id = UUID()
            let config = AlarmManager.AlarmConfiguration.alarm(
                schedule: .fixed(fireDate),
                attributes: attributes,
                stopIntent: AwareStopIntent(alarmID: id.uuidString),
                secondaryIntent: nil,
                sound: soundMode.alertSound
            )
            do {
                _ = try await manager.schedule(id: id, configuration: config)
                newIDs.append(id)
            } catch {
                if newIDs.isEmpty {
                    errorNotice = "Could not schedule Zen alarms: \(error.localizedDescription)"
                }
                break
            }
        }

        guard generation == scheduleGeneration else {
            for id in newIDs { try? manager.cancel(id: id) }
            return
        }

        saveScheduledIDs(newIDs)
        scheduledCount = newIDs.count
        nextFireDate = newIDs.isEmpty ? nil : fireDates.first
    }

    private func cancelAllScheduledAlarms(excluding excludedID: UUID? = nil) {
        let plannerIDStrings = Set(defaults.stringArray(forKey: "keisaku.planner.scheduledAlarmIDs") ?? [])
        var idsToCancel = Set(loadScheduledIDs())
        if let systemAlarms = try? manager.alarms {
            for alarm in systemAlarms where !plannerIDStrings.contains(alarm.id.uuidString) {
                idsToCancel.insert(alarm.id)
            }
        }
        if let excludedID {
            idsToCancel.remove(excludedID)
        }
        for id in idsToCancel {
            try? manager.cancel(id: id)
        }
        saveScheduledIDs([])
        scheduledCount = 0
        nextFireDate = nil
    }

    // MARK: - Off-Hours Resume Override

    /// If the user explicitly resumes/enables Zen outside the daily `From`–`To` window:
    /// - Early morning (closer to upcoming `From` than previous `To`): stay active right into `From`.
    /// - Late night (closer to previous `To` than upcoming `From`): stay active for +1 hour.
    private func applyOffHoursOverrideIfNeeded(now: Date) {
        guard startMinutesOfDay != endMinutesOfDay else {
            overrideActiveUntil = nil
            return
        }

        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let nowMinutes = minutesOfDay(from: now)

        let isInside: Bool
        if startMinutesOfDay < endMinutesOfDay {
            isInside = nowMinutes >= startMinutesOfDay && nowMinutes <= endMinutesOfDay
        } else {
            isInside = nowMinutes >= startMinutesOfDay || nowMinutes <= endMinutesOfDay
        }

        guard !isInside else {
            overrideActiveUntil = nil
            return
        }

        // Compute the nearest previous windowEnd and nearest upcoming windowStart.
        let prevEnd: Date
        let nextStart: Date

        if startMinutesOfDay < endMinutesOfDay {
            if nowMinutes < startMinutesOfDay {
                // Early morning before today's `From`
                let yesterday = cal.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart
                prevEnd = dateOnDay(yesterday, minutesOfDay: endMinutesOfDay, calendar: cal)
                nextStart = dateOnDay(todayStart, minutesOfDay: startMinutesOfDay, calendar: cal)
            } else {
                // Late night after today's `To`
                let tomorrow = cal.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
                prevEnd = dateOnDay(todayStart, minutesOfDay: endMinutesOfDay, calendar: cal)
                nextStart = dateOnDay(tomorrow, minutesOfDay: startMinutesOfDay, calendar: cal)
            }
        } else {
            // Overnight active window: quiet gap is between `endMinutesOfDay` and `startMinutesOfDay` today.
            prevEnd = dateOnDay(todayStart, minutesOfDay: endMinutesOfDay, calendar: cal)
            nextStart = dateOnDay(todayStart, minutesOfDay: startMinutesOfDay, calendar: cal)
        }

        let sincePrevEnd = now.timeIntervalSince(prevEnd)
        let untilNextStart = nextStart.timeIntervalSince(now)

        if untilNextStart <= sincePrevEnd {
            // Early morning: bridge straight into the morning start time.
            overrideActiveUntil = nextStart
        } else {
            // Late night: extend for 1 more hour from now (capped at nextStart).
            overrideActiveUntil = min(now.addingTimeInterval(3600), nextStart)
        }
    }

    // MARK: - Window Calculation (3-alarm burst + 1-hour auto-pause pattern)

    /// Schedules alarms in rounds of 3, separated by a 1-hour quiet rest if the user
    /// doesn't acknowledge any of the 3. Whenever the user taps "Aware", `AwareStopIntent`
    /// resets the schedule from `now` so regular intervals continue uninterrupted.
    private func computeUpcomingFireDates(
        now: Date,
        earliestAllowed: Date,
        overrideUntil: Date?,
        maxCount: Int
    ) -> [Date] {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        let stepSeconds = TimeInterval(max(5, intervalMinutes) * 60)
        // 1 hour quiet rest after 3 consecutive unacknowledged cues.
        let restAfterBurstSeconds: TimeInterval = intervalMinutes < 60 ? 3600 : (stepSeconds + 3600)

        // First collect candidate grid slots inside the user's daily timeframe.
        var gridSlots: [Date] = []
        let candidateCap = maxCount * 4

        // If the user explicitly resumed Zen outside active hours, prepend override cues
        // aligned strictly to the `From`-time interval grid (so early-morning/late-night cues
        // land on exact marks like 5:15, 5:30, 5:45, 6:00 and never shift on app foreground).
        if let overrideUntil, overrideUntil > earliestAllowed {
            let gridAnchor = dateOnDay(todayStart, minutesOfDay: startMinutesOfDay, calendar: cal)
            let stepsFromAnchor = ceil(earliestAllowed.timeIntervalSince(gridAnchor) / stepSeconds)
            var cursor = gridAnchor.addingTimeInterval(stepsFromAnchor * stepSeconds)
            while cursor <= overrideUntil && gridSlots.count < candidateCap {
                if cursor >= earliestAllowed {
                    gridSlots.append(cursor)
                }
                cursor = cursor.addingTimeInterval(stepSeconds)
            }
        }

        if startMinutesOfDay < endMinutesOfDay {
            for dayOffset in 0...7 {
                guard let day = cal.date(byAdding: .day, value: dayOffset, to: todayStart) else { continue }
                let windowStart = dateOnDay(day, minutesOfDay: startMinutesOfDay, calendar: cal)
                let windowEnd = dateOnDay(day, minutesOfDay: endMinutesOfDay, calendar: cal)
                var cursor = windowStart
                while cursor <= windowEnd {
                    if cursor >= earliestAllowed {
                        gridSlots.append(cursor)
                        if gridSlots.count >= candidateCap { break }
                    }
                    cursor = cursor.addingTimeInterval(stepSeconds)
                }
                if gridSlots.count >= candidateCap { break }
            }
        } else if startMinutesOfDay > endMinutesOfDay {
            for dayOffset in -1...6 {
                guard let day = cal.date(byAdding: .day, value: dayOffset, to: todayStart),
                      let nextDay = cal.date(byAdding: .day, value: 1, to: day) else { continue }
                let windowStart = dateOnDay(day, minutesOfDay: startMinutesOfDay, calendar: cal)
                let windowEnd = dateOnDay(nextDay, minutesOfDay: endMinutesOfDay, calendar: cal)
                var cursor = windowStart
                while cursor <= windowEnd {
                    if cursor >= earliestAllowed {
                        gridSlots.append(cursor)
                        if gridSlots.count >= candidateCap { break }
                    }
                    cursor = cursor.addingTimeInterval(stepSeconds)
                }
                if gridSlots.count >= candidateCap { break }
            }
        } else {
            let anchor = dateOnDay(todayStart, minutesOfDay: startMinutesOfDay, calendar: cal)
            let stepsFromAnchor = ceil(earliestAllowed.timeIntervalSince(anchor) / stepSeconds)
            var cursor = anchor.addingTimeInterval(stepsFromAnchor * stepSeconds)
            for _ in 0..<candidateCap {
                gridSlots.append(cursor)
                cursor = cursor.addingTimeInterval(stepSeconds)
            }
        }

        gridSlots.sort()

        // Deduplicate any overlapping slots at the override -> daily window boundary.
        var uniqueSlots: [Date] = []
        uniqueSlots.reserveCapacity(gridSlots.count)
        for slot in gridSlots {
            if let last = uniqueSlots.last, abs(slot.timeIntervalSince(last)) < 60 {
                continue
            }
            uniqueSlots.append(slot)
        }

        // Apply the 3-alarms-then-1-hour-rest rule across the grid slots.
        var results: [Date] = []
        var burstCount = 0
        var nextAllowedDate = earliestAllowed

        for slot in uniqueSlots {
            guard slot >= nextAllowedDate else { continue }
            results.append(slot)
            if results.count >= maxCount { break }

            burstCount += 1
            if burstCount >= 3 {
                burstCount = 0
                nextAllowedDate = slot.addingTimeInterval(restAfterBurstSeconds)
            }
        }

        return results
    }

    // MARK: - Helpers

    private func dateOnDay(_ dayStart: Date, minutesOfDay: Int, calendar: Calendar) -> Date {
        let clamped = max(0, min(1439, minutesOfDay))
        return calendar.date(
            bySettingHour: clamped / 60,
            minute: clamped % 60,
            second: 0,
            of: dayStart
        ) ?? dayStart.addingTimeInterval(TimeInterval(clamped * 60))
    }

    private func dateFromMinutesOfDay(_ minutes: Int) -> Date {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return dateOnDay(today, minutesOfDay: minutes, calendar: cal)
    }

    private func minutesOfDay(from date: Date) -> Int {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
    }

    private func formattedTime(_ date: Date) -> String {
        Self.timeFormatter.string(from: date)
    }

    private func loadScheduledIDs() -> [UUID] {
        guard let strings = defaults.stringArray(forKey: Keys.scheduledIDs) else { return [] }
        return strings.compactMap(UUID.init(uuidString:))
    }

    private func saveScheduledIDs(_ ids: [UUID]) {
        defaults.set(ids.map(\.uuidString), forKey: Keys.scheduledIDs)
    }
}
