import Foundation
import SwiftData
import Testing

@testable import CupcakeModels
@testable import CupcakeNetworking
@testable import CupcakeSync

extension SyncServiceTests {
    private func makeBulkMetadataContainer() throws -> ModelContainer {
        let schema = Schema([
            CachedRecordAuthor.self,
            CachedProtocol.self,
            CachedProtocolSection.self,
            CachedProtocolStep.self,
            CachedSession.self,
            CachedStepAnnotation.self,
            CachedSessionAnnotation.self,
            CachedStorageObject.self,
            CachedReagent.self,
            CachedStepReagent.self,
            CachedStoredReagent.self,
            CachedReagentAction.self,
            CachedInstrument.self,
            CachedInstrumentUsage.self,
            CachedProject.self,
            CachedInstrumentJob.self,
            CachedMetadataTable.self,
            CachedMetadataColumn.self,
            CachedTimeKeeper.self,
            CachedFavouriteMetadataOption.self,
            CachedSessionAnnotationMetadataLink.self,
            OutboxEntry.self,
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    private func makeBulkMetadataOutbox(container: ModelContainer, apiClient: APIClient) -> (
        outbox: OutboxService,
        metadataColumnSync: MetadataColumnSyncService
    ) {
        let token: @Sendable () -> String? = { "test-token" }
        let metadataColumnSync = MetadataColumnSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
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
            metadataColumnSync: metadataColumnSync
        )
        return (outbox, metadataColumnSync)
    }

    @Test("Offline edits to one column merge into one bulkUpdateMetadataColumnValues entry with latest value per sample")
    func mergesOfflineSampleEditsIntoOneBulkOperation() async throws {
        let container = try makeBulkMetadataContainer()
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1")!, session: StubURLProtocol.makeSession())
        let (outbox, metadataSync) = makeBulkMetadataOutbox(container: container, apiClient: apiClient)

        let ctx = ModelContext(container)
        ctx.insert(CachedMetadataColumn(
            serverID: 401,
            metadataTableServerID: 400,
            name: "characteristics[organism]",
            type: "characteristics",
            columnPosition: 0,
            value: "Homo sapiens",
            updatedAt: "2026-12-26T10:00:00.000000Z"
        ))
        try ctx.save()

        let fill48 = (1...48).map { BulkSampleValueUpdate(sampleIndex: $0, value: "Homo sapiens") }
        try await metadataSync.applyLocalBulkSampleValueUpdates(columnServerID: 401, updates: fill48)
        try await outbox.enqueueBulkUpdateMetadataColumnValues(
            columnServerID: 401,
            tableServerID: 400,
            updates: fill48,
            expectedUpdatedAt: "2026-12-26T10:00:00.000000Z"
        )

        try await metadataSync.applyLocalValueUpdate(
            columnServerID: 401,
            value: "Mus musculus",
            sampleIndices: [5, 12],
            valueType: .sampleSpecific
        )
        try await outbox.enqueueUpdateMetadataColumnValue(
            columnServerID: 401,
            tableServerID: 400,
            value: "Mus musculus",
            sampleIndices: [5, 12],
            valueType: .sampleSpecific,
            expectedUpdatedAt: "2026-12-26T10:05:00.000000Z"
        )

        try await metadataSync.applyLocalBulkSampleValueUpdates(
            columnServerID: 401,
            updates: [BulkSampleValueUpdate(sampleIndex: 12, value: "Rattus norvegicus")]
        )
        try await outbox.enqueueBulkUpdateMetadataColumnValues(
            columnServerID: 401,
            tableServerID: 400,
            updates: [BulkSampleValueUpdate(sampleIndex: 12, value: "Rattus norvegicus")],
            expectedUpdatedAt: "2026-12-26T10:06:00.000000Z"
        )

        let verifyCtx = ModelContext(container)
        let entries = try verifyCtx.fetch(FetchDescriptor<OutboxEntry>())
        #expect(entries.count == 1)
        #expect(entries[0].operationType == "bulkUpdateMetadataColumnValues")

        let payload = try JSONDecoder().decode(BulkUpdateMetadataColumnValuesPayload.self, from: entries[0].payloadJSON)
        #expect(payload.columnServerID == 401)
        #expect(payload.tableServerID == 400)
        #expect(payload.expectedUpdatedAt == "2026-12-26T10:00:00.000000Z")
        #expect(payload.updates.count == 48)
        #expect(payload.updates.first(where: { $0.sampleIndex == 1 })?.value == "Homo sapiens")
        #expect(payload.updates.first(where: { $0.sampleIndex == 5 })?.value == "Mus musculus")
        #expect(payload.updates.first(where: { $0.sampleIndex == 12 })?.value == "Rattus norvegicus")

        let cached = try #require(verifyCtx.fetch(FetchDescriptor<CachedMetadataColumn>()).first)
        #expect(cached.modifiers.contains(MetadataColumnModifier(samples: "5", value: "Mus musculus")))
        #expect(cached.modifiers.contains(MetadataColumnModifier(samples: "12", value: "Rattus norvegicus")))
        #expect(cached.modifiers.contains(MetadataColumnModifier(samples: "1-4,6-11,13-48", value: "Homo sapiens")))
    }

    @Test("Replaying bulkUpdateMetadataColumnValues posts expected_updated_at and updates cached column")
    func sendingBulkUpdateSendsExpectedUpdatedAtAndUpdatesCache() async throws {
        nonisolated(unsafe) var capturedPath: String?
        nonisolated(unsafe) var capturedBody: [String: Any]?
        StubURLProtocol.handler = { request in
            capturedPath = request.url?.path
            let data = Self.readRequestBody(request)
            capturedBody = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let responseJSON = Data("""
            {
                "message": "Bulk update completed",
                "updated_count": 2,
                "failed_count": 0,
                "column": {
                    "id": 401,
                    "name": "characteristics[organism]",
                    "display_name": "Organism",
                    "type": "characteristics",
                    "column_position": 0,
                    "value": "Homo sapiens",
                    "not_applicable": false,
                    "not_available": false,
                    "mandatory": true,
                    "hidden": false,
                    "readonly": false,
                    "ontology_type": null,
                    "staff_only": false,
                    "modifiers": [{"samples": "1-2", "value": "Mus musculus"}],
                    "updated_at": "2026-12-26T11:00:00.000000Z"
                }
            }
            """.utf8)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, responseJSON)
        }

        let container = try makeBulkMetadataContainer()
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1")!, session: StubURLProtocol.makeSession())
        let (outbox, _) = makeBulkMetadataOutbox(container: container, apiClient: apiClient)

        let ctx = ModelContext(container)
        ctx.insert(CachedMetadataColumn(
            serverID: 401,
            metadataTableServerID: 400,
            name: "characteristics[organism]",
            type: "characteristics",
            columnPosition: 0,
            value: "Homo sapiens",
            updatedAt: "2026-12-26T10:00:00.000000Z"
        ))
        try ctx.save()

        try await outbox.enqueueBulkUpdateMetadataColumnValues(
            columnServerID: 401,
            tableServerID: 400,
            updates: [
                BulkSampleValueUpdate(sampleIndex: 1, value: "Mus musculus"),
                BulkSampleValueUpdate(sampleIndex: 2, value: "Mus musculus"),
            ],
            expectedUpdatedAt: "2026-12-26T10:00:00.000000Z"
        )

        await outbox.replayPending()

        #expect(capturedPath?.hasSuffix("/metadata-columns/401/bulk_update_sample_values") == true || capturedPath?.hasSuffix("/metadata-columns/401/bulk_update_sample_values/") == true)
        #expect(capturedBody?["expected_updated_at"] as? String == "2026-12-26T10:00:00.000000Z")
        let sentUpdates = capturedBody?["updates"] as? [[String: Any]]
        #expect(sentUpdates?.count == 2)

        let verifyCtx = ModelContext(container)
        #expect(try verifyCtx.fetch(FetchDescriptor<OutboxEntry>()).isEmpty)
        let column = try #require(verifyCtx.fetch(FetchDescriptor<CachedMetadataColumn>()).first)
        #expect(column.updatedAt == "2026-12-26T11:00:00.000000Z")
        #expect(column.modifiers == [MetadataColumnModifier(samples: "1-2", value: "Mus musculus")])
    }

    @Test("409 conflict marks entry as conflict and Keep Mine resends without expected_updated_at")
    func conflictMarksEntryAndKeepMineResendsWithoutVersionCheck() async throws {
        nonisolated(unsafe) var requestCount = 0
        nonisolated(unsafe) var secondBody: [String: Any]?
        StubURLProtocol.handler = { request in
            requestCount += 1
            let body = (try? JSONSerialization.jsonObject(with: Self.readRequestBody(request))) as? [String: Any]
            if requestCount == 1 {
                let err = Data("""
                {"error": "This metadata column was updated on the server since your last sync.", "code": "metadata_column_conflict"}
                """.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 409, httpVersion: nil, headerFields: nil)!, err)
            }
            secondBody = body
            let ok = Data("""
            {
                "message": "Bulk update completed",
                "updated_count": 1,
                "failed_count": 0,
                "column": {
                    "id": 401,
                    "name": "characteristics[organism]",
                    "type": "characteristics",
                    "column_position": 0,
                    "value": "Homo sapiens",
                    "not_applicable": false,
                    "not_available": false,
                    "mandatory": false,
                    "hidden": false,
                    "readonly": false,
                    "staff_only": false,
                    "modifiers": [{"samples": "1", "value": "Local Choice"}],
                    "updated_at": "2026-12-26T12:00:00.000000Z"
                }
            }
            """.utf8)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, ok)
        }

