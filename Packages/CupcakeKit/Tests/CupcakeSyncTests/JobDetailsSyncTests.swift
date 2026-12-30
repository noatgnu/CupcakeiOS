import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData
import Testing

@testable import CupcakeSync

private final class JobDetailsRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [(method: String, path: String, body: [String: Any])] = []

    func append(_ method: String, _ path: String, _ body: [String: Any]) {
        lock.lock()
        entries.append((method, path, body))
        lock.unlock()
    }

    var all: [(method: String, path: String, body: [String: Any])] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }
}

final class JobDetailsStubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = JobDetailsStubProtocol.handler else {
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
        configuration.protocolClasses = [JobDetailsStubProtocol.self]
        return URLSession(configuration: configuration)
    }
}

@Suite("Job details", .serialized)
struct JobDetailsSyncTests {
    private static func body(of request: URLRequest) -> [String: Any] {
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

    private func makeService() throws -> (InstrumentJobSyncService, ModelContainer) {
        let schema = Schema([CachedInstrumentJob.self, CachedProject.self, CachedRecordAuthor.self, CachedSessionAnnotationMetadataLink.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let client = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: JobDetailsStubProtocol.makeSession())
        return (InstrumentJobSyncService(modelContainer: container, apiClient: client, deviceToken: { "test-token" }), container)
    }

    @Test("update sends every field in snake case and null for cleared ones")
    func encodesClearedFieldsAsNull() throws {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let request = UpdateInstrumentJobDetailsRequest(
            jobName: "HEp-3 D14", sampleNumber: 6, searchEngine: "MaxQuant", searchEngineVersion: nil, method: nil, location: "Orbitrap room"
        )
        let json = try #require(try JSONSerialization.jsonObject(with: encoder.encode(request)) as? [String: Any])
        #expect(json["job_name"] as? String == "HEp-3 D14")
        #expect(json["sample_number"] as? Int == 6)
        #expect(json["search_engine"] as? String == "MaxQuant")
        #expect(json["search_engine_version"] is NSNull)
        #expect(json["method"] is NSNull)
        #expect(json["location"] as? String == "Orbitrap room")
    }

    @Test("clearing the funder sends null instead of leaving it out")
    func fundingClearsWithNull() throws {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let data = try encoder.encode(UpdateInstrumentJobFunderCostCenterRequest(funder: nil, costCenter: "CC-12"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["funder"] is NSNull)
        #expect(json["cost_center"] as? String == "CC-12")
    }

    @Test("autocomplete keeps search engine names that contain underscores")
    func autocompleteKeepsEngineNames() async throws {
        JobDetailsStubProtocol.handler = { request in
            let json = #"{"funders": ["NIH"], "cost_centers": ["CC-12"], "search_engines": {"MS_Fragger": ["4.1", "4.0"], "DIA-NN": []}}"#
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }
        let (service, _) = try makeService()

        let fields = try await service.jobAutocompleteFields()

        #expect(fields.funders == ["NIH"])
        #expect(fields.costCenters == ["CC-12"])
        #expect(fields.searchEngineNames == ["DIA-NN", "MS_Fragger"])
        #expect(fields.versions(for: "ms_fragger ") == ["4.1", "4.0"])
        #expect(fields.versions(for: "Unknown").isEmpty)
    }

    @Test("loads details and saves them back, refreshing the cached job name")
    func loadsAndSavesDetails() async throws {
        let log = JobDetailsRequestLog()
        JobDetailsStubProtocol.handler = { request in
            let path = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.path
            log.append(request.httpMethod ?? "", path, JobDetailsSyncTests.body(of: request))
            let name = request.httpMethod == "PATCH" ? "HEp-3 D14 renamed" : "HEp-3 D14"
            let json = """
            {"id": 42, "job_name": "\(name)", "job_type": "analysis", "status": "draft", "staff": [], "staff_usernames": [],
             "sample_number": 6, "search_engine": "MaxQuant", "search_engine_version": "2.4", "method": "DDA", "location": null, "can_edit": true}
            """
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }
        let (service, container) = try makeService()

        let details = try await service.fetchJobDetails(serverID: 42)
        #expect(details.sampleNumber == 6)
        #expect(details.searchEngineVersion == "2.4")
        #expect(details.location == nil)
        #expect(details.canEdit)

        try await service.updateJobDetails(
            jobServerID: 42,
            details: UpdateInstrumentJobDetailsRequest(
                jobName: "HEp-3 D14 renamed", sampleNumber: 8, searchEngine: "MaxQuant", searchEngineVersion: "2.4", method: "DDA", location: nil
            )
        )

        let requests = log.all
        #expect(requests.map(\.method) == ["GET", "PATCH"])
        #expect(requests.allSatisfy { $0.path == "/api/v1/instrument-jobs/42/" })
        #expect(requests[1].body["sample_number"] as? Int == 8)
        #expect(requests[1].body["location"] is NSNull)
        let context = ModelContext(container)
        let cached = try context.fetch(FetchDescriptor<CachedInstrumentJob>())
        #expect(cached.map(\.jobName) == ["HEp-3 D14 renamed"])
    }
}
