import AppIntents
import Foundation

// MARK: - Option 1: Control Center Silent Tap-to-Cycle
// Cycles: On -> Pause 1h -> Pause 2h -> Pause 3h -> Off -> On (never opens the app).

public struct CycleZenStateIntent: AppIntent {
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

// MARK: - Option 3: Silent Background Actions for Apple Shortcuts
// All run silently in the background (`openAppWhenRun = false`) so a "Choose from Menu"
// Shortcut in Control Center works like Focus mode without opening Watchful.

public struct TurnOffZenIntent: AppIntent {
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

public struct PauseZen1HourIntent: AppIntent {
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

public struct PauseZen2HoursIntent: AppIntent {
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

public struct PauseZen3HoursIntent: AppIntent {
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

public struct ResumeZenIntent: AppIntent {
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
