import Foundation
import XCTest

actor ManualAdminToolsFixture {
    static let tableName = "HEp-3 SDRF tools"
    static let instrumentID = 1
    static let maintenanceLogID = 3
    static let labGroupID = 1
    static let labGroupName = "Translational Oncology Lab"
    static let invitedEmail = "hep3-collaborator@example.org"
    static let vendorName = "HEp-3 Service Partners"
    static let tableTemplateName = "HEp-3 dormancy template"
    static let templateTableName = "HEp-3 D14 follow-up"
    static let instrumentFileName = "ltq-velos-operating-guide.txt"
    static let editedJobID = 3
    static let editedJobName = "HEp-3 dormancy (PXD036453)"
    static let historyJobName = "HEp-3 pilot search"
    static let storedReagentID = 3
    static let lowStockTitle = "Low Stock Alert: Trypsin Gold (MS Grade)"
    static let maintenanceDueTitle = "Maintenance Due: LTQ Orbitrap Velos"
    static let personMessageTitle = "Bench swap"

    static func fixturePath(_ name: String) -> String {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name)").path
    }

    private let baseURL: String
    private var token: String?

    init(baseURL: String) {
        self.baseURL = baseURL
    }

    private func signIn() async throws {
        guard token == nil else { return }
        let login = try await request("auth/login/", method: "POST", body: ["username": "testuser", "password": "testuser123"])
        token = try XCTUnwrap(login["access_token"] as? String)
    }

    func seedTable() async throws -> Int {
        try await removeTables()
        let table = try await request("metadata-tables/", method: "POST", body: ["name": Self.tableName, "sample_count": 2])
        let tableID = try XCTUnwrap(table["id"] as? Int)
        for (name, type, value) in [
            ("comment[data file]", "comment", "HEp-3_D0_rep1.raw"),
            ("characteristics[organism]", "characteristics", "homo sapiens"),
            ("source name", "source_name", "HEp-3 D0"),
        ] {
            _ = try await request("metadata-columns/", method: "POST", body: ["metadata_table": tableID, "name": name, "type": type, "value": value])
        }
        return tableID
    }

    func removeTables() async throws {
        try await signIn()
        let listing = try await request("metadata-tables/?search=\(Self.tableName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")&limit=50")
        for table in listing["results"] as? [[String: Any]] ?? [] where table["name"] as? String == Self.tableName {
            if let id = table["id"] as? Int {
                _ = try await request("metadata-tables/\(id)/", method: "DELETE")
            }
        }
    }

    func columnNames(tableID: Int) async throws -> [String] {
        try await signIn()
        let table = try await request("metadata-tables/\(tableID)/")
        let columns = table["columns"] as? [[String: Any]] ?? []
        return columns.sorted { ($0["column_position"] as? Int ?? 0) < ($1["column_position"] as? Int ?? 0) }.compactMap { $0["name"] as? String }
    }

    func support() async throws -> [String: Any]? {
        try await signIn()
        let detail = try await request("instruments/\(Self.instrumentID)/")
        return (detail["support_information"] as? [[String: Any]] ?? []).first { $0["vendor_name"] as? String == Self.vendorName }
    }

    func permission(username: String) async throws -> [String: Any]? {
        try await signIn()
        let listing = try await request("instrument-permissions/?instrument=\(Self.instrumentID)&limit=100")
        return (listing["results"] as? [[String: Any]] ?? []).first { $0["user_username"] as? String == username }
    }

    func attachments() async throws -> [[String: Any]] {
        try await signIn()
        let listing = try await request("maintenance-log-annotations/?maintenance_log=\(Self.maintenanceLogID)&limit=100")
        return listing["results"] as? [[String: Any]] ?? []
    }

    func invite() async throws {
        try await signIn()
        _ = try await request("lab-groups/\(Self.labGroupID)/invite_user/", method: "POST", body: [
            "invited_email": Self.invitedEmail, "message": "Join the HEp-3 dormancy project",
        ])
    }

    func invitationStatuses() async throws -> [String] {
        try await signIn()
        let listing = try await request("lab-group-invitations/?lab_group=\(Self.labGroupID)&limit=100")
        return (listing["results"] as? [[String: Any]] ?? [])
            .filter { $0["invited_email"] as? String == Self.invitedEmail }
            .compactMap { $0["status"] as? String }
    }

    func cleanUpInstrumentAndInvitations() async throws {
        try await signIn()
        if let info = try await support(), let id = info["id"] as? Int {
            let contacts = (info["vendor_contacts"] as? [[String: Any]] ?? []) + (info["manufacturer_contacts"] as? [[String: Any]] ?? [])
            for contact in contacts {
                for detail in contact["contact_details"] as? [[String: Any]] ?? [] {
                    if let detailID = detail["id"] as? Int { _ = try? await request("external-contact-details/\(detailID)/", method: "DELETE") }
                }
                if let contactID = contact["id"] as? Int { _ = try? await request("external-contacts/\(contactID)/", method: "DELETE") }
            }
            _ = try await request("support-information/\(id)/", method: "DELETE")
        }
        if let permission = try await permission(username: "submitter"), let id = permission["id"] as? Int {
            _ = try await request("instrument-permissions/\(id)/", method: "DELETE")
        }
        for attachment in try await attachments() {
            if let id = attachment["id"] as? Int { _ = try await request("maintenance-log-annotations/\(id)/", method: "DELETE") }
        }
        let listing = try await request("lab-group-invitations/?lab_group=\(Self.labGroupID)&limit=100")
        for invitation in listing["results"] as? [[String: Any]] ?? [] where invitation["invited_email"] as? String == Self.invitedEmail {
            if let id = invitation["id"] as? Int {
                _ = try await request("lab-group-invitations/\(id)/", method: "DELETE")
            }
        }
    }

    func instrumentFiles() async throws -> [[String: Any]] {
        try await signIn()
        let listing = try await request("instrument-annotations/?instrument=\(Self.instrumentID)&limit=100")
        return (listing["results"] as? [[String: Any]] ?? []).filter { $0["instrument"] as? Int == Self.instrumentID }
    }

    func removeInstrumentFiles() async throws {
        for file in try await instrumentFiles() {
            if let id = file["id"] as? Int { _ = try await request("instrument-annotations/\(id)/", method: "DELETE") }
        }
    }

    func templateTables() async throws -> [[String: Any]] {
        try await signIn()
        let query = Self.templateTableName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let listing = try await request("metadata-tables/?search=\(query)&limit=50")
        return (listing["results"] as? [[String: Any]] ?? []).filter { $0["name"] as? String == Self.templateTableName }
    }

    func removeTemplateTables() async throws {
        for table in try await templateTables() {
            if let id = table["id"] as? Int { _ = try await request("metadata-tables/\(id)/", method: "DELETE") }
        }
    }

    func seedSearchEngineHistory() async throws {
        try await signIn()
        _ = try await request("instrument-jobs/", method: "POST", body: [
            "job_name": Self.historyJobName, "job_type": "analysis", "search_engine": "MaxQuant", "search_engine_version": "2.4.2"
        ])
    }

    func restoreJobDetails() async throws {
        try await signIn()
        let query = Self.historyJobName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let listing = try await request("instrument-jobs/?search=\(query)&limit=50")
        for job in (listing["results"] as? [[String: Any]] ?? []) where job["job_name"] as? String == Self.historyJobName {
            if let id = job["id"] as? Int { _ = try await request("instrument-jobs/\(id)/", method: "DELETE") }
        }
        _ = try await request("instrument-jobs/\(Self.editedJobID)/", method: "PATCH", body: [
            "job_name": Self.editedJobName, "sample_number": NSNull(), "search_engine": NSNull(),
            "search_engine_version": NSNull(), "method": NSNull(), "location": NSNull()
        ])
    }

    func jobDetails(id: Int) async throws -> [String: Any] {
        try await signIn()
        return try await request("instrument-jobs/\(id)/")
    }

    func seedSystemNotifications() async throws {
        try await removeSeededNotifications()
        _ = try await request("notifications/mark_all_read/?system_only=true", method: "POST")
        _ = try await request("instruments/\(Self.instrumentID)/send_test_notification/", method: "POST", body: ["notification_type": "maintenance_due"])
        _ = try await request("stored-reagents/\(Self.storedReagentID)/send_test_notification/", method: "POST", body: ["notification_type": "low_stock"])
        let me = try await request("users/?username=testuser")
        let userID = try XCTUnwrap((me["results"] as? [[String: Any]])?.first?["id"] as? Int)
        _ = try await request("notifications/", method: "POST", body: [
            "title": Self.personMessageTitle, "message": "Can we swap Tuesday slots?", "notification_type": "user", "recipient": userID
        ])
    }

    func removeSeededNotifications() async throws {
        try await signIn()
        let titles: Set<String> = [Self.lowStockTitle, Self.maintenanceDueTitle, Self.personMessageTitle]
        for notification in try await allNotifications() where titles.contains(notification["title"] as? String ?? "") {
            if let id = notification["id"] as? String { _ = try await request("notifications/\(id)/", method: "DELETE") }
        }
    }

    func notificationReadStates() async throws -> [String: Bool] {
        try await signIn()
        var states: [String: Bool] = [:]
        for notification in try await allNotifications() {
            if let title = notification["title"] as? String { states[title] = notification["is_read"] as? Bool ?? false }
        }
        return states
    }

    private func allNotifications() async throws -> [[String: Any]] {
        let listing = try await request("notifications/?limit=200")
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
            throw NSError(domain: "ManualAdminTools", code: status, userInfo: [
                NSLocalizedDescriptionKey: "\(method) \(path) returned \(status): \(String(decoding: data, as: UTF8.self))"
            ])
        }
        return data.isEmpty ? [:] : try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
