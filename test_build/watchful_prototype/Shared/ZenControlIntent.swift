import AppIntents
import Combine
import Foundation

/// Bridges the Control Center button tap into the running SwiftUI app.
/// Because `OpenZenControlsIntent.openAppWhenRun` is `true`, iOS runs `perform()`
/// inside the main app process — no App Groups entitlement required.
@MainActor
public final class ZenControlRouter: ObservableObject {
    public static let shared = ZenControlRouter()

    @Published public var showQuickControls = false

    private init() {}

    public func requestOpen() {
        showQuickControls = true
    }
}

public struct OpenZenControlsIntent: AppIntent {
    public static var title: LocalizedStringResource = "Zen Controls"
    public static var description = IntentDescription("Pause or turn off Watchful Zen mode.")
    public static var openAppWhenRun: Bool = true
    public static var isDiscoverable: Bool = true

    public init() {}

    public func perform() async throws -> some IntentResult {
        await MainActor.run {
            ZenControlRouter.shared.requestOpen()
        }
        return .result()
    }
}
