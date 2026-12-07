import Foundation
import SwiftData
import Testing

@testable import CupcakeModels
@testable import CupcakeNetworking
@testable import CupcakeSync

extension SyncServiceTests {
    private func makePhase1FullContainer() throws -> ModelContainer {
        let schema = Schema([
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
}
