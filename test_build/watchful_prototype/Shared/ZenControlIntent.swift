import AlarmKit
import AppIntents
import Foundation

// MARK: - AlarmKit Stop Handler (resets the 3-miss auto-pause window)

public struct AwareStopIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Aware"
    public static var description = IntentDescription("Acknowledges a Zen cue and keeps the regular interval running.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = false

    @Parameter(title: "Alarm ID")
    public var alarmID: String

    public init() {
        self.alarmID = ""
    }

    public init(alarmID: String) {
        self.alarmID = alarmID
    }

    public func perform() async throws -> some IntentResult {
        let uuid = UUID(uuidString: alarmID)
        await ZenManager.shared.handleUserAcknowledged(stoppedAlarmID: uuid)
        return .result()
    }
}

// MARK: - Option 1: Control Center Silent Tap-to-Cycle
// Cycles: On -> Pause 1h -> Pause 2h -> Pause 3h -> Off -> On (never opens the app).
// Conforming to `LiveActivityIntent` tells iOS to execute `perform()` inside the main
// Watchful app process in the background (with full AlarmManager + UserDefaults access)
// instead of inside the isolated Widget Extension process.

public struct CycleZenStateIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Cycle Zen Mode"
    public static var description = IntentDescription("Cycles Zen between On, Pause 1h, Pause 2h, Pause 3h, and Off without opening Watchful.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        _ = await ZenManager.shared.cycleState()
        return .result()
    }
}

// MARK: - Option 3: Silent Background Actions for Apple Shortcuts & Lock Screen Widget
// All run silently in the background (`openAppWhenRun = false`) inside the main app process.

public struct TurnOffZenIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Turn Off Zen"
    public static var description = IntentDescription("Turns off Watchful Zen mode silently.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.turnOff()
        return .result()
    }
}

public struct PauseZen1HourIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Pause Zen for 1 Hour"
    public static var description = IntentDescription("Pauses Watchful Zen mode for 1 hour.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.pause(hours: 1)
        return .result()
    }
}

public struct PauseZen2HoursIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Pause Zen for 2 Hours"
    public static var description = IntentDescription("Pauses Watchful Zen mode for 2 hours.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.pause(hours: 2)
        return .result()
    }
}

public struct PauseZen3HoursIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Pause Zen for 3 Hours"
    public static var description = IntentDescription("Pauses Watchful Zen mode for 3 hours.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.pause(hours: 3)
        return .result()
    }
}

public struct ResumeZenIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Resume Zen"
    public static var description = IntentDescription("Resumes Watchful Zen mode immediately.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.resumeNow()
        return .result()
    }
}

// MARK: - Silent Background Interval Actions for Apple Shortcuts (5–30 min)

public struct SetZenInterval5MinIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Set Zen Interval to 5 Min"
    public static var description = IntentDescription("Sets Watchful Zen cue interval to 5 minutes.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.setInterval(minutes: 5)
        return .result()
    }
}

public struct SetZenInterval10MinIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Set Zen Interval to 10 Min"
    public static var description = IntentDescription("Sets Watchful Zen cue interval to 10 minutes.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.setInterval(minutes: 10)
        return .result()
    }
}

public struct SetZenInterval15MinIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Set Zen Interval to 15 Min"
    public static var description = IntentDescription("Sets Watchful Zen cue interval to 15 minutes.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.setInterval(minutes: 15)
        return .result()
    }
}

public struct SetZenInterval20MinIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Set Zen Interval to 20 Min"
    public static var description = IntentDescription("Sets Watchful Zen cue interval to 20 minutes.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.setInterval(minutes: 20)
        return .result()
    }
}

public struct SetZenInterval25MinIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Set Zen Interval to 25 Min"
    public static var description = IntentDescription("Sets Watchful Zen cue interval to 25 minutes.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.setInterval(minutes: 25)
        return .result()
    }
}

public struct SetZenInterval30MinIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Set Zen Interval to 30 Min"
    public static var description = IntentDescription("Sets Watchful Zen cue interval to 30 minutes.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.setInterval(minutes: 30)
        return .result()
    }
}
