import Foundation
import XCTest

actor ManualProjectHistoryFixture {
    let projectName = "HEp-3 dormancy study"
    let jobName: String
    let columnName = "characteristics[organism]"
    let suggestedValue = "Homo sapiens"

    private let baseURL: String
    private var token: String?
    private var createdPaths: [String] = []
    private var columnID: Int?

    init(baseURL: String, jobName: String = "HEp-3 dormancy analysis") {
        self.baseURL = baseURL
        self.jobName = jobName
    }

    func prepare() async throws {
        let login = try await request("auth/login/", method: "POST", body: [
            "username": "testuser", "password": "testuser123"
        ])
        token = try XCTUnwrap(login["access_token"] as? String)
        let project = try await create("projects/", body: ["project_name": projectName])
        let session = try await create("sessions/", body: ["name": "HEp-3 Dormancy Run 1", "projects": [project]])
        let annotation = try await create("session-annotations/", body: [
            "session": session,
            "annotation_data": ["annotation_type": "text", "annotation": "Sample preparation observations"]
        ])
        _ = try await request("session-annotations/\(annotation)/add_metadata_column/", method: "POST", body: [
            "name": columnName, "type": "characteristics", "value": suggestedValue
        ])
        let table = try await create("metadata-tables/", body: ["name": "HEp-3 sample metadata", "sample_count": 1])
        let added = try await request("metadata-tables/\(table)/add_column/", method: "POST", body: [
            "column_data": ["name": columnName, "type": "characteristics"]
        ])
        columnID = try XCTUnwrap((added["column"] as? [String: Any])?["id"] as? Int)
        _ = try await create("instrument-jobs/", body: [
            "job_name": jobName, "job_type": "analysis", "metadata_table": table, "project": project
        ])
    }

    func savedValue() async throws -> String? {
        let id = try XCTUnwrap(columnID)
        return try await request("metadata-columns/\(id)/")["value"] as? String
    }

    func cleanUp() async {
        for path in createdPaths.reversed() {
            _ = try? await request(path, method: "DELETE")
        }
    }

    private func create(_ path: String, body: [String: Any]) async throws -> Int {
        let response = try await request(path, method: "POST", body: body)
        let id = try XCTUnwrap(response["id"] as? Int)
        createdPaths.append("\(path)\(id)/")
        return id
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
            throw NSError(domain: "ManualProjectHistory", code: status, userInfo: [
                NSLocalizedDescriptionKey: "\(method) \(path) returned \(status): \(String(decoding: data, as: UTF8.self))"
            ])
        }
        return data.isEmpty ? [:] : try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
