import Foundation
import SwiftData
import Testing
@testable import Cupcake
@testable import CupcakeModels
@testable import CupcakeNetworking
@testable import CupcakeSync

final class LocalSDRFStubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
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
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LocalSDRFStubURLProtocol.self]
        return URLSession(configuration: config)
    }

    static func readBody(_ request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count > 0 { data.append(buffer, count: count) } else { break }
        }
        return data
    }
}

@MainActor
@Suite(.serialized)
struct LocalSDRFDocumentAndAttachTests {
    private func makeTestContainer() throws -> ModelContainer {
        try CupcakeApp.makeCupcakeStore(inMemoryOnly: true)
    }

    private func makeTempStore(templates: [LocalSDRFBundledTemplate] = []) -> (LocalSDRFDocumentStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("local-sdrf-\(UUID().uuidString)", isDirectory: true)
        let store = LocalSDRFDocumentStore(directoryURL: dir, templates: templates)
        return (store, dir)
    }

    private func loadHEp3Fixture() throws -> String {
        let testBundle = Bundle(for: BundleFinder.self)
        if let url = testBundle.url(forResource: "PXD019185_PXD018883", withExtension: "sdrf.tsv")
            ?? testBundle.url(forResource: "PXD019185_PXD018883.sdrf", withExtension: "tsv") {
            return try String(contentsOf: url, encoding: .utf8)
        }
        let sourceDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let fixtureURL = sourceDir.appendingPathComponent("Fixtures/PXD019185_PXD018883.sdrf.tsv")
        return try String(contentsOf: fixtureURL, encoding: .utf8)
    }

    private func makeOutboxHarness(
        container: ModelContainer,
        store: LocalSDRFDocumentStore
    ) -> (outbox: OutboxService, metadataColumnSync: MetadataColumnSyncService) {
        let apiClient = APIClient(
            baseURL: URL(string: "https://example.test/api/v1")!,
            session: LocalSDRFStubURLProtocol.makeSession()
        )
        let token: @Sendable () -> String? = { "test-token" }
        let metadataColumnSync = MetadataColumnSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
        let metadataTableSync = MetadataTableSyncService(apiClient: apiClient, deviceToken: token)
        let outbox = OutboxService(
            modelContainer: container,
            protocolSync: ProtocolSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            sessionSync: SessionSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            stepReagentSync: StepReagentSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            stepAnnotationSync: StepAnnotationSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            sessionAnnotationSync: SessionAnnotationSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            inventorySync: InventorySyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            instrumentSync: InstrumentSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            projectSync: ProjectSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            instrumentJobSync: InstrumentJobSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            metadataColumnSync: metadataColumnSync,
            metadataTableSync: metadataTableSync,
            onAttachLocalSDRFEvent: { event in
                await LocalSDRFAttachCoordinator.handleEvent(
                    event,
                    store: store,
                    metadataColumnSync: metadataColumnSync,
                    modelContainer: container
                )
            }
        )
        return (outbox, metadataColumnSync)
    }

    @Test("HEp-3 real SDRF file parses and writes back with exact cell-by-cell round-trip fidelity")
    func hep3RealFileRoundTrip() throws {
        let original = try loadHEp3Fixture()
        let templates = LocalSDRFTemplateCatalog.loadBundledTemplates()
        let doc = LocalSDRFTSVCodec.parse(tsv: original, name: "PXD019185_PXD018883", templates: templates)

        #expect(doc.columns.count >= 25)
        #expect(doc.sampleCount >= 10)
        let duplicateModCols = doc.columns.filter { $0.name.lowercased() == "comment[modification parameters]" }
        #expect(duplicateModCols.count >= 2)

        let written = LocalSDRFTSVCodec.write(document: doc)
        let reparsed = LocalSDRFTSVCodec.parse(tsv: written, name: "PXD019185_PXD018883", templates: templates)

        #expect(reparsed.columns.count == doc.columns.count)
        #expect(reparsed.sampleCount == doc.sampleCount)
        for idx in 0..<doc.columns.count {
            let lhs = doc.columns[idx]
            let rhs = reparsed.columns[idx]
            #expect(lhs.name == rhs.name)
            #expect(lhs.resolvedValues(sampleCount: doc.sampleCount) == rhs.resolvedValues(sampleCount: reparsed.sampleCount))
        }
    }

    @Test("Quoted TSV fields, BOM, CRLF, and sentinels round-trip cleanly")
    func specialTsvRoundTrip() {
        let raw = "\u{FEFF}source name\tcharacteristics[organism]\tcomment[note]\tcharacteristics[age]\r\n" +
            "s1\tHomo sapiens\t\"line1\twith\ttab\"\tnot applicable\r\n" +
            "s2\tHomo sapiens\t\"quoted \"\"value\"\"\"\tnot applicable\r\n"
        let doc = LocalSDRFTSVCodec.parse(tsv: raw, name: "Quoted")
        #expect(doc.sampleCount == 2)
        #expect(doc.columns.count == 4)
        #expect(doc.columns[3].notApplicable == true)
        #expect(doc.columns[2].resolvedValues(sampleCount: 2)[1] == "line1\twith\ttab")
        #expect(doc.columns[2].resolvedValues(sampleCount: 2)[2] == "quoted \"value\"")

        let reparsed = LocalSDRFTSVCodec.parse(tsv: LocalSDRFTSVCodec.write(document: doc), name: "Quoted")
        #expect(reparsed.columns[2].resolvedValues(sampleCount: 2) == doc.columns[2].resolvedValues(sampleCount: 2))
        #expect(reparsed.columns[3].resolvedValues(sampleCount: 2) == [1: "not applicable", 2: "not applicable"])
    }

