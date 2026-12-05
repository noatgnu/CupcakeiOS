import CupcakeAuth
import CupcakeNetworking
import Foundation

public actor ProtocolsIOExportSyncService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?

    public init(apiClient: APIClient, deviceToken: @escaping @Sendable () -> String?) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
    }

    public func exportProtocol(protocolServerID: Int64, target: String, scalingFactor: Double = 1.0) async throws -> String {
        guard let token = deviceToken() else {
            throw ProtocolsIOExportSyncError.noDeviceToken
        }
        let response: ProtocolsIOExportQueuedResponse = try await apiClient.send(
            "protocols-io/protocols/\(protocolServerID)/export/",
            method: .post,
            body: ProtocolsIOExportProtocolRequest(target: target, scalingFactor: scalingFactor),
            authorizationHeader: "DeviceToken \(token)"
        )
        return response.taskId
    }

    public func fetchExports(protocolServerID: Int64) async throws -> [ProtocolsIOExportDTO] {
        guard let token = deviceToken() else {
            throw ProtocolsIOExportSyncError.noDeviceToken
        }
        return try await apiClient.get(
            "protocols-io/protocols/\(protocolServerID)/exports/",
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    public func exportSession(
        sessionServerID: Int64,
        protocolIDs: [Int64]? = nil,
        newRuns: Bool = false,
        folder: String? = nil,
        sessionURL: String? = nil
    ) async throws -> String {
        guard let token = deviceToken() else {
            throw ProtocolsIOExportSyncError.noDeviceToken
        }
        let response: ProtocolsIOExportQueuedResponse = try await apiClient.send(
            "protocols-io/sessions/\(sessionServerID)/export/",
            method: .post,
            body: ProtocolsIOExportSessionRequest(protocols: protocolIDs, newRuns: newRuns, folder: folder, sessionUrl: sessionURL),
            authorizationHeader: "DeviceToken \(token)"
        )
        return response.taskId
    }

    public func fetchSessionStatus(sessionServerID: Int64) async throws -> [ProtocolsIOSessionExportStatusEntryDTO] {
        guard let token = deviceToken() else {
            throw ProtocolsIOExportSyncError.noDeviceToken
        }
        return try await apiClient.get(
            "protocols-io/sessions/\(sessionServerID)/status/",
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    public func fetchRuns(sessionServerID: Int64) async throws -> [ProtocolsIORunDTO] {
        guard let token = deviceToken() else {
            throw ProtocolsIOExportSyncError.noDeviceToken
        }
        return try await apiClient.get(
            "protocols-io/sessions/\(sessionServerID)/runs/",
            authorizationHeader: "DeviceToken \(token)"
        )
    }
}

public enum ProtocolsIOExportSyncError: Error {
    case noDeviceToken
}
