import CupcakeNetworking
import Foundation
import Testing

@testable import CupcakeSync

private final class InstrumentFilesRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [(String, String)] = []

    func append(_ line: String, _ body: String) {
        lock.lock()
        entries.append((line, body))
        lock.unlock()
    }

    var lines: [String] {
        lock.lock()
        defer { lock.unlock() }
        return entries.map(\.0)
    }

    var bodies: [String] {
        lock.lock()
        defer { lock.unlock() }
        return entries.map(\.1)
    }
}

final class InstrumentFilesStubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = InstrumentFilesStubProtocol.handler else {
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
        configuration.protocolClasses = [InstrumentFilesStubProtocol.self]
        return URLSession(configuration: configuration)
    }
}

@Suite("Instrument files", .serialized)
struct InstrumentFilesSyncTests {
    private func folderJSON(id: Int, name: String) -> String {
        """
        {"id":\(id),"folder_name":"\(name)","parent_folder":null,"full_path":"\(name)","child_folders_count":0,"annotations_count":0,"can_edit":false,"can_delete":false,"owner":1,"owner_name":"Test User"}
        """
    }

    private func fileJSON(id: Int, instrument: Int, folder: Int) -> String {
        """
        {"id":\(id),"instrument":\(instrument),"folder":\(folder),"folder_name":"Manuals","annotation":\(id + 100),"annotation_name":"manual-\(id).pdf","annotation_type":"file","annotation_text":"","file_url":"https://lims.example.org/api/v1/annotations/\(id + 100)/download/?token=t","created_at":"2026-12-30T10:00:00Z"}
        """
    }

    private func requestBody(_ request: URLRequest) -> String {
        if let body = request.httpBody { return String(decoding: body, as: UTF8.self) }
        guard let stream = request.httpBodyStream else { return "" }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count > 0 { data.append(buffer, count: count) } else { break }
        }
        return String(decoding: data, as: UTF8.self)
    }

    private func makeService(_ handler: @escaping @Sendable (URLRequest) -> (Int, String)) -> InstrumentManagementSyncService {
        InstrumentFilesStubProtocol.handler = { request in
            let (status, body) = handler(request)
            return (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
        let client = APIClient(baseURL: URL(string: "https://lims.example.org/api/v1/")!, session: InstrumentFilesStubProtocol.makeSession())
        return InstrumentManagementSyncService(apiClient: client, deviceToken: { "device" })
    }

    @Test("lists the folders in Manuals, Certificates, Maintenance order")
    func ordersFolders() async throws {
        let service = makeService { _ in
            (200, "[\(folderJSON(id: 4, name: "Maintenance")),\(folderJSON(id: 2, name: "Certificates")),\(folderJSON(id: 3, name: "Manuals"))]")
        }
        let folders = try await service.instrumentFolders(instrumentServerID: 1)
        #expect(folders.map(\.folderName) == ["Manuals", "Certificates", "Maintenance"])
    }

    @Test("reads every page of an instrument's files")
    func readsAllPages() async throws {
        let log = InstrumentFilesRequestLog()
        let service = makeService { request in
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
            let offset = components.queryItems?.first { $0.name == "offset" }?.value ?? ""
            log.append("\(components.path) \(offset)", "")
            if offset == "0" {
                return (200, "{\"count\":2,\"next\":\"more\",\"previous\":null,\"results\":[\(fileJSON(id: 1, instrument: 1, folder: 3))]}")
            }
            return (200, "{\"count\":2,\"next\":null,\"previous\":null,\"results\":[\(fileJSON(id: 2, instrument: 1, folder: 3))]}")
        }
        let files = try await service.instrumentFiles(instrumentServerID: 1)
        #expect(files.map(\.id) == [1, 2])
        #expect(files.first?.displayName == "manual-1.pdf")
        #expect(log.lines == ["/api/v1/instrument-annotations/ 0", "/api/v1/instrument-annotations/ 1"])
    }

    @Test("uploads a document into the chosen folder")
    func uploadsIntoFolder() async throws {
        let log = InstrumentFilesRequestLog()
        let service = makeService { request in
            let path = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.path
            log.append("\(request.httpMethod ?? "") \(path)", requestBody(request))
            return (200, "{\"annotation_id\":201,\"instrument_annotation_id\":12,\"message\":\"ok\"}")
        }
        try await service.uploadInstrumentFile(
            instrumentServerID: 1, folderServerID: 3, description: "Operator manual",
            fileName: "manual.pdf", mimeType: "application/pdf", data: Data("pdf".utf8)
        )
        #expect(log.lines == ["POST /api/v1/upload/instrument-annotation-chunks/"])
        let body = try #require(log.bodies.first)
        for (name, value) in [("instrument_id", "1"), ("folder_id", "3"), ("annotation", "Operator manual"), ("annotation_type", "file")] {
            #expect(body.contains("name=\"\(name)\"\r\n\r\n\(value)\r\n"))
        }
    }

    @Test("reports an upload the server could not attach")
    func reportsUnlinkedUpload() async throws {
        let service = makeService { _ in
            (200, "{\"annotation_id\":null,\"instrument_annotation_id\":null,\"warning\":\"File uploaded but annotation creation failed\"}")
        }
        await #expect(throws: InstrumentManagementSyncError.self) {
            try await service.uploadInstrumentFile(
                instrumentServerID: 1, folderServerID: 3, description: "", fileName: "a.txt", mimeType: "text/plain", data: Data("a".utf8)
            )
        }
    }
}