    @Test("Exporting with the app named turns the older comment[tool metadata] into comment[sdrf annotation tool]")
    func exportReplacesAnnotationTool() throws {
        let original = try loadHEp3Fixture()
        let doc = LocalSDRFTSVCodec.parse(tsv: original, name: "PXD019185_PXD018883")
        let tool = SDRFAnnotationTool.value(version: "1.4.0")

        let plain = LocalSDRFTSVCodec.parse(tsv: LocalSDRFTSVCodec.write(document: doc), name: "plain")
        let plainTool = try #require(plain.columns.first { $0.name.lowercased() == "comment[tool metadata]" })
        #expect(Set(plainTool.resolvedValues(sampleCount: plain.sampleCount).values) == ["lesSDRF v0.1.0"])

        let named = LocalSDRFTSVCodec.parse(tsv: LocalSDRFTSVCodec.write(document: doc, annotationTool: tool), name: "named")
        let toolColumns = named.columns.filter { $0.name.lowercased() == SDRFAnnotationTool.header }
        #expect(toolColumns.count == 1)
        #expect(Set(toolColumns[0].resolvedValues(sampleCount: named.sampleCount).values) == [tool])
        #expect(named.columns.count == doc.columns.count)
        #expect(!named.columns.contains { $0.name.lowercased() == "comment[tool metadata]" })
        #expect(tool.range(of: #"^[\w-]+ v[\d.]+[\w.-]*$"#, options: .regularExpression) != nil)
    }

