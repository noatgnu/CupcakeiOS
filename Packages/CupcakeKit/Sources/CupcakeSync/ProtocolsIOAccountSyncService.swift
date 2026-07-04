import CupcakeAuth
import CupcakeNetworking
import Foundation

public actor ProtocolsIOAccountSyncService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?

    public init(apiClient: APIClient, deviceToken: @escaping @Sendable () -> String?) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
    }

    public func fetchStatus() async throws -> ProtocolsIOAccountStatusDTO {
        guard let token = deviceToken() else {
            throw ProtocolsIOAccountSyncError.noDeviceToken
        }
        return try await apiClient.get("protocols-io/account/", authorizationHeader: "DeviceToken \(token)")
    }

    @discardableResult
    public func connect(accessToken: String) async throws -> ProtocolsIOAccountStatusDTO {
        guard let token = deviceToken() else {
            throw ProtocolsIOAccountSyncError.noDeviceToken
        }
        return try await apiClient.send(
            "protocols-io/account/",
            method: .post,
            body: ProtocolsIOConnectRequest(accessToken: accessToken),
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    public func disconnect() async throws {
        guard let token = deviceToken() else {
            throw ProtocolsIOAccountSyncError.noDeviceToken
        }
        try await apiClient.sendNoContent(
            "protocols-io/account/disconnect/",
            method: .delete,
            authorizationHeader: "DeviceToken \(token)"
        )
    }
}

public enum ProtocolsIOAccountSyncError: Error {
    case noDeviceToken
}
