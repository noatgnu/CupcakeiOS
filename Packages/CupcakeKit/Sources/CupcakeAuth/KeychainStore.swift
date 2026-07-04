import Foundation
import Security

public enum KeychainError: Error {
    case unhandled(status: OSStatus)
}

public struct KeychainStore: Sendable {
    private let service: String
    private let account: String
    private let isEphemeral: Bool

    public static let emptyInMemory = KeychainStore(service: "", account: "", isEphemeral: true)

    public init(service: String = "com.erymonite.cupcake.devicetoken", account: String = "default") {
        self.service = service
        self.account = account
        self.isEphemeral = false
    }

    private init(service: String, account: String, isEphemeral: Bool) {
        self.service = service
        self.account = account
        self.isEphemeral = isEphemeral
    }

    public func save(_ token: String) throws {
        if isEphemeral { return }
        delete()

        var attributes = baseQuery()
        attributes[kSecValueData as String] = Data(token.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError.unhandled(status: status) }
    }

    public func load() -> String? {
        if isEphemeral { return nil }
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    public func delete() -> Bool {
        if isEphemeral { return true }
        let status = SecItemDelete(baseQuery() as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