    @Test("Without an annotation tool column, exporting adds one before the factor values")
    func exportAddsAnnotationToolBeforeFactorValues() {
        let raw = "source name\tcomment[data file]\tfactor value[disease]\ns1\ta.raw\tnormal\ns2\tb.raw\tcancer\n"
        let doc = LocalSDRFTSVCodec.parse(tsv: raw, name: "Factors")
        let written = LocalSDRFTSVCodec.write(document: doc, annotationTool: "cupcake-macos v1.0")
        #expect(written == "source name\tcomment[data file]\tcomment[sdrf annotation tool]\tfactor value[disease]\n" +
            "s1\ta.raw\tcupcake-macos v1.0\tnormal\ns2\tb.raw\tcupcake-macos v1.0\tcancer\n")
        #expect(SDRFAnnotationTool.value(version: "build 7").hasSuffix(" v0"))
        let both = [["source name", "comment[tool metadata]", "comment[sdrf annotation tool]"], ["s1", "lesSDRF v0.1.0", "manual curation"]]
        #expect(SDRFAnnotationTool.applied("cupcake-ios v1.0", to: both) == [["source name", "comment[sdrf annotation tool]"], ["s1", "cupcake-ios v1.0"]])
    }

    @Test("Bundled sdrf-pipelines templates load offline and validate through Phase 2 engine")
    func bundledTemplatesLoadAndValidate() async throws {
        let templates = LocalSDRFTemplateCatalog.loadBundledTemplates()
        #expect(templates.count >= 14)
        let msProteomics = try #require(templates.first(where: { $0.id == "ms-proteomics" }))
        #expect(msProteomics.columns.contains(where: { $0.name.lowercased() == "characteristics[organism]" && $0.mandatory }))

        let (store, dir) = makeTempStore(templates: templates)
        defer { try? FileManager.default.removeItem(at: dir) }

        var doc = try store.createFromTemplate(msProteomics, name: "Offline Experiment", sampleCount: 4)
        #expect(doc.sampleCount == 4)
        #expect(doc.requiredEmptyCellCount > 0)

        let sourceCol = try #require(doc.columns.first(where: { $0.name.lowercased() == "source name" }))
        #expect(sourceCol.resolvedValues(sampleCount: 4) == [1: "sample 1", 2: "sample 2", 3: "sample 3", 4: "sample 4"])

        let organismCol = try #require(doc.columns.first(where: { $0.name.lowercased() == "characteristics[organism]" }))
        let evalEmpty = MetadataEditorEngine.evaluateCell(
            value: "",
            mandatory: organismCol.mandatory,
            hidden: organismCol.hidden,
            canEdit: true,
            isPendingSync: false,
            hasSyncConflict: false,
            rules: organismCol.rules
        )
        #expect(evalEmpty.state == .emptyRequired)

        let session = MetadataSpreadsheetSession()
        let backend = LocalSDRFSpreadsheetBackend(
            getDocument: { doc },
            setDocument: { doc = $0 },
            visibleColumnIDs: { doc.columns.map(\.id) },
            store: store
        )
        let patch = MetadataColumnPatch(
            columnKey: organismCol.id,
            before: [MetadataSampleCellChange(sampleIndex: 1, value: "")],
            after: [MetadataSampleCellChange(sampleIndex: 1, value: "Homo sapiens")]
        )
        let ok = await session.applyPatches([patch], label: "Edit organism", recordUndo: true, backend: backend)
        #expect(ok == true)
        let afterEditValue = doc.columns.first(where: { $0.id == organismCol.id })?.resolvedValues(sampleCount: 4)[1]
        #expect(afterEditValue == "Homo sapiens")

        let undone = await session.undo(backend: backend)
        #expect(undone == true)
        let afterUndoValue = doc.columns.first(where: { $0.id == organismCol.id })?.resolvedValues(sampleCount: 4)[1]
        #expect(afterUndoValue == "")
    }

    @Test("Replace prompt check detects existing server table data or pending local SDRF")
    func replacePromptDetection() {
        let cleanJob = CachedInstrumentJob(jobName: "Clean Job", jobType: "analysis", status: "draft")
        #expect(LocalSDRFAttachCoordinator.jobHasExistingMetadataData(job: cleanJob, cachedColumns: [], pendingDocument: nil) == false)

        let pendingDoc = LocalSDRFDocument(name: "Pending", sampleCount: 2, columns: [])
        #expect(LocalSDRFAttachCoordinator.jobHasExistingMetadataData(job: cleanJob, cachedColumns: [], pendingDocument: pendingDoc) == true)

        let tableJob = CachedInstrumentJob(serverID: 10, jobName: "Server Job", jobType: "analysis", status: "draft", metadataTableServerID: 55)
        #expect(LocalSDRFAttachCoordinator.jobHasExistingMetadataData(job: tableJob, cachedColumns: [], pendingDocument: nil) == true)
    }

    @Test("Queued attach for offline-created job creates table, links job, imports TSV, and marks attached")
    func queuedAttachForOfflineCreatedJob() async throws {
        let container = try makeTestContainer()
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let (outbox, _) = makeOutboxHarness(container: container, store: store)

        let ctx = ModelContext(container)
        let job = CachedInstrumentJob(jobName: "Offline Proteomics Job", jobType: "analysis", status: "draft")
        ctx.insert(job)
        try ctx.save()
        try await outbox.enqueueCreateInstrumentJob(clientID: job.clientID)

        let doc = try store.createBlank(name: "Offline Table", sampleCount: 3)
        let attachedLocal = try await LocalSDRFAttachCoordinator.attach(
            document: doc,
            toJob: job,
            store: store,
            outboxSync: outbox
        )
        #expect(attachedLocal.attachmentState.isWaitingToAttach == true)
        #expect(store.pendingDocument(forJobClientID: job.clientID)?.id == doc.id)

        nonisolated(unsafe) var callSequence: [String] = []
        nonisolated(unsafe) var capturedImportMultipart = ""

        LocalSDRFStubURLProtocol.handler = { request in
            let url = request.url!
            let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let method = request.httpMethod ?? "GET"
            callSequence.append("\(method) /\(path)")

            func ok(_ json: String) -> (HTTPURLResponse, Data) {
                (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
            }

            if method == "POST" && path.hasSuffix("instrument-jobs") {
                return ok(#"{"id": 77, "job_name": "Offline Proteomics Job", "job_type": "analysis", "status": "draft", "metadata_table": null}"#)
            }
            if method == "GET" && path.hasSuffix("instrument-jobs/77") {
                return ok(#"{"id": 77, "job_name": "Offline Proteomics Job", "job_type": "analysis", "status": "draft", "metadata_table": null}"#)
            }
            if method == "POST" && path.hasSuffix("metadata-tables") {
                return ok(#"{"id": 88, "name": "Offline Table", "sample_count": 3, "version": "1.0.0", "is_published": false, "columns": [], "can_edit": true, "is_locked": false}"#)
            }
            if method == "PATCH" && path.hasSuffix("instrument-jobs/77") {
                return ok(#"{"id": 77, "job_name": "Offline Proteomics Job", "job_type": "analysis", "status": "draft", "metadata_table": 88, "metadata_table_name": "Offline Table"}"#)
            }
            if method == "POST" && path.hasSuffix("metadata-management/import_sdrf_file") {
                capturedImportMultipart = String(data: LocalSDRFStubURLProtocol.readBody(request), encoding: .utf8) ?? ""
                return ok(#"{"message": "ok", "created_columns": 2, "created_pools": 0, "sample_rows": 3}"#)
            }
            if method == "GET" && path.hasSuffix("metadata-tables/88") {
                return ok(#"{"id": 88, "name": "Offline Table", "sample_count": 3, "version": "1.0.0", "is_published": false, "can_edit": true, "is_locked": false, "columns": [{"id": 501, "name": "source name", "type": "special", "column_position": 0, "value": "sample 1", "not_applicable": false, "not_available": false, "mandatory": true, "hidden": false, "readonly": false, "staff_only": false, "modifiers": [{"samples": "2", "value": "sample 2"}, {"samples": "3", "value": "sample 3"}]}, {"id": 502, "name": "characteristics[organism]", "type": "characteristics", "column_position": 1, "value": "", "not_applicable": false, "not_available": false, "mandatory": true, "hidden": false, "readonly": false, "staff_only": false, "modifiers": []}]}"#)
            }
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        await outbox.replayPending()

        #expect(callSequence == [
            "POST /api/v1/instrument-jobs",
            "GET /api/v1/instrument-jobs/77",
            "POST /api/v1/metadata-tables",
            "PATCH /api/v1/instrument-jobs/77",
            "POST /api/v1/metadata-management/import_sdrf_file",
            "GET /api/v1/metadata-tables/88"
        ])
        #expect(capturedImportMultipart.contains("name=\"replace_existing\"\r\n\r\ntrue"))
        #expect(capturedImportMultipart.contains("name=\"override_sample_count\"\r\n\r\ntrue"))
        #expect(capturedImportMultipart.contains("name=\"async_processing\"\r\n\r\nfalse"))
        #expect(capturedImportMultipart.contains("name=\"metadata_table_id\"\r\n\r\n88"))

        let verifyCtx = ModelContext(container)
        let remaining = try verifyCtx.fetch(FetchDescriptor<OutboxEntry>())
        #expect(remaining.isEmpty)
        let savedJob = try #require(verifyCtx.fetch(FetchDescriptor<CachedInstrumentJob>()).first)
        #expect(savedJob.serverID == 77)
        #expect(savedJob.metadataTableServerID == 88)
        let finalDoc = try #require(store.document(id: doc.id))
        if case .attached(let jClientID, let jServerID, _, let tServerID) = finalDoc.attachmentState {
            #expect(jClientID == job.clientID)
            #expect(jServerID == 77)
            #expect(tServerID == 88)
        } else {
            Issue.record("Expected attached state, got \(finalDoc.attachmentState)")
        }
    }

    @Test("Retry after import timeout reuses persisted metadata table ID with replace_existing without duplicating")
    func retryAfterTimeoutReusesTableWithoutDuplicating() async throws {
        let container = try makeTestContainer()
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let (outbox, _) = makeOutboxHarness(container: container, store: store)

        let ctx = ModelContext(container)
        let job = CachedInstrumentJob(serverID: 91, jobName: "Timeout Job", jobType: "analysis", status: "draft")
        ctx.insert(job)
        try ctx.save()

        let doc = try store.createBlank(name: "Retryable SDRF", sampleCount: 2)
        _ = try await LocalSDRFAttachCoordinator.attach(document: doc, toJob: job, store: store, outboxSync: outbox)

        nonisolated(unsafe) var createTableCalls = 0
        nonisolated(unsafe) var importCalls = 0

        LocalSDRFStubURLProtocol.handler = { request in
            let url = request.url!
            let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let method = request.httpMethod ?? "GET"
            func ok(_ json: String) -> (HTTPURLResponse, Data) {
                (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
            }

            if method == "GET" && path.hasSuffix("instrument-jobs/91") {
                return ok(#"{"id": 91, "job_name": "Timeout Job", "job_type": "analysis", "status": "draft", "metadata_table": null}"#)
            }
            if method == "POST" && path.hasSuffix("metadata-tables") {
                createTableCalls += 1
                return ok(#"{"id": 199, "name": "Retryable SDRF", "sample_count": 2, "version": "1.0.0", "is_published": false, "columns": [], "can_edit": true, "is_locked": false}"#)
            }
            if method == "PATCH" && path.hasSuffix("instrument-jobs/91") {
                return ok(#"{"id": 91, "job_name": "Timeout Job", "job_type": "analysis", "status": "draft", "metadata_table": 199}"#)
            }
            if method == "POST" && path.hasSuffix("metadata-management/import_sdrf_file") {
                importCalls += 1
                if importCalls == 1 {
                    throw URLError(.timedOut)
                }
                return ok(#"{"message": "ok", "created_columns": 2, "created_pools": 0, "sample_rows": 2}"#)
            }
            if method == "GET" && path.hasSuffix("metadata-tables/199") {
                return ok(#"{"id": 199, "name": "Retryable SDRF", "sample_count": 2, "version": "1.0.0", "is_published": false, "can_edit": true, "is_locked": false, "columns": [{"id": 601, "name": "source name", "type": "special", "column_position": 0, "value": "sample 1", "not_applicable": false, "not_available": false, "mandatory": true, "hidden": false, "readonly": false, "staff_only": false, "modifiers": [{"samples": "2", "value": "sample 2"}]}]}"#)
            }
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        await outbox.replayPending()
        #expect(createTableCalls == 1)
        #expect(importCalls == 1)
        let pendingPayload = try await outbox.pendingAttachLocalSDRFPayload(forJobClientID: job.clientID)?.payload
        #expect(pendingPayload?.metadataTableServerID == 199)
        #expect(store.document(id: doc.id)?.attachmentState.isWaitingToAttach == true)

        await outbox.replayPending()
        #expect(createTableCalls == 1)
        #expect(importCalls == 2)
        let verifyCtx = ModelContext(container)
        let remaining = try verifyCtx.fetch(FetchDescriptor<OutboxEntry>())
        #expect(remaining.isEmpty)
        let table = try #require(verifyCtx.fetch(FetchDescriptor<CachedMetadataTable>()).first)
        #expect(table.serverID == 199)
        #expect(table.sampleCount == 2)
    }

    @Test("Editing pending table before upload sends latest version and edits during in-flight upload are preserved as Phase 0 bulk ops")
    func pendingTableEditsBeforeAndDuringUploadArePreserved() async throws {
        let container = try makeTestContainer()
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let (outbox, _) = makeOutboxHarness(container: container, store: store)

        let ctx = ModelContext(container)
        let job = CachedInstrumentJob(serverID: 44, jobName: "Edit Race Job", jobType: "analysis", status: "draft", metadataTableServerID: 440)
        ctx.insert(job)
        try ctx.save()

        var doc = try store.createBlank(name: "Race SDRF", sampleCount: 2)
        doc = try await LocalSDRFAttachCoordinator.attach(document: doc, toJob: job, store: store, outboxSync: outbox)

        doc.columns[1].value = "Homo sapiens"
        doc = try store.save(doc, bumpVersion: true, writeExternal: false)
        await LocalSDRFAttachCoordinator.syncPendingJobEdits(document: doc, store: store, outboxSync: outbox)

        let queuedBeforeUpload = try await outbox.pendingAttachLocalSDRFPayload(forJobClientID: job.clientID)?.payload
        #expect(queuedBeforeUpload?.tsvSnapshot.contains("Homo sapiens") == true)

        doc.columns[1].modifiers = [MetadataEditableModifier(samples: "2", value: "Mus musculus")]
        let postSnapshotDoc = try store.save(doc, bumpVersion: true, writeExternal: false)
        #expect(postSnapshotDoc.localVersion > (queuedBeforeUpload?.snapshotVersion ?? 0))

        nonisolated(unsafe) var uploadedBody = ""
        LocalSDRFStubURLProtocol.handler = { request in
            let url = request.url!
            let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let method = request.httpMethod ?? "GET"
            func ok(_ json: String) -> (HTTPURLResponse, Data) {
                (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
            }
            if method == "POST" && path.hasSuffix("metadata-management/import_sdrf_file") {
                uploadedBody = String(data: LocalSDRFStubURLProtocol.readBody(request), encoding: .utf8) ?? ""
                return ok(#"{"message": "ok", "created_columns": 2, "created_pools": 0, "sample_rows": 2}"#)
            }
            if method == "GET" && path.hasSuffix("metadata-tables/440") {
                return ok(#"{"id": 440, "name": "Race SDRF", "sample_count": 2, "version": "1.0.0", "is_published": false, "can_edit": true, "is_locked": false, "columns": [{"id": 701, "name": "source name", "type": "special", "column_position": 0, "value": "sample 1", "not_applicable": false, "not_available": false, "mandatory": true, "hidden": false, "readonly": false, "staff_only": false, "modifiers": [{"samples": "2", "value": "sample 2"}]}, {"id": 702, "name": "characteristics[organism]", "type": "characteristics", "column_position": 1, "value": "Homo sapiens", "not_applicable": false, "not_available": false, "mandatory": true, "hidden": false, "readonly": false, "staff_only": false, "modifiers": [], "updated_at": "2026-12-27T12:00:00Z"}]}"#)
            }
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        await outbox.replayPending()

        #expect(uploadedBody.contains("Homo sapiens"))
        let verifyCtx = ModelContext(container)
        let remaining = try verifyCtx.fetch(FetchDescriptor<OutboxEntry>())
        #expect(remaining.count == 1)
        #expect(remaining[0].operationType == OutboxOperationType.bulkUpdateMetadataColumnValues.rawValue)
        let bulkPayload = try JSONDecoder().decode(BulkUpdateMetadataColumnValuesPayload.self, from: remaining[0].payloadJSON)
        #expect(bulkPayload.columnServerID == 702)
        #expect(bulkPayload.updates == [BulkSampleValueUpdate(sampleIndex: 2, value: "Mus musculus")])
    }

    @Test("400 rejected file, 403 forbidden, and 404 deleted job move to Sync Issues and revert file to detached")
    func failurePathsMoveToSyncIssuesAndDetachLocalFile() async throws {
        for statusCode in [400, 403, 404] {
            let container = try makeTestContainer()
            let (store, dir) = makeTempStore()
            defer { try? FileManager.default.removeItem(at: dir) }

            let (outbox, _) = makeOutboxHarness(container: container, store: store)

            let ctx = ModelContext(container)
            let job = CachedInstrumentJob(serverID: 55, jobName: "Fail Job \(statusCode)", jobType: "analysis", status: "draft", metadataTableServerID: 550)
            ctx.insert(job)
            try ctx.save()

            let doc = try store.createBlank(name: "Fail SDRF \(statusCode)", sampleCount: 2)
            _ = try await LocalSDRFAttachCoordinator.attach(document: doc, toJob: job, store: store, outboxSync: outbox)

            LocalSDRFStubURLProtocol.handler = { request in
                let url = request.url!
                let body = #"{"error": "Simulated HTTP \#(statusCode)"}"#
                return (HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }

            await outbox.replayPending()

            let verifyCtx = ModelContext(container)
            let entries = try verifyCtx.fetch(FetchDescriptor<OutboxEntry>())
            #expect(entries.count == 1)
            #expect(entries[0].status == "rejected")
            #expect(store.document(id: doc.id)?.attachmentState == .detached)

            try await outbox.retry(entryID: entries[0].id)
            #expect(store.document(id: doc.id)?.attachmentState.isWaitingToAttach == true)

            try await outbox.discard(entryID: entries[0].id)
            #expect(store.document(id: doc.id)?.attachmentState == .detached)
            let afterDiscard = try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>())
            #expect(afterDiscard.isEmpty)
        }
    }

    nonisolated private static func tableJSON(id: Int64, columns: String = "[]") -> String {
        #"{"id": \#(id), "name": "Table", "sample_count": 2, "version": "1.0.0", "is_published": false, "can_edit": true, "is_locked": false, "columns": \#(columns)}"#
    }

    nonisolated private static func ok(_ url: URL, _ json: String) -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
    }

    @Test("A retried import after the file changed uses a new idempotency key and sends the new version")
    func retriedImportAfterEditUsesNewIdempotencyKey() async throws {
        let container = try makeTestContainer()
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (outbox, _) = makeOutboxHarness(container: container, store: store)

        let ctx = ModelContext(container)
        let job = CachedInstrumentJob(serverID: 30, jobName: "Key Job", jobType: "analysis", status: "draft", metadataTableServerID: 300)
        ctx.insert(job)
        try ctx.save()

        var doc = try store.createBlank(name: "Key SDRF", sampleCount: 2)
        doc = try await LocalSDRFAttachCoordinator.attach(document: doc, toJob: job, store: store, outboxSync: outbox)

        nonisolated(unsafe) var importKeys: [String] = []
        nonisolated(unsafe) var importBodies: [String] = []
        LocalSDRFStubURLProtocol.handler = { request in
            let url = request.url!
            let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let method = request.httpMethod ?? "GET"
            if method == "POST" && path.hasSuffix("metadata-management/import_sdrf_file") {
                importKeys.append(request.value(forHTTPHeaderField: "Idempotency-Key") ?? "")
                importBodies.append(String(data: LocalSDRFStubURLProtocol.readBody(request), encoding: .utf8) ?? "")
                if importKeys.count == 1 {
                    throw URLError(.timedOut)
                }
                return Self.ok(url, #"{"message": "ok"}"#)
            }
            if method == "GET" && path.hasSuffix("metadata-tables/300") {
                return Self.ok(url, Self.tableJSON(id: 300))
            }
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        await outbox.replayPending()
        #expect(importKeys.count == 1)
        #expect(store.document(id: doc.id)?.attachmentState.isWaitingToAttach == true)

        doc.columns[1].value = "Homo sapiens"
        doc = try store.save(doc, bumpVersion: true, writeExternal: false)
        await LocalSDRFAttachCoordinator.syncPendingJobEdits(document: doc, store: store, outboxSync: outbox)

        await outbox.replayPending()
        #expect(importKeys.count == 2)
        #expect(importKeys[0] != importKeys[1])
        #expect(importKeys.allSatisfy { $0.range(of: #"^[a-z0-9._:-]{8,128}$"#, options: .regularExpression) != nil })
        #expect(!importBodies[0].contains("Homo sapiens"))
        #expect(importBodies[1].contains("Homo sapiens"))
        if case .attached = store.document(id: doc.id)?.attachmentState {} else {
            Issue.record("Document should be attached after the second upload")
        }
    }

    @Test("A column added while the upload runs triggers a second full upload instead of being dropped")
    func structuralEditDuringUploadReuploadsCurrentFile() async throws {
        let container = try makeTestContainer()
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (outbox, _) = makeOutboxHarness(container: container, store: store)

        let ctx = ModelContext(container)
        let job = CachedInstrumentJob(serverID: 31, jobName: "Structure Job", jobType: "analysis", status: "draft", metadataTableServerID: 310)
        ctx.insert(job)
        try ctx.save()

        var doc = try store.createBlank(name: "Structure SDRF", sampleCount: 2)
        doc = try await LocalSDRFAttachCoordinator.attach(document: doc, toJob: job, store: store, outboxSync: outbox)

        var extra = doc.columns[1]
        extra.id = UUID().uuidString
        extra.name = "characteristics[disease]"
        extra.displayName = "disease"
        extra.value = "normal"
        extra.columnPosition = doc.columns.count
        doc.columns.append(extra)
        doc = try store.save(doc, bumpVersion: true, writeExternal: false)

        nonisolated(unsafe) var importKeys: [String] = []
        nonisolated(unsafe) var importBodies: [String] = []
        LocalSDRFStubURLProtocol.handler = { request in
            let url = request.url!
            let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let method = request.httpMethod ?? "GET"
            if method == "POST" && path.hasSuffix("metadata-management/import_sdrf_file") {
                importKeys.append(request.value(forHTTPHeaderField: "Idempotency-Key") ?? "")
                importBodies.append(String(data: LocalSDRFStubURLProtocol.readBody(request), encoding: .utf8) ?? "")
                return Self.ok(url, #"{"message": "ok"}"#)
            }
            if method == "GET" && path.hasSuffix("metadata-tables/310") {
                return Self.ok(url, Self.tableJSON(id: 310))
            }
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        await outbox.replayPending()

        #expect(importBodies.count == 2)
        #expect(!importBodies[0].contains("characteristics[disease]"))
        #expect(importBodies[1].contains("characteristics[disease]"))
        #expect(importKeys[0] != importKeys[1])
        let remaining = try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>())
        #expect(remaining.isEmpty)
        if case .attached = store.document(id: doc.id)?.attachmentState {} else {
            Issue.record("Document should be attached after the follow-up upload")
        }
    }

    @Test("A table that only exists on the server is never replaced without asking; Retry replaces it")
    func serverOnlyTableWithDataGoesToSyncIssues() async throws {
        let container = try makeTestContainer()
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (outbox, _) = makeOutboxHarness(container: container, store: store)

        let ctx = ModelContext(container)
        let job = CachedInstrumentJob(serverID: 32, jobName: "Server Table Job", jobType: "analysis", status: "draft")
        ctx.insert(job)
        try ctx.save()

        let doc = try store.createBlank(name: "Server Table SDRF", sampleCount: 2)
        _ = try await LocalSDRFAttachCoordinator.attach(document: doc, toJob: job, store: store, outboxSync: outbox)

        nonisolated(unsafe) var importTableIDs: [String] = []
        let serverColumns = #"[{"id": 901, "name": "source name", "type": "special", "column_position": 0, "value": "existing", "not_applicable": false, "not_available": false, "mandatory": true, "hidden": false, "readonly": false, "staff_only": false, "modifiers": []}]"#
        LocalSDRFStubURLProtocol.handler = { request in
            let url = request.url!
            let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let method = request.httpMethod ?? "GET"
            if method == "GET" && path.hasSuffix("instrument-jobs/32") {
                return Self.ok(url, #"{"id": 32, "job_name": "Server Table Job", "job_type": "analysis", "status": "draft", "metadata_table": 320}"#)
            }
            if method == "GET" && path.hasSuffix("metadata-tables/320") {
                return Self.ok(url, Self.tableJSON(id: 320, columns: serverColumns))
            }
            if method == "POST" && path.hasSuffix("metadata-management/import_sdrf_file") {
                let body = String(data: LocalSDRFStubURLProtocol.readBody(request), encoding: .utf8) ?? ""
                importTableIDs.append(body.contains("320") ? "320" : "other")
                return Self.ok(url, #"{"message": "ok"}"#)
            }
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        await outbox.replayPending()

        #expect(importTableIDs.isEmpty)
        let entries = try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>())
        #expect(entries.count == 1)
        #expect(entries[0].status == "rejected")
        #expect(store.document(id: doc.id)?.attachmentState == .detached)
        let rejectedPayload = try JSONDecoder().decode(AttachLocalSDRFToJobPayload.self, from: entries[0].payloadJSON)
        #expect(rejectedPayload.metadataTableServerID == 320)

        try await outbox.retry(entryID: entries[0].id)
        await outbox.replayPending()

        #expect(importTableIDs == ["320"])
        #expect(try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>()).isEmpty)
        if case .attached = store.document(id: doc.id)?.attachmentState {} else {
            Issue.record("Document should be attached after Retry replaced the server table")
        }
    }

    @Test("A server error keeps the attach queued and the file waiting instead of detaching it")
    func serverErrorKeepsAttachWaiting() async throws {
        let container = try makeTestContainer()
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (outbox, _) = makeOutboxHarness(container: container, store: store)

        let ctx = ModelContext(container)
        let job = CachedInstrumentJob(serverID: 33, jobName: "Busy Job", jobType: "analysis", status: "draft", metadataTableServerID: 330)
        ctx.insert(job)
        try ctx.save()

        let doc = try store.createBlank(name: "Busy SDRF", sampleCount: 2)
        _ = try await LocalSDRFAttachCoordinator.attach(document: doc, toJob: job, store: store, outboxSync: outbox)

        LocalSDRFStubURLProtocol.handler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!, Data(#"{"detail": "busy"}"#.utf8))
        }

        await outbox.replayPending()

        let entries = try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>())
        #expect(entries.count == 1)
        #expect(entries[0].status == "pending")
        #expect(store.document(id: doc.id)?.attachmentState.isWaitingToAttach == true)
        #expect(try await outbox.pendingAttachLocalSDRFPayload(forJobClientID: job.clientID) != nil)
    }

    @Test("Attaching a second file to the same job releases the first, and moving a file to another job drops its old upload")
    func reattachingReleasesStrandedFiles() async throws {
        let container = try makeTestContainer()
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (outbox, _) = makeOutboxHarness(container: container, store: store)

        let ctx = ModelContext(container)
        let jobOne = CachedInstrumentJob(serverID: 34, jobName: "Job One", jobType: "analysis", status: "draft", metadataTableServerID: 340)
        let jobTwo = CachedInstrumentJob(serverID: 35, jobName: "Job Two", jobType: "analysis", status: "draft", metadataTableServerID: 350)
        ctx.insert(jobOne)
        ctx.insert(jobTwo)
        try ctx.save()

        let first = try store.createBlank(name: "First SDRF", sampleCount: 2)
        let second = try store.createBlank(name: "Second SDRF", sampleCount: 2)
        _ = try await LocalSDRFAttachCoordinator.attach(document: first, toJob: jobOne, store: store, outboxSync: outbox)
        _ = try await LocalSDRFAttachCoordinator.attach(document: second, toJob: jobOne, store: store, outboxSync: outbox)

        #expect(store.document(id: first.id)?.attachmentState == .detached)
        #expect(store.document(id: second.id)?.attachmentState.isWaitingToAttach == true)
        var entries = try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>())
        #expect(entries.count == 1)
        let queued = try JSONDecoder().decode(AttachLocalSDRFToJobPayload.self, from: entries[0].payloadJSON)
        #expect(queued.documentID == second.id.uuidString)

        let waitingSecond = try #require(store.document(id: second.id))
        _ = try await LocalSDRFAttachCoordinator.attach(document: waitingSecond, toJob: jobTwo, store: store, outboxSync: outbox)

        entries = try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>())
        #expect(entries.count == 1)
        let moved = try JSONDecoder().decode(AttachLocalSDRFToJobPayload.self, from: entries[0].payloadJSON)
        #expect(moved.jobClientID == jobTwo.clientID)
        #expect(store.document(id: second.id)?.attachmentState.isWaitingToAttach == true)
    }

    @Test("Deleting a file that is waiting to attach also drops its queued upload")
    func deletingWaitingFileDropsQueuedUpload() async throws {
        let container = try makeTestContainer()
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (outbox, _) = makeOutboxHarness(container: container, store: store)

        let ctx = ModelContext(container)
        let job = CachedInstrumentJob(serverID: 36, jobName: "Delete Job", jobType: "analysis", status: "draft", metadataTableServerID: 360)
        ctx.insert(job)
        try ctx.save()

        let doc = try store.createBlank(name: "Delete SDRF", sampleCount: 2)
        _ = try await LocalSDRFAttachCoordinator.attach(document: doc, toJob: job, store: store, outboxSync: outbox)
        #expect(try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>()).count == 1)

        await LocalSDRFAttachCoordinator.deleteDocument(id: doc.id, store: store, outboxSync: outbox)

        #expect(try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>()).isEmpty)
        #expect(store.document(id: doc.id) == nil)
    }

    @Test("Edits made during upload match submitter columns by occurrence and skip staff columns")
    func postUploadEditsMatchSubmitterColumnsByOccurrence() throws {
        let header = "source name\tcomment[instrument]\tcomment[modification parameters]\tcomment[modification parameters]"
        let uploaded = "\(header)\nS1\ta\tm1\tm2\nS2\ta\tm1\tm2\n"
        let current = LocalSDRFTSVCodec.parse(tsv: "\(header)\nS1\ta\tm1\tchanged\nS2\ta\tm1\tm2\n", name: "Doc")
        let diffs = LocalSDRFTSVCodec.diffChanges(uploadedTSV: uploaded, currentDocument: current)
        #expect(diffs.count == 1)
        #expect(diffs.first?.occurrence == 2)

        func column(_ id: Int, _ name: String, _ position: Int, staffOnly: Bool) -> String {
            #"{"id": \#(id), "name": "\#(name)", "type": "comment", "column_position": \#(position), "not_applicable": false, "not_available": false, "mandatory": false, "hidden": false, "readonly": false, "staff_only": \#(staffOnly), "modifiers": []}"#
        }
        let json = Self.tableJSON(id: 1, columns: "[" + [
            column(1, "source name", 0, staffOnly: false),
            column(2, "comment[modification parameters]", 1, staffOnly: true),
            column(3, "comment[modification parameters]", 2, staffOnly: false),
            column(4, "comment[modification parameters]", 3, staffOnly: false),
            column(5, "comment[instrument]", 4, staffOnly: true)
        ].joined(separator: ",") + "]")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let serverColumns = try decoder.decode(MetadataTableDTO.self, from: Data(json.utf8)).columns ?? []

        #expect(LocalSDRFTSVCodec.submitterColumn(for: try #require(diffs.first), in: serverColumns)?.id == 4)
        let staffDiff = LocalSDRFColumnDiff(columnIndex: 1, columnName: "comment[instrument]", changes: [])
        #expect(LocalSDRFTSVCodec.submitterColumn(for: staffDiff, in: serverColumns) == nil)
    }

    @Test("Replace prompt names filled columns that are staff-only on the job")
    func replacePromptNamesSkippedStaffColumns() {
        let doc = LocalSDRFTSVCodec.parse(
            tsv: "source name\tcomment[instrument]\tcomment[operator]\nS1\tOrbitrap\t\nS2\tOrbitrap\t\n",
            name: "Doc"
        )
        let job = CachedInstrumentJob(serverID: 70, jobName: "Staff Job", jobType: "analysis", status: "submitted", metadataTableServerID: 700)
        let instrument = CachedMetadataColumn(serverID: 1, metadataTableServerID: 700, name: "comment[instrument]", type: "comment", columnPosition: 0)
        instrument.staffOnly = true
        let operatorColumn = CachedMetadataColumn(serverID: 2, metadataTableServerID: 700, name: "comment[operator]", type: "comment", columnPosition: 1)
        operatorColumn.staffOnly = true

        let skipped = LocalSDRFAttachCoordinator.skippedStaffColumnNames(document: doc, job: job, cachedColumns: [instrument, operatorColumn])

        #expect(skipped == ["comment[instrument]"])
        let message = LocalSDRFAttachCoordinator.replacePromptMessage(jobName: "Staff Job", fileName: "Doc.sdrf.tsv", skippedStaffColumns: skipped)
        #expect(message.contains("Staff-only columns and their values are kept."))
        #expect(message.contains("Values in comment[instrument] will not be uploaded"))
    }
    @Test("Template hints keep words starting with v and drop only version numbers")
    func templateHintKeepsVertebrates() {
        let templates = LocalSDRFTemplateCatalog.loadBundledTemplates()
        #expect(LocalSDRFTemplateCatalog.matchingTemplate(forSchemaHint: "ms-proteomics,vertebrates", in: templates)?.id == "ms-proteomics-vertebrates")
        #expect(LocalSDRFTemplateCatalog.matchingTemplate(forSchemaHint: "ms-proteomics,invertebrates", in: templates)?.id == "ms-proteomics-invertebrates")
        #expect(LocalSDRFTemplateCatalog.matchingTemplate(forSchemaHint: "ms-proteomics v1.1.0 human", in: templates)?.id == "ms-proteomics-human")
        #expect(LocalSDRFTemplateCatalog.matchingTemplate(forSchemaHint: "ms-proteomics 1.0", in: templates)?.id == "ms-proteomics")
    }

    @Test("Saving writes back to the opened file, and a deleted file is reported and not recreated until export")
    func externalWriteFailureIsReported() throws {
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let outsideDir = FileManager.default.temporaryDirectory.appendingPathComponent("local-sdrf-outside-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outsideDir) }
        let original = outsideDir.appendingPathComponent("experiment.sdrf.tsv")
        try "source name\tcharacteristics[organism]\nsample 1\thomo sapiens\n".write(to: original, atomically: true, encoding: .utf8)

        var doc = try store.importFromURL(original)
        doc.name = "Renamed"
        doc.columns[1].value = "mus musculus"
        doc = try store.save(doc)
        #expect(!store.externalWriteFailures.contains(doc.id))
        #expect(try String(contentsOf: original, encoding: .utf8).contains("mus musculus"))

        try FileManager.default.removeItem(at: original)
        doc.columns[1].value = "rattus norvegicus"
        doc = try store.save(doc)
        #expect(store.externalWriteFailures.contains(doc.id))
        #expect(!FileManager.default.fileExists(atPath: original.path))

        let exported = outsideDir.appendingPathComponent("exported.sdrf.tsv")
        try store.exportTSV(documentID: doc.id, to: exported, annotationTool: nil)
        #expect(!store.externalWriteFailures.contains(doc.id))
        doc = try #require(store.document(id: doc.id))
        doc.columns[1].value = "danio rerio"
        doc = try store.save(doc)
        #expect(!store.externalWriteFailures.contains(doc.id))
        #expect(try String(contentsOf: exported, encoding: .utf8).contains("danio rerio"))
    }

    @Test("Adding samples numbers new source and assay names and copies other defaults")
    func addedSamplesAreNumbered() throws {
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let tsv = "source name\tcharacteristics[organism]\tassay name\nsample 1\thomo sapiens\trun 1\nsample 4\thomo sapiens\trun 2\nsample 3\thomo sapiens\trun 3\n"
        let doc = try store.importFromTSV(tsv, name: "Grow")
        let grown = doc.resizingSamples(to: 5)
        let source = try #require(grown.columns.first { $0.name == "source name" })
        let organism = try #require(grown.columns.first { $0.name == "characteristics[organism]" })
        let assay = try #require(grown.columns.first { $0.name == "assay name" })
        #expect(source.resolvedValues(sampleCount: 5) == [1: "sample 1", 2: "sample 4", 3: "sample 3", 4: "sample 5", 5: "sample 6"])
        #expect(assay.resolvedValues(sampleCount: 5) == [1: "run 1", 2: "run 2", 3: "run 3", 4: "run 4", 5: "run 5"])
        #expect(organism.resolvedValues(sampleCount: 5)[5] == "homo sapiens")
        #expect(doc.resizingSamples(to: 2).sampleCount == 2)
        #expect(doc.resizingSamples(to: 2).columns == doc.columns)
    }

    @Test("Saved files with a doubled ChEBI prefix are repaired when the store loads")
    func doubledChEBIPrefixIsRepairedOnLoad() throws {
        let (store, dir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let tsv = "source name\tcharacteristics[compound]\nsample 1\tNT=water;AC=chebi:CHEBI:15377\nsample 2\tNT=water;AC=chebi:CHEBI:15377\nsample 3\tNT=urea;AC=chebi:CHEBI:16199\n"
        let doc = try store.importFromTSV(tsv, name: "Compounds")

        let reloaded = LocalSDRFDocumentStore(directoryURL: dir, templates: [])
        reloaded.reload()
        let repaired = try #require(reloaded.document(id: doc.id))
        let compound = try #require(repaired.columns.first { $0.name == "characteristics[compound]" })
        #expect(compound.resolvedValues(sampleCount: 3) == [1: "NT=water;AC=CHEBI:15377", 2: "NT=water;AC=CHEBI:15377", 3: "NT=urea;AC=CHEBI:16199"])
        #expect(try !String(contentsOf: reloaded.tsvURL(for: doc.id), encoding: .utf8).contains("chebi:CHEBI:"))
    }
}

private final class BundleFinder {}
