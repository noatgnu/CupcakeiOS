import Foundation

public struct KnownInstance: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var label: String
    public var baseURLString: String
    public var lastUsername: String?
    public var lastSignedInAt: Date?
    public var userID: Int64?

    public init(
        id: UUID = UUID(),
        label: String,
        baseURLString: String,
        lastUsername: String? = nil,
        lastSignedInAt: Date? = nil,
        userID: Int64? = nil
    ) {
        self.id = id
        self.label = label
        self.baseURLString = baseURLString
        self.lastUsername = lastUsername
        self.lastSignedInAt = lastSignedInAt
        self.userID = userID
    }

    public func belongs(toUserID userID: Int64, usernames: [String]) -> Bool {
        if let ownerID = self.userID {
            return ownerID == userID
        }
        guard let lastUsername else { return true }
        return usernames.contains { $0.caseInsensitiveCompare(lastUsername) == .orderedSame }
    }

    public static func account(
        in instances: [KnownInstance],
        baseURLString: String,
        userID: Int64,
        usernames: [String]
    ) -> KnownInstance? {
        let sameServer = instances.filter { $0.baseURLString == baseURLString }
        return sameServer.first { $0.userID == userID }
            ?? sameServer.first { $0.userID == nil && $0.belongs(toUserID: userID, usernames: usernames) }
    }

    public var storeFileName: String {
        "CupcakeStore-\(id.uuidString).store"
    }

    public var keychainAccount: String {
        id.uuidString
    }
}

public enum KnownInstanceRegistry {
    private static let defaultsKey = "cupcake.knownInstances"

    public static func allInstances(defaults: UserDefaults = .standard) -> [KnownInstance] {
        guard let data = defaults.data(forKey: defaultsKey),
              let instances = try? JSONDecoder().decode([KnownInstance].self, from: data) else {
            return []
        }
        return instances
    }

    public static func add(_ instance: KnownInstance, defaults: UserDefaults = .standard) {
        var instances = allInstances(defaults: defaults)
        instances.append(instance)
        save(instances, defaults: defaults)
    }

    public static func update(_ instance: KnownInstance, defaults: UserDefaults = .standard) {
        var instances = allInstances(defaults: defaults)
        guard let index = instances.firstIndex(where: { $0.id == instance.id }) else { return }
        instances[index] = instance
        save(instances, defaults: defaults)
    }

    public static func remove(id: UUID, defaults: UserDefaults = .standard) {
        var instances = allInstances(defaults: defaults)
        instances.removeAll { $0.id == id }
        save(instances, defaults: defaults)
    }

    public static func removeAll(defaults: UserDefaults = .standard) {
        save([], defaults: defaults)
    }

    private static func save(_ instances: [KnownInstance], defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(instances) else { return }
        defaults.set(data, forKey: defaultsKey)
    }
}