        let container = try makeBulkMetadataContainer()
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1")!, session: StubURLProtocol.makeSession())
        let (outbox, _) = makeBulkMetadataOutbox(container: container, apiClient: apiClient)

        let ctx = ModelContext(container)
        ctx.insert(CachedMetadataColumn(
            serverID: 401,
            metadataTableServerID: 400,
            name: "characteristics[organism]",
            type: "characteristics",
            columnPosition: 0,
            value: "Homo sapiens",
            updatedAt: "2026-12-26T10:00:00.000000Z"
        ))
        try ctx.save()

        try await outbox.enqueueBulkUpdateMetadataColumnValues(
            columnServerID: 401,
            tableServerID: 400,
            updates: [BulkSampleValueUpdate(sampleIndex: 1, value: "Local Choice")],
            expectedUpdatedAt: "2026-12-26T10:00:00.000000Z"
        )

        await outbox.replayPending()
        #expect(requestCount == 1)

        await outbox.replayPending()
        #expect(requestCount == 1)

        let conflictCtx = ModelContext(container)
        let conflicted = try #require(conflictCtx.fetch(FetchDescriptor<OutboxEntry>()).first)
        #expect(conflicted.status == OutboxEntryStatus.conflict.rawValue)

        try await outbox.keepLocalMetadataConflict(entryID: conflicted.id)
        await outbox.replayPending()

