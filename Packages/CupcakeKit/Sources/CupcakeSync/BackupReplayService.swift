import CupcakeNetworking
import Foundation

public enum BackupReplayServiceError: Error, Equatable, LocalizedError {
    case noDeviceToken
    case approvalNoLongerValid

    public var errorDescription: String? {
        switch self {
        case .noDeviceToken:
            return "Sign in to this server again before asking for approval."
        case .approvalNoLongerValid:
            return "The approval is no longer valid. It may have expired or been used already."
        }
    }
}

public actor BackupReplayService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?

    public init(apiClient: APIClient, deviceToken: @escaping @Sendable () -> String?) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
    }

    private func authorization() throws -> String {
        guard let token = deviceToken() else { throw BackupReplayServiceError.noDeviceToken }
        return "DeviceToken \(token)"
    }

    public func policy() async throws -> BackupCrossAccountReplayPolicy {
        let config: PublicSiteConfigReplayDTO = try await apiClient.get("site-config/public/")
        return config.policy
    }

    public func createRequest(
        sourceUsername: String,
        backupCreatedAt: Date?,
        operationIDs: [String],
        operationSummary: [String: Int],
        reason: String
    ) async throws -> BackupReplayRequestDTO {
        var json: [String: Any] = [
            "source_username": sourceUsername,
            "operation_ids": operationIDs,
            "operation_summary": operationSummary,
            "reason": reason,
        ]
        if let backupCreatedAt {
            json["backup_created_at"] = ISO8601DateFormatter().string(from: backupCreatedAt)
        }
        return try await apiClient.sendRawJSON(
            "backup-replay-requests/",
            method: .post,
            json: json,
            authorizationHeader: try authorization()
        )
    }

    public func request(id: Int64) async throws -> BackupReplayRequestDTO {
        try await apiClient.get("backup-replay-requests/\(id)/", authorizationHeader: try authorization())
    }

    public func markUsed(id: Int64) async throws -> BackupReplayRequestDTO {
        do {
            return try await apiClient.sendRawJSON(
                "backup-replay-requests/\(id)/mark-used/",
                method: .post,
                json: [:],
                authorizationHeader: try authorization()
            )
        } catch APIError.http(let status, _) where status == 409 || status == 404 {
            throw BackupReplayServiceError.approvalNoLongerValid
        }
    }

    public func lookupDeletedResources(_ items: [(type: String, id: Int64)]) async throws -> [DeletedResourceDTO] {
        guard !items.isEmpty else { return [] }
        let response: DeletedResourceLookupResponse = try await apiClient.sendRawJSON(
            "deleted-resources/lookup/",
            method: .post,
            json: ["items": items.prefix(200).map { ["type": $0.type, "id": $0.id] }],
            authorizationHeader: try authorization()
        )
        return response.results
    }

    public func checkAvailability(_ items: [(type: String, id: Int64)]) async throws -> [ResourceAvailabilityDTO] {
        var unique: [(type: String, id: Int64)] = []
        var seen = Set<String>()
        for item in items where seen.insert("\(item.type):\(item.id)").inserted {
            unique.append(item)
        }
        var results: [ResourceAvailabilityDTO] = []
        var start = 0
        while start < unique.count {
            let chunk = unique[start..<min(start + 200, unique.count)]
            let response: ResourceAvailabilityResponse = try await apiClient.sendRawJSON(
                "resource-availability/",
                method: .post,
                json: ["items": chunk.map { ["type": $0.type, "id": $0.id] }],
                authorizationHeader: try authorization()
            )
            results.append(contentsOf: response.results)
            start += 200
        }
        return results
    }
}
