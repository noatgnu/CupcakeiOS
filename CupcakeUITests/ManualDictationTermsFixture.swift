import Foundation
import XCTest

actor ManualDictationTermsFixture {
    private let baseURL: String
    private var token: String?

    init(baseURL: String) {
        self.baseURL = baseURL
    }

    private func signIn() async throws {
        guard token == nil else { return }
        let login = try await request("auth/login/", method: "POST", body: [
            "username": "testuser", "password": "testuser123"
        ])
        token = try XCTUnwrap(login["access_token"] as? String)
    }

    func removeDictationNotes() async throws {
        try await signIn()
        let listing = try await request("step-annotations/?limit=500")
        let annotations = listing["results"] as? [[String: Any]] ?? []
        for annotation in annotations where annotation["annotation_type"] as? String == "audio" {
            let transcription = annotation["transcription"] as? String
            let isFixtureNote = transcription == nil
                || transcription?.localizedCaseInsensitiveContains("surnageant") == true
                || transcription?.localizedCaseInsensitiveContains("centrifug") == true
            if isFixtureNote, let id = annotation["id"] as? Int {
                _ = try await request("step-annotations/\(id)/", method: "DELETE")
            }
        }
    }

    func removeSessionDictationNotes() async throws {
        try await signIn()
        let listing = try await request("session-annotations/?limit=500")
        let annotations = listing["results"] as? [[String: Any]] ?? []
        for annotation in annotations where annotation["annotation_type"] as? String == "audio" {
            let transcription = annotation["transcription"] as? String
            let isFixtureNote = transcription == nil
                || transcription?.localizedCaseInsensitiveContains("surnageant") == true
                || transcription?.localizedCaseInsensitiveContains("centrifug") == true
            if isFixtureNote, let id = annotation["id"] as? Int {
                _ = try await request("session-annotations/\(id)/", method: "DELETE")
            }
        }
    }

    func waitForTranscribedSessionNote(containing text: String, timeout: TimeInterval = 60) async throws -> Bool {
        try await signIn()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let listing = try await request("session-annotations/?limit=500")
            let annotations = listing["results"] as? [[String: Any]] ?? []
            let found = annotations.contains { annotation in
                annotation["annotation_type"] as? String == "audio"
                    && annotation["transcribed"] as? Bool == true
                    && (annotation["transcription"] as? String)?.localizedCaseInsensitiveContains(text) == true
            }
            if found { return true }
            try await Task.sleep(for: .seconds(2))
        }
        return false
    }

    func removeAllTerms() async throws {
        try await signIn()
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
        try? await removeDictationNotes()
        try? await removeSessionDictationNotes()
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
