import Foundation
import SwiftData
import Testing

@testable import CupcakeModels
@testable import CupcakeNetworking
@testable import CupcakeSync

private func makeSweepContainer(for types: [any PersistentModel.Type]) throws -> ModelContainer {
    let schema = Schema(types + [CachedRecordAuthor.self, CachedSessionAnnotationMetadataLink.self])
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    return try ModelContainer(for: schema, configurations: [configuration])
}

private func stubResponse(_ request: URLRequest, status: Int, json: String) -> (HTTPURLResponse, Data) {
    (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
}

private func page(_ results: String) -> String {
    #"{"count":1,"next":null,"previous":null,"results":[\#(results)]}"#
}

private func instrumentJSON(id: Int64, name: String) -> String {
    #"{"id":\#(id),"instrument_name":"\#(name)","instrument_description":null,"enabled":true,"accepts_bookings":true,"allow_overlapping_bookings":false,"maintenance_overdue":false}"#
}

private final class RequestedPaths: @unchecked Sendable {
    private let lock = NSLock()
    private var paths: [String] = []

    func append(_ path: String) {
        lock.lock()
        paths.append(path)
        lock.unlock()
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return paths
    }
}

extension SyncServiceTests {
    @Test("A full instrument pull flags a cached instrument only when its own request returns 404, and keeps its name")
    func instrumentPullFlagsOnlyConfirmedMissing() async throws {
        let requested = RequestedPaths()
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            requested.append(path)
            if path.hasSuffix("instruments/2/") || path.hasSuffix("instruments/2") {
                return stubResponse(request, status: 404, json: #"{"detail":"Not found."}"#)
            }
            if path.hasSuffix("instruments/3/") || path.hasSuffix("instruments/3") {
                return stubResponse(request, status: 200, json: instrumentJSON(id: 3, name: "Booked Orbitrap (renamed)"))
            }
            return stubResponse(request, status: 200, json: page(instrumentJSON(id: 1, name: "Listed Exploris")))
        }

        let container = try makeSweepContainer(for: [CachedInstrument.self])
        let setup = ModelContext(container)
        for (id, name) in [(Int64(1), "Listed Exploris"), (2, "Retired Q Exactive"), (3, "Booked Orbitrap")] {
            setup.insert(CachedInstrument(serverID: id, instrumentName: name, enabled: true, acceptsBookings: true, allowOverlappingBookings: false, maintenanceOverdue: false))
        }
        try setup.save()

        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let service = InstrumentSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" })
        try await service.refetchInstruments()

        let context = ModelContext(container)
        let byID = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<CachedInstrument>()).map { ($0.serverID, $0) })
        #expect(byID[1]?.missingSince == nil)
        #expect(byID[2]?.missingSince != nil)
        #expect(byID[2]?.instrumentName == "Retired Q Exactive")
        #expect(byID[3]?.missingSince == nil)
        #expect(byID[3]?.instrumentName == "Booked Orbitrap (renamed)")
        #expect(!requested.all.contains { $0.contains("instruments/1") })
    }

    @Test("A flagged instrument that comes back in the list is no longer missing")
    func instrumentBackInListClearsFlag() async throws {
        StubURLProtocol.handler = { request in
            stubResponse(request, status: 200, json: page(instrumentJSON(id: 5, name: "Restored Astral")))
        }

        let container = try makeSweepContainer(for: [CachedInstrument.self])
        let setup = ModelContext(container)
        let instrument = CachedInstrument(serverID: 5, instrumentName: "Astral", enabled: true, acceptsBookings: true, allowOverlappingBookings: false, maintenanceOverdue: false)
        instrument.missingSince = Date(timeIntervalSince1970: 1_700_000_000)
        setup.insert(instrument)
        try setup.save()

        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        try await InstrumentSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" }).refetchInstruments()

        let cached = try ModelContext(container).fetch(FetchDescriptor<CachedInstrument>()).first
        #expect(cached?.missingSince == nil)
        #expect(cached?.instrumentName == "Restored Astral")
    }

    @Test("Losing the connection while confirming leaves unseen instruments unflagged and the pull still succeeds")
    func transportFailureDuringConfirmFlagsNothing() async throws {
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            if path.contains("instruments/7") || path.contains("instruments/8") {
                throw URLError(.notConnectedToInternet)
            }
            return stubResponse(request, status: 200, json: page(instrumentJSON(id: 1, name: "Listed Exploris")))
        }

        let container = try makeSweepContainer(for: [CachedInstrument.self])
        let setup = ModelContext(container)
        for id in [Int64(7), 8] {
            setup.insert(CachedInstrument(serverID: id, instrumentName: "Unseen \(id)", enabled: true, acceptsBookings: true, allowOverlappingBookings: false, maintenanceOverdue: false))
        }
        try setup.save()

        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        try await InstrumentSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" }).refetchInstruments()

        let flagged = try ModelContext(container).fetch(FetchDescriptor<CachedInstrument>()).filter { $0.missingSince != nil }
        #expect(flagged.isEmpty)
    }

    @Test("A server error while confirming does not flag the record")
    func serverErrorDuringConfirmFlagsNothing() async throws {
        StubURLProtocol.handler = { request in
            if request.url!.path.contains("projects/12") {
                return stubResponse(request, status: 500, json: "{}")
            }
            return stubResponse(request, status: 200, json: #"{"count":0,"next":null,"previous":null,"results":[]}"#)
        }

        let container = try makeSweepContainer(for: [CachedProject.self])
        let setup = ModelContext(container)
        setup.insert(CachedProject(serverID: 12, projectName: "Proteomics Study"))
        try setup.save()

        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        try await ProjectSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" }).refetchAll()

        #expect(try ModelContext(container).fetch(FetchDescriptor<CachedProject>()).first?.missingSince == nil)
    }

    @Test("A deleted project is flagged and keeps its name; a project not yet uploaded is never checked")
    func projectPullFlagsDeletedAndSkipsLocal() async throws {
        let requested = RequestedPaths()
        StubURLProtocol.handler = { request in
            requested.append(request.url!.path)
            if request.url!.path.contains("projects/12") {
                return stubResponse(request, status: 404, json: #"{"detail":"Not found."}"#)
            }
            return stubResponse(request, status: 200, json: #"{"count":0,"next":null,"previous":null,"results":[]}"#)
        }

        let container = try makeSweepContainer(for: [CachedProject.self])
        let setup = ModelContext(container)
        setup.insert(CachedProject(serverID: 12, projectName: "Proteomics Study"))
        setup.insert(CachedProject(projectName: "Offline draft"))
        try setup.save()

        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        try await ProjectSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" }).refetchAll()

        let projects = try ModelContext(container).fetch(FetchDescriptor<CachedProject>())
        let deleted = projects.first { $0.serverID == 12 }
        let draft = projects.first { $0.serverID == nil }
        #expect(deleted?.missingSince != nil)
        #expect(deleted?.projectName == "Proteomics Study")
        #expect(draft?.missingSince == nil)
        #expect(requested.all.filter { $0.contains("projects/") && !$0.hasSuffix("projects/") && !$0.hasSuffix("projects") } .count == 1)
    }

    @Test("A deleted protocol is flagged and keeps its sections and steps")
    func protocolPullFlagsDeletedAndKeepsSteps() async throws {
        StubURLProtocol.handler = { request in
            if request.url!.path.contains("protocols/42") {
                return stubResponse(request, status: 404, json: #"{"detail":"Not found."}"#)
            }
            return stubResponse(request, status: 200, json: #"{"count":0,"next":null,"previous":null,"results":[]}"#)
        }

        let container = try makeSweepContainer(for: [CachedProtocol.self, CachedProtocolSection.self, CachedProtocolStep.self])
        let setup = ModelContext(container)
        let cachedProtocol = CachedProtocol(serverID: 42, protocolTitle: "Sample prep", enabled: true)
        setup.insert(cachedProtocol)
        let section = CachedProtocolSection(serverID: 1, sectionDescription: "Setup", order: 0)
        section.protocolModel = cachedProtocol
        setup.insert(section)
        try setup.save()

        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        try await ProtocolSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" }).refetchAll()

        let context = ModelContext(container)
        let flagged = try context.fetch(FetchDescriptor<CachedProtocol>()).first
        #expect(flagged?.missingSince != nil)
        #expect(flagged?.protocolTitle == "Sample prep")
        #expect(try context.fetch(FetchDescriptor<CachedProtocolSection>()).count == 1)
    }

    @Test("Deleted reagents and stored reagents are flagged, and a stored reagent moved out of view stays when its own request succeeds")
    func inventoryPullFlagsDeleted() async throws {
        StubURLProtocol.handler = { request in
            let path = request.url!.path
            if path.contains("reagents/2/") || path.hasSuffix("reagents/2") {
                return stubResponse(request, status: 404, json: #"{"detail":"Not found."}"#)
            }
            if path.contains("stored-reagents/55") {
                return stubResponse(request, status: 404, json: #"{"detail":"Not found."}"#)
            }
            if path.contains("stored-reagents/56") {
                return stubResponse(request, status: 200, json: #"{"id":56,"reagent":10,"reagent_name":"Trypsin Gold","reagent_unit":"ug","storage_object":9,"storage_object_name":"Freezer C","quantity":100.0,"current_quantity":40.0,"shareable":false,"access_all":false,"access_users":[],"access_lab_groups":[],"notify_on_low_stock":false}"#)
            }
            return stubResponse(request, status: 200, json: #"{"count":0,"next":null,"previous":null,"results":[]}"#)
        }

        let container = try makeSweepContainer(for: [CachedReagent.self, CachedStoredReagent.self])
        let setup = ModelContext(container)
        setup.insert(CachedReagent(serverID: 2, name: "NaCl", unit: "g"))
        setup.insert(CachedStoredReagent(serverID: 55, reagentName: "Trypsin Gold", quantity: 100, currentQuantity: 80))
        setup.insert(CachedStoredReagent(serverID: 56, reagentName: "Trypsin Gold", storageObjectName: "Shelf B", quantity: 100, currentQuantity: 80))
        try setup.save()

        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let service = InventorySyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" })
        try await service.refetchReagents()
        try await service.refetchStoredReagents()

        let context = ModelContext(container)
        #expect(try context.fetch(FetchDescriptor<CachedReagent>()).first?.missingSince != nil)
        let stored = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<CachedStoredReagent>()).compactMap { item in item.serverID.map { ($0, item) } })
        #expect(stored[55]?.missingSince != nil)
        #expect(stored[55]?.reagentName == "Trypsin Gold")
        #expect(stored[56]?.missingSince == nil)
        #expect(stored[56]?.storageObjectName == "Freezer C")
    }
}
