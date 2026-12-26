import Foundation
import XCTest

actor ManualJobNotesFixture {
    private let baseURL: String
    private var token: String?
    private var userID: Int?

    init(baseURL: String) {
        self.baseURL = baseURL
    }

    private func signIn() async throws {
        guard token == nil else { return }
        let login = try await request("auth/login/", method: "POST", body: [
            "username": "testuser", "password": "testuser123"
        ])
        token = try XCTUnwrap(login["access_token"] as? String)
        userID = (login["user"] as? [String: Any])?["id"] as? Int
    }

    func staffedJobID(named name: String, labGroupFromJobNamed template: String) async throws -> Int {
        try await signIn()
        let listing = try await request("instrument-jobs/?limit=500")
        let jobs = listing["results"] as? [[String: Any]] ?? []
        if let existing = jobs.first(where: { $0["job_name"] as? String == name })?["id"] as? Int {
            return existing
        }
        let labGroup = try XCTUnwrap(jobs.first { $0["job_name"] as? String == template }?["lab_group"] as? Int)
        let created = try await request("instrument-jobs/", method: "POST", body: [
            "job_name": name, "job_type": "analysis", "lab_group": labGroup, "staff": [try XCTUnwrap(userID)]
        ])
        return try XCTUnwrap(created["id"] as? Int)
    }

    func jobID(named name: String) async throws -> Int {
        try await signIn()
        let listing = try await request("instrument-jobs/?limit=500")
        let jobs = listing["results"] as? [[String: Any]] ?? []
        let match = jobs.first { $0["job_name"] as? String == name }
        return try XCTUnwrap(match?["id"] as? Int, "No job named \(name) on the test backend")
    }

    func deleteJob(jobID: Int) async throws {
        try await signIn()
        _ = try await request("instrument-jobs/\(jobID)/", method: "DELETE")
    }

    func removeNotes(jobID: Int) async throws {
        for note in try await notes(jobID: jobID) where note["annotation_type"] as? String != "booking" {
            if let id = note["id"] as? Int {
                _ = try await request("instrument-job-annotations/\(id)/", method: "DELETE")
            }
        }
    }

    func waitForTranscribedNote(jobID: Int, containing text: String, timeout: TimeInterval = 60) async throws -> [String: Any]? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let match = try await notes(jobID: jobID).first { note in
                (note["transcription"] as? String)?.localizedCaseInsensitiveContains(text) == true
            }
            if let match { return match }
            try await Task.sleep(for: .seconds(2))
        }
        return nil
    }

    func notes(jobID: Int) async throws -> [[String: Any]] {
        try await signIn()
        let listing = try await request("instrument-job-annotations/?instrument_job=\(jobID)&limit=500")
        return listing["results"] as? [[String: Any]] ?? []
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
            throw NSError(domain: "ManualJobNotes", code: status, userInfo: [
                NSLocalizedDescriptionKey: "\(method) \(path) returned \(status): \(String(decoding: data, as: UTF8.self))"
            ])
        }
        return data.isEmpty ? [:] : try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
