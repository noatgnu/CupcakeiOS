import CupcakeNetworking
import Foundation
import Testing

@testable import CupcakeAuth

private final class SignOutRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String] = []

    func append(_ entry: String) {
        lock.lock()
        entries.append(entry)
        lock.unlock()
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }
}

@Suite("AuthManager sign-out", .serialized)
struct AuthManagerSignOutTests {
    private func tokenJSON(id: Int, token: String) -> String {
        """
        {"id":\(id),"token":"\(token)","label":"Device \(id)","description":"","permission":"write","enabled":true,"user":1,"username":"testuser","created_at":"2026-12-30T10:00:00Z","last_used_at":null,"expires_at":null,"is_expired":false}
        """
    }

    private func makeManager(account: String) -> (AuthManager, KeychainStore) {
        let keychain = KeychainStore(service: "com.erymonite.cupcake.tests", account: account)
        let client = APIClient(baseURL: URL(string: "https://lims.example.org/api/v1/")!, session: StubURLProtocol.makeSession())
        return (AuthManager(authService: AuthService(apiClient: client), keychain: keychain), keychain)
    }

    @Test("revokes this device's token on the server before forgetting it")
    func revokesOwnTokenAcrossPages() async throws {
        let log = SignOutRequestLog()
        let first = (1...100).map { tokenJSON(id: $0, token: "other-\($0)") }.joined(separator: ",")
        let second = tokenJSON(id: 101, token: "this-device")
        StubURLProtocol.handler = { request in
            let method = request.httpMethod ?? "GET"
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)
            let path = components?.path ?? ""
            let offset = components?.queryItems?.first(where: { $0.name == "offset" })?.value ?? ""
            log.append("\(method) \(path) \(offset) \(request.value(forHTTPHeaderField: "Authorization") ?? "")")
            if method == "DELETE" {
                return (HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!, Data())
            }
            let body = offset == "0"
                ? "{\"count\":101,\"next\":\"https://lims.example.org/api/v1/device-tokens/?offset=100\",\"previous\":null,\"results\":[\(first)]}"
                : "{\"count\":101,\"next\":null,\"previous\":null,\"results\":[\(second)]}"
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
        let (manager, keychain) = makeManager(account: "sign-out-revoke")
        defer { keychain.delete() }
        try keychain.save("this-device")

        await manager.signOut()

        #expect(log.all == [
            "GET /api/v1/device-tokens/ 0 DeviceToken this-device",
            "GET /api/v1/device-tokens/ 100 DeviceToken this-device",
            "DELETE /api/v1/device-tokens/101/  DeviceToken this-device",
        ])
        #expect(keychain.load() == nil)
    }

    @Test("still signs out on the device when the server cannot be reached")
    func signsOutWhenOffline() async throws {
        StubURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        let (manager, keychain) = makeManager(account: "sign-out-offline")
        defer { keychain.delete() }
        try keychain.save("this-device")

        await manager.signOut()

        #expect(keychain.load() == nil)
    }
}
