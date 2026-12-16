import Foundation
import SwiftData
import Testing

@testable import CupcakeModels
@testable import CupcakeNetworking
@testable import CupcakeSync

extension SyncServiceTests {
    private func makePhase1FullContainer() throws -> ModelContainer {
        let schema = Schema([
            CachedRecordAuthor.self, CachedProtocol.self,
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

    private func makeOutbox(container: ModelContainer, apiClient: APIClient) -> (
        outbox: OutboxService,
        timeKeeperSync: TimeKeeperSyncService,
        favouriteSync: FavouriteMetadataOptionSyncService,
        metadataColumnSync: MetadataColumnSyncService
    ) {
        let token: @Sendable () -> String? = { "test-token" }
        let protocolSync = ProtocolSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
        let sessionSync = SessionSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
        let stepReagentSync = StepReagentSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
        let stepAnnotationSync = StepAnnotationSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
        let sessionAnnotationSync = SessionAnnotationSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
        let inventorySync = InventorySyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
        let instrumentSync = InstrumentSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
        let projectSync = ProjectSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
        let instrumentJobSync = InstrumentJobSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
        let timeKeeperSync = TimeKeeperSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
        let favouriteSync = FavouriteMetadataOptionSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
        let metadataColumnSync = MetadataColumnSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
        let outbox = OutboxService(
            modelContainer: container,
            protocolSync: protocolSync,
            sessionSync: sessionSync,
            stepReagentSync: stepReagentSync,
            stepAnnotationSync: stepAnnotationSync,
            sessionAnnotationSync: sessionAnnotationSync,
            inventorySync: inventorySync,
            instrumentSync: instrumentSync,
            projectSync: projectSync,
            instrumentJobSync: instrumentJobSync,
            timeKeeperSync: timeKeeperSync,
            favouriteMetadataOptionSync: favouriteSync,
            metadataColumnSync: metadataColumnSync
        )
        return (outbox, timeKeeperSync, favouriteSync, metadataColumnSync)
    }

    @Test("Offline timer waits for unsynced parent session then creates and starts on server")
    func offlineTimerWaitsForParentThenSyncs() async throws {
        nonisolated(unsafe) var hitPaths: [String] = []
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            hitPaths.append("\(request.httpMethod ?? "GET") \(path)")
            if (path.hasSuffix("/time-keepers") || path.hasSuffix("/time-keepers/")) && request.httpMethod == "POST" {
                let json = Data("""
                {"id": 99, "session": 7, "step": 10, "started": false, "start_time": null, "current_duration": 180, "original_duration": 180}
                """.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!, json)
            }
            if path.hasSuffix("/time-keepers/99/start_timer") || path.hasSuffix("/time-keepers/99/start_timer/") {
                let json = Data("""
                {"time_keeper": {"id": 99, "session": 7, "step": 10, "started": true, "start_time": "2026-12-06T12:00:00Z", "current_duration": 180, "original_duration": 180}}
                """.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, json)
            }
            throw URLError(.badURL)
        }

        let container = try makePhase1FullContainer()
        let context = ModelContext(container)
        let session = CachedSession(serverID: nil, name: "Offline Run", enabled: true, isRunning: true, status: "running")
        let step = CachedProtocolStep(serverID: 10, stepDescription: "Incubate", order: 0)
        let timer = CachedTimeKeeper(
            serverID: nil,
            sessionClientID: session.clientID,
            stepClientID: step.clientID,
            started: true,
            startTime: "2026-12-06T12:00:00Z",
            currentDuration: 180,
            originalDuration: 180
        )
        context.insert(session)
        context.insert(step)
        context.insert(timer)
        try context.save()

        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let services = makeOutbox(container: container, apiClient: apiClient)
        try await services.outbox.enqueueTimeKeeperAction(clientID: timer.clientID, action: .start)

        await services.outbox.replayPending()
        #expect(hitPaths.isEmpty)
        let pendingAfterFirstPass = try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>())
        #expect(pendingAfterFirstPass.count == 1)
        #expect(pendingAfterFirstPass.first?.retryCount == 1)

        session.serverID = 7
        try context.save()

        await services.outbox.replayPending()
        let pendingAfterSecondPass = try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>())
        #expect(pendingAfterSecondPass.isEmpty)
        #expect(hitPaths.count == 2)
        let syncedTimer = try ModelContext(container).fetch(FetchDescriptor<CachedTimeKeeper>()).first
        #expect(syncedTimer?.serverID == 99)
        #expect(syncedTimer?.started == true)
    }

