import CupcakeNetworking
import Foundation

public actor AuthService {
    private let apiClient: APIClient

    public init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    public func login(username: String, password: String, rememberMe: Bool = false) async throws -> LoginResponse {
        try await apiClient.send(
            "auth/login/",
            method: .post,
            body: LoginRequest(username: username, password: password, rememberMe: rememberMe)
        )
    }

    public nonisolated func orcidLoginURL() -> URL {
        apiClient.baseURL
            .appendingPathComponent("auth/orcid/login/")
            .appending(queryItems: [URLQueryItem(name: "client_type", value: "mobile")])
    }

    public func exchangeAuthCode(_ authCode: String) async throws -> LoginResponse {
        try await apiClient.send(
            "auth/exchange-code/",
            method: .post,
            body: ExchangeAuthCodeRequest(authCode: authCode)
        )
    }

    public func createDeviceToken(
        accessToken: String,
        label: String,
        permission: String = "write"
    ) async throws -> DeviceTokenDTO {
        try await apiClient.send(
            "device-tokens/",
            method: .post,
            body: DeviceTokenCreateRequest(label: label, permission: permission),
            authorizationHeader: "Bearer \(accessToken)"
        )
    }

    public func revokeDeviceToken(_ token: String) async throws {
        let header = "DeviceToken \(token)"
        var offset = 0
        let limit = 100
        while true {
            let page: PaginatedResponse<DeviceTokenDTO> = try await apiClient.get(
                "device-tokens/",
                query: [
                    URLQueryItem(name: "offset", value: String(offset)),
                    URLQueryItem(name: "limit", value: String(limit)),
                ],
                authorizationHeader: header
            )
            if let match = page.results.first(where: { $0.token == token }) {
                try await apiClient.sendNoContent("device-tokens/\(match.id)/", method: .delete, authorizationHeader: header)
                return
            }
            offset += page.results.count
            if page.next == nil || page.results.isEmpty { return }
        }
    }
}
