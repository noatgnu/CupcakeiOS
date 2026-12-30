import CupcakeNetworking
import Foundation

public enum SystemNotificationError: Error, Equatable {
    case noDeviceToken
    case unavailable
}

public actor SystemNotificationService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?

    public init(apiClient: APIClient, deviceToken: @escaping @Sendable () -> String?) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
    }

    public func fetch(unreadOnly: Bool = false) async throws -> [SystemNotificationDTO] {
        let token = try requireToken()
        let path = unreadOnly ? "notifications/unread/" : "notifications/"
        let query = [
            URLQueryItem(name: "system_only", value: "true"),
            URLQueryItem(name: "limit", value: "100"),
        ]
        do {
            let page: PaginatedResponse<SystemNotificationDTO> = try await apiClient.get(
                path, query: query, authorizationHeader: "DeviceToken \(token)"
            )
            return page.results
                .filter { $0.sender == nil }
                .sorted { ($0.createdDate ?? .distantPast) > ($1.createdDate ?? .distantPast) }
        } catch APIError.http(status: 404, _) {
            throw SystemNotificationError.unavailable
        }
    }

    public func unreadCount() async throws -> Int {
        try await fetch(unreadOnly: true).count
    }

    public func markRead(id: String) async throws {
        let token = try requireToken()
        try await apiClient.sendNoContent(
            "notifications/\(id)/mark_read/", method: .post, authorizationHeader: "DeviceToken \(token)"
        )
    }

    public func markAllRead(_ notifications: [SystemNotificationDTO]) async throws {
        for notification in notifications where !notification.isRead && notification.sender == nil {
            try await markRead(id: notification.id)
        }
    }

    private func requireToken() throws -> String {
        guard let token = deviceToken() else { throw SystemNotificationError.noDeviceToken }
        return token
    }
}