        #expect(requestCount == 2)
        #expect(secondBody?["expected_updated_at"] == nil)
        let finalCtx = ModelContext(container)
        #expect(try finalCtx.fetch(FetchDescriptor<OutboxEntry>()).isEmpty)
        let column = try #require(finalCtx.fetch(FetchDescriptor<CachedMetadataColumn>()).first)
        #expect(column.updatedAt == "2026-12-26T12:00:00.000000Z")
    }

    @Test("409 conflict Use Server refetches metadata table and drops local edit")
    func conflictUseServerRefetchesTableAndDropsLocalEdit() async throws {
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            if path.hasSuffix("/bulk_update_sample_values") || path.hasSuffix("/bulk_update_sample_values/") {
                let err = Data("""
                {"error": "Conflict", "code": "metadata_column_conflict"}
                """.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 409, httpVersion: nil, headerFields: nil)!, err)
            }
            if path.hasSuffix("/metadata-tables/400") || path.hasSuffix("/metadata-tables/400/") {
                let tableJSON = Data("""
                {
                    "id": 400,
                    "name": "Sample Sheet",
                    "sample_count": 3,
                    "version": "1",
                    "is_published": false,
                    "is_locked": false,
                    "can_edit": true,
                    "columns": [
                        {
                            "id": 401,
                            "name": "characteristics[organism]",
                            "type": "characteristics",
                            "column_position": 0,
                            "value": "Server Winner",
                            "not_applicable": false,
                            "not_available": false,
                            "mandatory": false,
                            "hidden": false,
                            "readonly": false,
                            "staff_only": false,
                            "modifiers": [{"samples": "1", "value": "Server Sample 1"}],
                            "updated_at": "2026-12-26T13:00:00.000000Z"
                        }
                    ]
                }
                """.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, tableJSON)
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        let container = try makeBulkMetadataContainer()
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1")!, session: StubURLProtocol.makeSession())
        let (outbox, metadataSync) = makeBulkMetadataOutbox(container: container, apiClient: apiClient)

        let ctx = ModelContext(container)
        ctx.insert(CachedMetadataColumn(
            serverID: 401,
            metadataTableServerID: 400,
            name: "characteristics[organism]",
            type: "characteristics",
            columnPosition: 0,
            value: "Homo sapiens",
            updatedAt: "2026-12-26T10:00:00.000000Z"
        ))
        try ctx.save()

        try await metadataSync.applyLocalBulkSampleValueUpdates(
            columnServerID: 401,
            updates: [BulkSampleValueUpdate(sampleIndex: 1, value: "Stale Local Edit")]
        )
        try await outbox.enqueueBulkUpdateMetadataColumnValues(
            columnServerID: 401,
            tableServerID: 400,
            updates: [BulkSampleValueUpdate(sampleIndex: 1, value: "Stale Local Edit")],
            expectedUpdatedAt: "2026-12-26T10:00:00.000000Z"
        )

        await outbox.replayPending()
        let conflicted = try #require(ModelContext(container).fetch(FetchDescriptor<OutboxEntry>()).first)
        #expect(conflicted.status == OutboxEntryStatus.conflict.rawValue)

        try await outbox.useServerForMetadataConflict(entryID: conflicted.id)

        let verifyCtx = ModelContext(container)
        #expect(try verifyCtx.fetch(FetchDescriptor<OutboxEntry>()).isEmpty)
        let column = try #require(verifyCtx.fetch(FetchDescriptor<CachedMetadataColumn>()).first)
        #expect(column.value == "Server Winner")
        #expect(column.modifiers == [MetadataColumnModifier(samples: "1", value: "Server Sample 1")])
        #expect(column.updatedAt == "2026-12-26T13:00:00.000000Z")
    }

    @Test("A later queued edit to the same column is sent with the updated_at returned by the earlier one")
    func laterQueuedEditUsesUpdatedAtFromEarlierSend() async throws {
        nonisolated(unsafe) var sentExpectations: [String?] = []
        nonisolated(unsafe) var serverUpdatedAt = "2026-12-26T10:00:00.000000Z"
        nonisolated(unsafe) var counter = 0
        StubURLProtocol.handler = { request in
            let body = (try? JSONSerialization.jsonObject(with: Self.readRequestBody(request))) as? [String: Any]
            let expected = body?["expected_updated_at"] as? String
            sentExpectations.append(expected)
            if let expected, expected != serverUpdatedAt {
                return (HTTPURLResponse(url: request.url!, statusCode: 409, httpVersion: nil, headerFields: nil)!, Data("{}".utf8))
            }
            counter += 1
            serverUpdatedAt = "2026-12-26T1\(counter):30:00.000000Z"
            let responseJSON = Data("""
            {"column": {"id": 401, "name": "characteristics[organism]", "display_name": "Organism",
            "type": "characteristics", "column_position": 0, "value": "Homo sapiens", "not_applicable": false,
            "not_available": false, "mandatory": true, "hidden": false, "readonly": false, "ontology_type": null,
            "staff_only": false, "modifiers": [], "updated_at": "\(serverUpdatedAt)"}}
            """.utf8)
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, responseJSON)
        }

        let container = try makeBulkMetadataContainer()
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1")!, session: StubURLProtocol.makeSession())
        let (outbox, _) = makeBulkMetadataOutbox(container: container, apiClient: apiClient)
        let ctx = ModelContext(container)
        ctx.insert(CachedMetadataColumn(
            serverID: 401,
            metadataTableServerID: 400,
            name: "characteristics[organism]",
            type: "characteristics",
            columnPosition: 0,
            value: "Homo sapiens",
            updatedAt: "2026-12-26T10:00:00.000000Z"
        ))
        try ctx.save()

        try await outbox.enqueueUpdateMetadataColumnValue(
            columnServerID: 401,
            tableServerID: 400,
            value: "Mus musculus",
            expectedUpdatedAt: "2026-12-26T10:00:00.000000Z"
        )
        try await outbox.enqueueUpdateMetadataColumnValue(
            columnServerID: 401,
            tableServerID: 400,
            value: "Rattus norvegicus",
            sampleIndices: [3],
            valueType: .sampleSpecific,
            expectedUpdatedAt: "2026-12-26T10:00:00.000000Z"
        )
        #expect(try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>()).count == 2)

        await outbox.replayPending()

        #expect(sentExpectations == ["2026-12-26T10:00:00.000000Z", "2026-12-26T11:30:00.000000Z"])
        #expect(try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>()).isEmpty)
    }

    @Test("Merging a new edit into a queued column edit gives the entry a new id, so its idempotency key changes")
    func mergingCreatesNewEntryID() async throws {
        let container = try makeBulkMetadataContainer()
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1")!, session: StubURLProtocol.makeSession())
        let (outbox, _) = makeBulkMetadataOutbox(container: container, apiClient: apiClient)

        try await outbox.enqueueBulkUpdateMetadataColumnValues(
            columnServerID: 401,
            tableServerID: 400,
            updates: [BulkSampleValueUpdate(sampleIndex: 1, value: "A")],
            expectedUpdatedAt: "2026-12-26T10:00:00.000000Z"
        )
        let firstID = try #require(ModelContext(container).fetch(FetchDescriptor<OutboxEntry>()).first?.id)

        try await outbox.enqueueBulkUpdateMetadataColumnValues(
            columnServerID: 401,
            tableServerID: 400,
            updates: [BulkSampleValueUpdate(sampleIndex: 2, value: "B")],
            expectedUpdatedAt: "2026-12-26T10:00:00.000000Z"
        )
        let entries = try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>())
        #expect(entries.count == 1)
        let merged = try #require(entries.first)
        #expect(merged.id != firstID)
        let payload = try JSONDecoder().decode(BulkUpdateMetadataColumnValuesPayload.self, from: merged.payloadJSON)
        #expect(payload.updates.count == 2)
        #expect(payload.expectedUpdatedAt == "2026-12-26T10:00:00.000000Z")
    }

    private static func readRequestBody(_ request: URLRequest) -> Data {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read > 0 {
                data.append(buffer, count: read)
            } else {
                break
            }
        }
        return data
    }
}
