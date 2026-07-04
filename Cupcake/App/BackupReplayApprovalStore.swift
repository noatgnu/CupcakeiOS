import Foundation

enum BackupReplayApprovalStore {
    private static func key(restoredID: UUID, instanceID: UUID) -> String {
        "cupcake.backupReplayRequest.\(restoredID.uuidString.lowercased()).\(instanceID.uuidString.lowercased())"
    }

    static func requestID(restoredID: UUID, instanceID: UUID, defaults: UserDefaults = .standard) -> Int64? {
        let value = defaults.object(forKey: key(restoredID: restoredID, instanceID: instanceID)) as? NSNumber
        return value?.int64Value
    }

    static func save(requestID: Int64, restoredID: UUID, instanceID: UUID, defaults: UserDefaults = .standard) {
        defaults.set(NSNumber(value: requestID), forKey: key(restoredID: restoredID, instanceID: instanceID))
    }

    static func clear(restoredID: UUID, instanceID: UUID?, defaults: UserDefaults = .standard) {
        guard let instanceID else { return }
        defaults.removeObject(forKey: key(restoredID: restoredID, instanceID: instanceID))
    }
}
