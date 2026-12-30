import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData
import Testing

@testable import CupcakeSync

private final class CreateTableRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [(String, [String: Any])] = []

    func append(_ path: String, _ body: [String: Any]) {
        lock.lock()
        entries.append((path, body))
        lock.unlock()
    }

    var first: (String, [String: Any])? {
        lock.lock()
        defer { lock.unlock() }
        return entries.first
    }
}

final class CreateTableStubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = CreateTableStubProtocol.handler else {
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
        configuration.protocolClasses = [CreateTableStubProtocol.self]
        return URLSession(configuration: configuration)
    }
}

@Suite("Create table from template", .serialized)
struct CreateTableFromTemplateTests {
    private func body(of request: URLRequest) -> [String: Any] {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count > 0 { data.append(buffer, count: count) } else { break }
            }
        }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    @Test("sends the template, name, sample count and lab group")
    func sendsRequest() async throws {
        let log = CreateTableRequestLog()
        CreateTableStubProtocol.handler = { request in
            log.append(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.path, body(of: request))
            let json = #"{"id": 300, "name": "HEp-3 D14", "sample_count": 3, "version": "1.0", "is_published": false, "can_edit": true, "columns": []}"#
            return (HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }
        let schema = Schema([CachedMetadataTableTemplate.self, CachedRecordAuthor.self, CachedSessionAnnotationMetadataLink.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let client = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: CreateTableStubProtocol.makeSession())
        let service = MetadataTableTemplateSyncService(modelContainer: container, apiClient: client, deviceToken: { "test-token" })

        let table = try await service.createTable(
            fromTemplate: 7, name: "HEp-3 D14", description: "", sampleCount: 3, labGroupServerID: 1
        )

        #expect(table.id == 300)
        let (path, sent) = try #require(log.first)
        #expect(path == "/api/v1/metadata-table-templates/create_table_from_template/")
        #expect(sent["name"] as? String == "HEp-3 D14")
        #expect(sent["template_id"] as? Int == 7)
        #expect(sent["sample_count"] as? Int == 3)
        #expect(sent["lab_group_id"] as? Int == 1)
        #expect(sent["description"] == nil)
    }
}
