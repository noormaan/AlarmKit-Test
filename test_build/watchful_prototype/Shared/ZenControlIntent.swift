import AlarmKit
import AppIntents
import Foundation

// MARK: - AlarmKit Stop Handler (resets the 3-miss auto-pause window)

public struct AwareStopIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Aware"
    public static var description = IntentDescription("Acknowledges a Zen strike and keeps the regular interval running.")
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
// Keisaku app process in the background (with full AlarmManager + UserDefaults access)
// instead of inside the isolated Widget Extension process.

public struct CycleZenStateIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Cycle Zen Mode"
    public static var description = IntentDescription("Cycles Zen between On, Pause 1h, Pause 2h, Pause 3h, and Off without opening Keisaku.")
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
    public static var description = IntentDescription("Turns off Keisaku Zen mode silently.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.turnOff()
        return .result()
    }
}

public struct PauseZen15MinIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Pause Zen for 15 Min"
    public static var description = IntentDescription("Pauses Keisaku Zen mode for 15 minutes.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.pause(minutes: 15)
        return .result()
    }
}

public struct PauseZen30MinIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Pause Zen for 30 Min"
    public static var description = IntentDescription("Pauses Keisaku Zen mode for 30 minutes.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.pause(minutes: 30)
        return .result()
    }
}

public struct PauseZen60MinIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Pause Zen for 60 Min"
    public static var description = IntentDescription("Pauses Keisaku Zen mode for 60 minutes.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.pause(minutes: 60)
        return .result()
    }
}

public struct PauseZen120MinIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Pause Zen for 120 Min"
    public static var description = IntentDescription("Pauses Keisaku Zen mode for 120 minutes.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.pause(minutes: 120)
        return .result()
    }
}

public struct PauseZen180MinIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Pause Zen for 180 Min"
    public static var description = IntentDescription("Pauses Keisaku Zen mode for 180 minutes.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.pause(minutes: 180)
        return .result()
    }
}

public struct ResumeZenIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Resume Zen"
    public static var description = IntentDescription("Resumes Keisaku Zen mode immediately.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.resumeNow()
        return .result()
    }
}

// MARK: - Silent Background Interval Actions for Apple Shortcuts (5, 10, 15, 30, 60 min)

public struct SetZenInterval5MinIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Set Zen Interval to 5 Min"
    public static var description = IntentDescription("Sets Keisaku Zen strike interval to 5 minutes.")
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
    public static var description = IntentDescription("Sets Keisaku Zen strike interval to 10 minutes.")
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
    public static var description = IntentDescription("Sets Keisaku Zen strike interval to 15 minutes.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.setInterval(minutes: 15)
        return .result()
    }
}

public struct SetZenInterval30MinIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Set Zen Interval to 30 Min"
    public static var description = IntentDescription("Sets Keisaku Zen strike interval to 30 minutes.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.setInterval(minutes: 30)
        return .result()
    }
}

public struct SetZenInterval60MinIntent: LiveActivityIntent {
    public static var title: LocalizedStringResource = "Set Zen Interval to 60 Min"
    public static var description = IntentDescription("Sets Keisaku Zen strike interval to 60 minutes.")
    public static var openAppWhenRun: Bool = false
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await ZenManager.shared.setInterval(minutes: 60)
        return .result()
    }
}
