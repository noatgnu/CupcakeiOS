import CupcakeAuth
import CupcakeNetworking
import Foundation

public actor ProtocolsIOBrowseSyncService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?

    public init(apiClient: APIClient, deviceToken: @escaping @Sendable () -> String?) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
    }

    public func workspaces(page: Int = 1) async throws -> ProtocolsIOPage<ProtocolsIOWorkspaceDTO> {
        try await get("protocols-io/browse/workspaces/", page: page)
    }

    public func workspaceItems(workspace: String, page: Int = 1) async throws -> ProtocolsIOPage<ProtocolsIOBrowseItemDTO> {
        try await get(
            "protocols-io/browse/workspace_items/",
            page: page,
            extraQuery: [URLQueryItem(name: "workspace", value: workspace)]
        )
    }

    public func folderItems(folder: String, page: Int = 1) async throws -> ProtocolsIOPage<ProtocolsIOBrowseItemDTO> {
        try await get(
            "protocols-io/browse/folder_items/",
            page: page,
            extraQuery: [URLQueryItem(name: "folder", value: folder)]
        )
    }

    public func search(text: String, page: Int = 1) async throws -> ProtocolsIOPage<ProtocolsIOBrowseItemDTO> {
        try await get(
            "protocols-io/browse/search/",
            page: page,
            extraQuery: [URLQueryItem(name: "q", value: text)]
        )
    }

    private func get<Response: Decodable & Sendable>(
        _ path: String,
        page: Int,
        extraQuery: [URLQueryItem] = []
    ) async throws -> Response {
        guard let token = deviceToken() else {
            throw ProtocolsIOBrowseSyncError.noDeviceToken
        }
        var query = extraQuery
        query.append(URLQueryItem(name: "page", value: String(page)))
        return try await apiClient.get(path, query: query, authorizationHeader: "DeviceToken \(token)")
    }
}

public enum ProtocolsIOBrowseSyncError: Error {
    case noDeviceToken
}
