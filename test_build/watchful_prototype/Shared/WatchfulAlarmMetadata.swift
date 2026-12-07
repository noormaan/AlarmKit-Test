import Foundation
import AlarmKit

public struct WatchfulAlarmMetadata: AlarmMetadata, Sendable {
    public var label: String

    public init(label: String = "Conscious Now") {
        self.label = label
    }
}
