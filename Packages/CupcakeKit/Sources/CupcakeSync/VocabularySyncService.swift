import CupcakeAuth
import CupcakeNetworking
import Foundation

public actor VocabularySyncService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?

    public init(apiClient: APIClient, deviceToken: @escaping @Sendable () -> String?) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
    }

    public func list(
        provider: String? = nil,
        kind: String? = nil,
        status: String? = nil,
        search: String? = nil,
        limit: Int = 50,
        offset: Int = 0
    ) async throws -> PaginatedResponse<VocabularyDTO> {
        guard let token = deviceToken() else {
            throw VocabularySyncError.noDeviceToken
        }
        var query: [URLQueryItem] = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        if let provider, !provider.isEmpty { query.append(URLQueryItem(name: "provider", value: provider)) }
        if let kind, !kind.isEmpty { query.append(URLQueryItem(name: "kind", value: kind)) }
        if let status, !status.isEmpty { query.append(URLQueryItem(name: "status", value: status)) }
        if let search, !search.isEmpty { query.append(URLQueryItem(name: "search", value: search)) }
        return try await apiClient.get("vocabularies/", query: query, authorizationHeader: "DeviceToken \(token)")
    }

    public func fetchTerms(
        vocabularyKey: String,
        search: String? = nil,
        includeObsolete: Bool = false,
        limit: Int = 50,
        offset: Int = 0
    ) async throws -> PaginatedResponse<VocabularyTermDTO> {
        guard let token = deviceToken() else {
            throw VocabularySyncError.noDeviceToken
        }
        var query: [URLQueryItem] = [
            URLQueryItem(name: "vocabulary", value: vocabularyKey),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        if let search, !search.isEmpty { query.append(URLQueryItem(name: "search", value: search)) }
        if includeObsolete { query.append(URLQueryItem(name: "include_obsolete", value: "true")) }
        return try await apiClient.get("vocabulary-terms/", query: query, authorizationHeader: "DeviceToken \(token)")
    }
}

public enum VocabularySyncError: Error {
    case noDeviceToken
}
