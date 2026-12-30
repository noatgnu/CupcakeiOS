import CupcakeNetworking
import Foundation
import Testing

@testable import CupcakeSync

private final class NotificationRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [URLRequest] = []

    func append(_ request: URLRequest) {
        lock.lock()
        entries.append(request)
        lock.unlock()
    }

    var all: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }
}

final class SystemNotificationStubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = SystemNotificationStubProtocol.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SystemNotificationStubProtocol.self]
        return URLSession(configuration: configuration)
    }
}

@Suite("System notifications", .serialized)
struct SystemNotificationServiceTests {
    private static let listJSON = """
    {"count": 4, "next": null, "previous": null, "results": [
      {"id": "a", "title": "Maintenance Completed: Orbitrap", "message": "Done", "notification_type": "maintenance",
       "priority": "normal", "sender": null, "is_read": false, "created_at": "2026-12-05T18:12:38.273526Z",
       "related_object_type": "instrument", "object_id": 1, "data": {"maintenance_type": "Routine"}},
      {"id": "b", "title": "Hello", "message": "From a person", "notification_type": "user",
       "priority": "normal", "sender": 7, "is_read": false, "created_at": "2026-12-30T10:00:00Z",
       "related_object_type": null, "object_id": null, "data": {}},
      {"id": "c", "title": "Low Stock Alert: Trypsin", "message": "2 left", "notification_type": "inventory",
       "priority": "high", "sender": null, "is_read": true, "created_at": "2026-12-29T16:27:56Z",
       "related_object_type": "storedreagent", "object_id": 3, "data": {"link": "/reagents/3"}},
      {"id": "d", "title": "Usage approved", "message": "Approved", "notification_type": "system",
       "priority": "normal", "sender": null, "is_read": false, "created_at": "2026-12-28T09:00:00Z",
       "related_object_type": "instrumentusage", "object_id": 12, "data": {}}
    ]}
    """

    private func makeService(log: NotificationRequestLog, status: Int = 200) -> SystemNotificationService {
        SystemNotificationStubProtocol.handler = { request in
            log.append(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            if request.httpMethod == "POST" {
                return (response, Data("{}".utf8))
            }
            return (response, Data(Self.listJSON.utf8))
        }
        let client = APIClient(
            baseURL: URL(string: "https://example.test/api/v1/")!, session: SystemNotificationStubProtocol.makeSession()
        )
        return SystemNotificationService(apiClient: client, deviceToken: { "test-token" })
    }

    @Test("asks for system notifications only and drops anything with a sender")
    func fetchKeepsOnlySystemNotifications() async throws {
        let log = NotificationRequestLog()
        let notifications = try await makeService(log: log).fetch()
        #expect(notifications.map(\.id) == ["c", "d", "a"])
        let url = try #require(log.all.first?.url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(url.path(percentEncoded: false) == "/api/v1/notifications/")
        #expect(items.contains(URLQueryItem(name: "system_only", value: "true")))
    }

    @Test("links instruments and stored reagents, nothing else")
    func targetsFollowTheRelatedObject() async throws {
        let notifications = try await makeService(log: NotificationRequestLog()).fetch()
        let byID = Dictionary(uniqueKeysWithValues: notifications.map { ($0.id, $0) })
        #expect(byID["a"]?.target == .instrument(serverID: 1))
        #expect(byID["c"]?.target == .storedReagent(serverID: 3))
        #expect(byID["d"]?.target == nil)
    }

    @Test("mark all read marks each unread system notification and never a person's message")
    func markAllReadSkipsMessagesFromPeople() async throws {
        let log = NotificationRequestLog()
        let service = makeService(log: log)
        let notifications = [
            SystemNotificationDTO(id: "a", title: "", message: "", notificationType: "maintenance"),
            SystemNotificationDTO(id: "b", title: "", message: "", notificationType: "user", sender: 7),
            SystemNotificationDTO(id: "c", title: "", message: "", notificationType: "inventory", isRead: true),
        ]
        try await service.markAllRead(notifications)
        #expect(log.all.map { $0.url?.path(percentEncoded: false) } == ["/api/v1/notifications/a/mark_read/"])
        #expect(log.all.first?.httpMethod == "POST")
    }

    @Test("a server without the notifications module reports unavailable")
    func missingModuleIsUnavailable() async throws {
        let service = makeService(log: NotificationRequestLog(), status: 404)
        await #expect(throws: SystemNotificationError.unavailable) {
            try await service.fetch(unreadOnly: true)
        }
    }
}
