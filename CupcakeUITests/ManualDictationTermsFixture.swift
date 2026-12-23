import Foundation
import XCTest

actor ManualDictationTermsFixture {
    private let baseURL: String
    private var token: String?

    init(baseURL: String) {
        self.baseURL = baseURL
    }

    func removeAllTerms() async throws {
        if token == nil {
            let login = try await request("auth/login/", method: "POST", body: [
                "username": "testuser", "password": "testuser123"
            ])
            token = try XCTUnwrap(login["access_token"] as? String)
        }
        let listing = try await request("transcription-terms/?limit=500")
        let terms = listing["results"] as? [[String: Any]] ?? []
        for term in terms {
            if let id = term["id"] as? Int {
                _ = try await request("transcription-terms/\(id)/", method: "DELETE")
            }
        }
    }

    func cleanUp() async {
        try? await removeAllTerms()
    }

    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> [String: Any] {
        let url = try XCTUnwrap(URL(string: baseURL + path))
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = method
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = try XCTUnwrap(response as? HTTPURLResponse).statusCode
        guard (200..<300).contains(status) else {
            throw NSError(domain: "ManualDictationTerms", code: status, userInfo: [
                NSLocalizedDescriptionKey: "\(method) \(path) returned \(status): \(String(decoding: data, as: UTF8.self))"
            ])
        }
        return data.isEmpty ? [:] : try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