    @Test("Online timer start stop reset sync directly to the server without touching the outbox")
    func onlineTimerSyncsDirectlyWithoutOutbox() async throws {
        nonisolated(unsafe) var hitPaths: [String] = []
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            hitPaths.append("\(request.httpMethod ?? "GET") \(path)")
            if (path.hasSuffix("/time-keepers") || path.hasSuffix("/time-keepers/")) && request.httpMethod == "POST" {
                let json = Data("""
                {"id": 99, "session": 7, "step": 10, "started": false, "start_time": null, "current_duration": 1200, "original_duration": 1200}
                """.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!, json)
            }
            if path.hasSuffix("/time-keepers/99/start_timer") || path.hasSuffix("/time-keepers/99/start_timer/") {
                let json = Data("""
                {"time_keeper": {"id": 99, "session": 7, "step": 10, "started": true, "start_time": "2026-12-06T12:00:00Z", "current_duration": 1200, "original_duration": 1200}}
                """.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, json)
            }
            if path.hasSuffix("/time-keepers/99/stop_timer") || path.hasSuffix("/time-keepers/99/stop_timer/") {
                let json = Data("""
                {"time_keeper": {"id": 99, "session": 7, "step": 10, "started": false, "start_time": null, "current_duration": 1150, "original_duration": 1200}}
                """.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, json)
            }
            if path.hasSuffix("/time-keepers/99/reset") || path.hasSuffix("/time-keepers/99/reset/") {
                let json = Data("""
                {"time_keeper": {"id": 99, "session": 7, "step": 10, "started": false, "start_time": null, "current_duration": 1200, "original_duration": 1200}}
                """.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, json)
            }
            throw URLError(.badURL)
        }

        let container = try makePhase1FullContainer()
        let context = ModelContext(container)
        let session = CachedSession(serverID: 7, name: "Online Run", enabled: true, isRunning: true, status: "running")
        let step = CachedProtocolStep(serverID: 10, stepDescription: "Incubate", order: 0)
        let timer = CachedTimeKeeper(
            serverID: nil,
            sessionClientID: session.clientID,
            stepClientID: step.clientID,
            started: false,
            startTime: nil,
            currentDuration: 1200,
            originalDuration: 1200
        )
        context.insert(session)
        context.insert(step)
        context.insert(timer)
        try context.save()

        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let services = makeOutbox(container: container, apiClient: apiClient)

