import Foundation
import SwiftData

public protocol MissingResourceTracking: PersistentModel {
    var trackedServerID: Int64? { get }
    var missingSince: Date? { get set }
}

extension MissingResourceTracking {
    public var isMissing: Bool { missingSince != nil }
}

extension CachedInstrument: MissingResourceTracking {
    public var trackedServerID: Int64? { serverID }
}

extension CachedProject: MissingResourceTracking {
    public var trackedServerID: Int64? { serverID }
}

extension CachedProtocol: MissingResourceTracking {
    public var trackedServerID: Int64? { serverID }
}

extension CachedReagent: MissingResourceTracking {
    public var trackedServerID: Int64? { serverID }
}

extension CachedStoredReagent: MissingResourceTracking {
    public var trackedServerID: Int64? { serverID }
}