        try await services.timeKeeperSync.syncLocalAction(clientID: timer.clientID, action: .start)
        var pending = try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>())
        #expect(pending.isEmpty)
        var synced = try ModelContext(container).fetch(FetchDescriptor<CachedTimeKeeper>()).first
        #expect(synced?.serverID == 99)
        #expect(synced?.started == true)
        #expect(synced?.currentDuration == 1200)

        try await services.timeKeeperSync.syncLocalAction(clientID: timer.clientID, action: .stop)
        pending = try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>())
        #expect(pending.isEmpty)
        synced = try ModelContext(container).fetch(FetchDescriptor<CachedTimeKeeper>()).first
        #expect(synced?.started == false)
        #expect(synced?.currentDuration == 1150)

        try await services.timeKeeperSync.syncLocalAction(clientID: timer.clientID, action: .reset)
        pending = try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>())
        #expect(pending.isEmpty)
        synced = try ModelContext(container).fetch(FetchDescriptor<CachedTimeKeeper>()).first
        #expect(synced?.currentDuration == 1200)

        let createCalls = hitPaths.filter { $0.hasPrefix("POST") && ($0.hasSuffix("/time-keepers") || $0.hasSuffix("/time-keepers/")) }
        #expect(createCalls.count == 1)
    }

    @Test("Favourite options cache offline and replay create and delete through outbox")
    func favouritesCacheOfflineAndReplayOutbox() async throws {
        final class ModeBox: @unchecked Sendable {
            var isOffline = false
            var deletedIDs: [Int64] = []
        }
        let state = ModeBox()
        StubURLProtocol.handler = { request in
            if state.isOffline {
                throw URLError(.notConnectedToInternet)
            }
            let path = request.url!.path
            if request.httpMethod == "GET" && (path.hasSuffix("/favourite-options") || path.hasSuffix("/favourite-options/")) {
                let json = Data("""
                {"count": 1, "next": null, "previous": null, "results": [
                    {"id": 50, "name": "organism", "type": "characteristics", "value": "Homo sapiens", "display_value": "Human", "user_username": "alice", "lab_group_name": null, "is_global": false}
                ]}
                """.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, json)
            }
            if request.httpMethod == "POST" && (path.hasSuffix("/favourite-options") || path.hasSuffix("/favourite-options/")) {
                let json = Data("""
                {"id": 51, "name": "organism", "type": "characteristics", "value": "Mus musculus", "display_value": "Mouse", "user_username": "alice", "lab_group_name": null, "is_global": false}
                """.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!, json)
            }
            if request.httpMethod == "DELETE" && path.contains("/favourite-options/50") {
                state.deletedIDs.append(50)
                return (HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!, Data())
            }
            throw URLError(.badURL)
        }

        let container = try makePhase1FullContainer()
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let services = makeOutbox(container: container, apiClient: apiClient)

        let onlineItems = await services.favouriteSync.fetchPersonalFavouritesCached(columnName: "organism", userID: 1)
        #expect(onlineItems.count == 1)
        #expect(onlineItems.first?.displayValue == "Human")

        state.isOffline = true
        let offlineItems = await services.favouriteSync.fetchPersonalFavouritesCached(columnName: "organism", userID: 1)
        #expect(offlineItems.count == 1)
        #expect(offlineItems.first?.serverID == 50)

        let localCreateID = try await services.favouriteSync.createLocalFavourite(
            CreateFavouriteMetadataOptionRequest(name: "organism", type: "characteristics", value: "Mus musculus", displayValue: "Mouse", user: 1)
        )
        try await services.outbox.enqueueCreateFavouriteMetadataOption(clientID: localCreateID)

        let deletedServerID = try await services.favouriteSync.markDeletedLocally(clientID: offlineItems[0].clientID)
        #expect(deletedServerID == 50)
        try await services.outbox.enqueueDeleteFavouriteMetadataOption(clientID: offlineItems[0].clientID, serverID: 50)

        let offlineAfterMutation = await services.favouriteSync.fetchPersonalFavouritesCached(columnName: "organism", userID: 1)
        #expect(offlineAfterMutation.count == 1)
        #expect(offlineAfterMutation.first?.displayValue == "Mouse")

        state.isOffline = false
        await services.outbox.replayPending()

        let remainingOutbox = try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>())
        #expect(remainingOutbox.isEmpty)
        #expect(state.deletedIDs == [50])

        let cachedRows = try ModelContext(container).fetch(FetchDescriptor<CachedFavouriteMetadataOption>())
        #expect(cachedRows.count == 1)
        #expect(cachedRows.first?.serverID == 51)
    }

    @Test("Offline addColumn and subsequent value edit remap temp column ID in a single outbox pass")
    func offlineAddColumnAndValueEditReplayInOnePass() async throws {
        nonisolated(unsafe) var updatedPaths: [String] = []
        nonisolated(unsafe) var updatedValues: [String] = []
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            if path.hasSuffix("/metadata-tables/12/add_column_with_auto_reorder") || path.hasSuffix("/metadata-tables/12/add_column_with_auto_reorder/") {
                let json = Data("""
                {"message": "Added", "column": {
                    "id": 700,
                    "metadata_table": 12,
                    "name": "characteristics[organism]",
                    "display_name": "characteristics[organism]",
                    "type": "characteristics",
                    "column_position": 2,
                    "value": "Homo sapiens",
                    "not_applicable": false,
                    "not_available": false,
                    "mandatory": false,
                    "hidden": false,
                    "readonly": false,
                    "ontology_type": "species",
                    "staff_only": false,
                    "modifiers": []
                }}
                """.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!, json)
            }
            if path.hasSuffix("/metadata-columns/700/update_column_value") || path.hasSuffix("/metadata-columns/700/update_column_value/") {
                updatedPaths.append(path)
                let body = try #require(request.httpBodyStream).readAllData()
                let parsed = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
                if let value = parsed["value"] as? String {
                    updatedValues.append(value)
                }
                let json = Data("""
                {"column": {
                    "id": 700,
                    "metadata_table": 12,
                    "name": "characteristics[organism]",
                    "display_name": "characteristics[organism]",
                    "type": "characteristics",
                    "column_position": 2,
                    "value": "Homo sapiens",
                    "not_applicable": false,
                    "not_available": false,
                    "mandatory": false,
                    "hidden": false,
                    "readonly": false,
                    "ontology_type": "species",
                    "staff_only": false,
                    "modifiers": [{"samples": "2", "value": "Mus musculus"}]
                }}
                """.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, json)
            }
            throw URLError(.badURL)
        }

        let container = try makePhase1FullContainer()
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let services = makeOutbox(container: container, apiClient: apiClient)

        let columnData = AddColumnDataRequest(name: "characteristics[organism]", type: "characteristics", ontologyType: "species", value: "Homo sapiens")
        let tempID = try await services.metadataColumnSync.createLocalColumn(tableServerID: 12, columnData: columnData)
        #expect(tempID < 0)
        try await services.outbox.enqueueAddMetadataColumn(tableServerID: 12, columnData: columnData, localColumnServerID: tempID)

        try await services.metadataColumnSync.applyLocalValueUpdate(
            columnServerID: tempID,
            value: "Mus musculus",
            sampleIndices: [2],
            valueType: .sampleSpecific
        )
        try await services.outbox.enqueueUpdateMetadataColumnValue(
            columnServerID: tempID,
            value: "Mus musculus",
            sampleIndices: [2],
            valueType: .sampleSpecific
        )

        let localBeforeSync = try ModelContext(container).fetch(FetchDescriptor<CachedMetadataColumn>()).first
        #expect(localBeforeSync?.serverID == tempID)
        #expect(localBeforeSync?.modifiers.first?.samples == "2")
        #expect(localBeforeSync?.modifiers.first?.value == "Mus musculus")

        await services.outbox.replayPending()

        let remainingOutbox = try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>())
        #expect(remainingOutbox.isEmpty)
        #expect(updatedPaths.count == 1)
        #expect(updatedValues == ["Mus musculus"])

        let syncedColumns = try ModelContext(container).fetch(FetchDescriptor<CachedMetadataColumn>())
        #expect(syncedColumns.count == 1)
        #expect(syncedColumns.first?.serverID == 700)
        #expect(syncedColumns.first?.modifiers.first?.value == "Mus musculus")
    }

    private func makeSessionWithTimer(in container: ModelContainer) throws -> (session: CachedSession, timer: CachedTimeKeeper) {
        let context = ModelContext(container)
        let session = CachedSession(serverID: nil, name: "Offline Run", enabled: true, isRunning: true, status: "running")
        let step = CachedProtocolStep(serverID: 10, stepDescription: "Incubate", order: 0)
        let timer = CachedTimeKeeper(
            serverID: nil,
            sessionClientID: session.clientID,
            stepClientID: step.clientID,
            started: true,
            startTime: "2026-12-06T12:00:00Z",
            currentDuration: 180,
            originalDuration: 180
        )
        context.insert(session)
        context.insert(step)
        context.insert(timer)
        try context.save()
        return (session, timer)
    }

    private func outboxEntries(in container: ModelContainer) throws -> [OutboxEntry] {
        try ModelContext(container).fetch(FetchDescriptor<OutboxEntry>(sortBy: [SortDescriptor(\.sequence)]))
    }

    @Test("A rejected parent is not re-sent and rejects its waiting child")
    func rejectedParentStopsRetryingAndRejectsChild() async throws {
        nonisolated(unsafe) var sessionPosts = 0
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            if (path.hasSuffix("/sessions") || path.hasSuffix("/sessions/")) && request.httpMethod == "POST" {
                sessionPosts += 1
                return (HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data("{}".utf8))
            }
            throw URLError(.badURL)
        }
        let container = try makePhase1FullContainer()
        let (session, timer) = try makeSessionWithTimer(in: container)
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let services = makeOutbox(container: container, apiClient: apiClient)
        try await services.outbox.enqueueCreateSession(clientID: session.clientID)
        try await services.outbox.enqueueTimeKeeperAction(clientID: timer.clientID, action: .start)

        await services.outbox.replayPending()
        let afterFirst = try outboxEntries(in: container)
        #expect(sessionPosts == 1)
        #expect(afterFirst.map(\.status) == [OutboxEntryStatus.rejected.rawValue, OutboxEntryStatus.rejected.rawValue])
        #expect(afterFirst.last?.lastError == OutboxService.parentRejectedReason)
        #expect(afterFirst.first?.lastError == OutboxService.unavailableReason)
        let outcomes = try await services.outbox.outcomes(for: afterFirst.map(\.id) + [UUID()])
        #expect(outcomes[afterFirst[0].id] == .rejected(OutboxService.unavailableReason))
        #expect(outcomes[afterFirst[1].id] == .rejected(OutboxService.parentRejectedReason))
        #expect(outcomes.values.filter { $0 == .sent }.count == 1)

        await services.outbox.replayPending()
        #expect(sessionPosts == 1)
        #expect(try outboxEntries(in: container).count == 2)
    }

    @Test("An idempotency 409 keeps the change waiting, and any other 409 still fails")
    func idempotencyConflictWaitsOtherConflictFails() async throws {
        nonisolated(unsafe) var body = #"{"detail": "A request with this Idempotency-Key is still being processed. Retry shortly."}"#
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            if (path.hasSuffix("/sessions") || path.hasSuffix("/sessions/")) && request.httpMethod == "POST" {
                return (HTTPURLResponse(url: request.url!, statusCode: 409, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }
            throw URLError(.badURL)
        }
        let container = try makePhase1FullContainer()
        let (session, _) = try makeSessionWithTimer(in: container)
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let services = makeOutbox(container: container, apiClient: apiClient)
        try await services.outbox.enqueueCreateSession(clientID: session.clientID)

        await services.outbox.replayPending()
        var entry = try #require(try outboxEntries(in: container).first)
        #expect(entry.status == OutboxEntryStatus.pending.rawValue)
        #expect(try await services.outbox.outcomes(for: [entry.id])[entry.id] == .waiting(OutboxService.stillProcessingReason))

        body = #"{"detail": "A session with this name already exists."}"#
        await services.outbox.replayPending()
        entry = try #require(try outboxEntries(in: container).first)
        #expect(entry.status == OutboxEntryStatus.failed.rawValue)
        #expect(entry.lastError == "A session with this name already exists.")
    }

    @Test("A server error keeps the parent retrying and the child waiting")
    func serverErrorKeepsParentRetrying() async throws {
        nonisolated(unsafe) var sessionPosts = 0
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            if (path.hasSuffix("/sessions") || path.hasSuffix("/sessions/")) && request.httpMethod == "POST" {
                sessionPosts += 1
                return (HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!, Data("{}".utf8))
            }
            throw URLError(.badURL)
        }
        let container = try makePhase1FullContainer()
        let (session, timer) = try makeSessionWithTimer(in: container)
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let services = makeOutbox(container: container, apiClient: apiClient)
        try await services.outbox.enqueueCreateSession(clientID: session.clientID)
        try await services.outbox.enqueueTimeKeeperAction(clientID: timer.clientID, action: .start)

        await services.outbox.replayPending()
        await services.outbox.replayPending()
        let entries = try outboxEntries(in: container)
        #expect(sessionPosts == 2)
        #expect(entries.first?.status == OutboxEntryStatus.failed.rawValue)
        #expect(entries.last?.status == OutboxEntryStatus.pending.rawValue)
        #expect(entries.last?.retryCount == 2)
        let outcomes = try await services.outbox.outcomes(for: entries.map(\.id))
        #expect(outcomes[entries[1].id] == .waiting("Waiting for its parent to sync first"))
    }

    @Test("Retrying a rejected parent re-queues the children it blocked")
    func retryingRejectedParentRequeuesItsChildren() async throws {
        nonisolated(unsafe) var sessionStatus = 404
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            if (path.hasSuffix("/sessions") || path.hasSuffix("/sessions/")) && request.httpMethod == "POST" {
                if sessionStatus == 201 {
                    let json = Data(#"{"id": 7, "unique_id": "abc", "name": "Offline Run", "enabled": true, "processing": false, "started_at": null, "ended_at": null, "is_running": true, "status": "running", "protocols": []}"#.utf8)
                    return (HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!, json)
                }
                return (HTTPURLResponse(url: request.url!, statusCode: sessionStatus, httpVersion: nil, headerFields: nil)!, Data("{}".utf8))
            }
            if (path.hasSuffix("/time-keepers") || path.hasSuffix("/time-keepers/")) && request.httpMethod == "POST" {
                let json = Data(#"{"id": 99, "session": 7, "step": 10, "started": false, "start_time": null, "current_duration": 180, "original_duration": 180}"#.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!, json)
            }
            if path.hasSuffix("/time-keepers/99/start_timer") || path.hasSuffix("/time-keepers/99/start_timer/") {
                let json = Data(#"{"time_keeper": {"id": 99, "session": 7, "step": 10, "started": true, "start_time": "2026-12-06T12:00:00Z", "current_duration": 180, "original_duration": 180}}"#.utf8)
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, json)
            }
            throw URLError(.badURL)
        }
        let container = try makePhase1FullContainer()
        let (session, timer) = try makeSessionWithTimer(in: container)
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let services = makeOutbox(container: container, apiClient: apiClient)
        try await services.outbox.enqueueCreateSession(clientID: session.clientID)
        try await services.outbox.enqueueTimeKeeperAction(clientID: timer.clientID, action: .start)
        await services.outbox.replayPending()
        let parentID = try #require(try outboxEntries(in: container).first?.id)

        sessionStatus = 201
        try await services.outbox.retry(entryID: parentID)
        await services.outbox.replayPending()

        #expect(try outboxEntries(in: container).isEmpty)
        #expect(try ModelContext(container).fetch(FetchDescriptor<CachedTimeKeeper>()).first?.serverID == 99)
    }

    @Test("Bench values recorded offline create the session note and its table columns by name once the session syncs")
    func offlineBenchValuesReplayByColumnName() async throws {
        final class FakeServer: @unchecked Sendable {
            var hits: [String] = []
            var tableExists = false
            var columns: [(id: Int64, name: String, value: String)] = []
            var patchedValues: [String] = []
        }
        let server = FakeServer()
        @Sendable func body(_ request: URLRequest) -> [String: Any] {
            var data = request.httpBody ?? Data()
            if data.isEmpty, let stream = request.httpBodyStream {
                stream.open()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let read = stream.read(&buffer, maxLength: buffer.count)
                    if read <= 0 { break }
                    data.append(buffer, count: read)
                }
                stream.close()
            }
            return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        }
        @Sendable func columnJSON(_ column: (id: Int64, name: String, value: String), position: Int) -> String {
            """
            {"id": \(column.id), "name": "\(column.name)", "type": "characteristics", "column_position": \(position), "value": "\(column.value)", "not_applicable": false, "not_available": false, "mandatory": false, "hidden": false, "readonly": false, "staff_only": false, "modifiers": []}
            """
        }
        StubURLProtocol.handler = { request in
            let path = request.url!.path + "/"
            let method = request.httpMethod ?? "GET"
            server.hits.append("\(method) \(path)")
            func reply(_ status: Int, _ json: String) -> (HTTPURLResponse, Data) {
                (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
            }
            if path.hasSuffix("/session-annotations/") && method == "POST" {
                let annotationData = body(request)["annotation_data"] as? [String: Any]
                #expect(annotationData?["annotation"] as? String == "Bench values")
                #expect(annotationData?["annotation_type"] as? String == "text")
                return reply(201, #"{"id": 50, "session": 7, "annotation_text": "Bench values", "annotation_type": "text", "order": 0, "scratched": false}"#)
            }
            if path.hasSuffix("/session-annotations/50/metadata_table/") {
                guard server.tableExists else { return reply(404, #"{"error": "No metadata table"}"#) }
                let cols = server.columns.enumerated().map { columnJSON($0.element, position: $0.offset) }.joined(separator: ",")
                return reply(200, #"{"id": 300, "name": "SessionAnnotation-Offline Run-50", "sample_count": 0, "version": "1.0", "is_published": false, "can_edit": true, "columns": ["# + cols + "]}")
            }
            if path.hasSuffix("/session-annotations/50/add_metadata_column/") {
                let payload = body(request)
                server.tableExists = true
                let column = (id: Int64(400 + server.columns.count), name: payload["name"] as? String ?? "", value: payload["value"] as? String ?? "")
                server.columns.append(column)
                return reply(201, #"{"message": "Column added successfully", "column": "# + columnJSON(column, position: server.columns.count - 1) + "}")
            }
            if path.contains("/session-annotations/50/update_column_value/") {
                let value = body(request)["value"] as? String ?? ""
                server.patchedValues.append(value)
                let id = Int64(path.split(separator: "/").last!)!
                if let index = server.columns.firstIndex(where: { $0.id == id }) {
                    server.columns[index].value = value
                }
                return reply(200, #"{"message": "Column value updated successfully"}"#)
            }
            throw URLError(.badURL)
        }

        let container = try makePhase1FullContainer()
        let context = ModelContext(container)
        let session = CachedSession(serverID: nil, name: "Offline Run", enabled: true, isRunning: true, status: "running")
        context.insert(session)
        try context.save()

        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let services = makeOutbox(container: container, apiClient: apiClient)
        let annotations = SessionAnnotationSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" })
        let noteID = try await annotations.createLocalTextAnnotation(sessionClientID: session.clientID, text: SessionAnnotationMetadata.benchValuesTitle)
        try await services.outbox.enqueueCreateSessionTextAnnotation(clientID: noteID)
        for (column, value) in [("pH", "7.4"), ("PH", "7.5"), ("Temperature", "4 C")] {
            try await annotations.recordMetadataValueLocally(annotationClientID: noteID, columnName: column, value: value)
            try await services.outbox.enqueueSetSessionAnnotationMetadataValue(annotationClientID: noteID, columnName: column, value: value)
        }
        #expect(try await services.outbox.hasPendingEntries(relatedClientID: noteID))

        let offline = ModelContext(container)
        let localTable = try #require(offline.fetch(FetchDescriptor<CachedMetadataTable>()).first)
        #expect(localTable.serverID < 0)
        let localColumns = try offline.fetch(FetchDescriptor<CachedMetadataColumn>()).sorted { $0.columnPosition < $1.columnPosition }
        #expect(localColumns.map(\.name) == ["pH", "Temperature"])
        #expect(localColumns.map(\.value) == ["7.5", "4 C"])
        #expect(localColumns.allSatisfy { $0.serverID < 0 && $0.metadataTableServerID == localTable.serverID })

        await services.outbox.replayPending()
        #expect(server.hits.isEmpty)

        session.serverID = 7
        try context.save()
        await services.outbox.replayPending()

        #expect(try outboxEntries(in: container).isEmpty)
        #expect(server.columns.map(\.name) == ["pH", "Temperature"])
        #expect(server.columns.map(\.value) == ["7.5", "4 C"])
        #expect(server.patchedValues == ["7.5"])
        let synced = ModelContext(container)
        let tables = try synced.fetch(FetchDescriptor<CachedMetadataTable>())
        #expect(tables.map(\.serverID) == [300])
        let link = try #require(synced.fetch(FetchDescriptor<CachedSessionAnnotationMetadataLink>()).first)
        #expect(link.sessionAnnotationClientID == noteID && link.metadataTableServerID == 300)
        let syncedColumns = try synced.fetch(FetchDescriptor<CachedMetadataColumn>()).sorted { $0.serverID < $1.serverID }
        #expect(syncedColumns.map(\.serverID) == [400, 401])
        #expect(syncedColumns.map(\.value) == ["7.5", "4 C"])
        #expect(try synced.fetch(FetchDescriptor<CachedSessionAnnotation>()).first?.serverID == 50)
    }

    @Test("Bench value for a column already on the server updates it instead of adding a duplicate")
    func benchValueUpdatesExistingServerColumn() async throws {
        nonisolated(unsafe) var hits: [String] = []
        StubURLProtocol.handler = { request in
            let path = request.url!.path + "/"
            hits.append("\(request.httpMethod ?? "GET") \(path)")
            func reply(_ json: String) -> (HTTPURLResponse, Data) {
                (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
            }
            if path.hasSuffix("/session-annotations/51/metadata_table/") {
                return reply(#"{"id": 310, "name": "Bench values", "sample_count": 0, "version": "1.0", "is_published": false, "can_edit": true, "columns": [{"id": 410, "name": "Volume", "type": "characteristics", "column_position": 0, "value": "1 mL", "not_applicable": false, "not_available": false, "mandatory": false, "hidden": false, "readonly": false, "staff_only": false, "modifiers": []}]}"#)
            }
            if path.hasSuffix("/session-annotations/51/update_column_value/410/") {
                return reply(#"{"message": "ok"}"#)
            }
            throw URLError(.badURL)
        }
        let container = try makePhase1FullContainer()
        let context = ModelContext(container)
        let session = CachedSession(serverID: 8, name: "Online Run", enabled: true, isRunning: true, status: "running")
        let note = CachedSessionAnnotation(serverID: 51, sessionClientID: session.clientID, annotationText: "Bench values")
        context.insert(session)
        context.insert(note)
        context.insert(CachedSessionAnnotationMetadataLink(sessionAnnotationClientID: note.clientID, metadataTableServerID: 310))
        try context.save()

        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let annotations = SessionAnnotationSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" })
        try await annotations.recordMetadataValueLocally(annotationClientID: note.clientID, columnName: "volume", value: "2 mL")
        try await annotations.pushMetadataValue(annotationClientID: note.clientID, columnName: "volume", value: "2 mL")

        #expect(hits == ["GET /api/v1/session-annotations/51/metadata_table/", "PATCH /api/v1/session-annotations/51/update_column_value/410/"])
        let columns = try ModelContext(container).fetch(FetchDescriptor<CachedMetadataColumn>())
        #expect(columns.map(\.serverID) == [410])
        #expect(columns.first?.value == "2 mL")
        #expect(columns.first?.name == "Volume")
    }
}
