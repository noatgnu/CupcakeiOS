import Foundation
import SwiftData
import Testing

@testable import CupcakeModels
@testable import CupcakeNetworking
@testable import CupcakeSync

private func makeBookingContainer() throws -> ModelContainer {
    let schema = Schema([CachedStepAnnotation.self, CachedInstrumentUsage.self, CachedInstrument.self, CachedRecordAuthor.self, CachedSessionAnnotationMetadataLink.self])
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    return try ModelContainer(for: schema, configurations: [configuration])
}

private func bookingResponse(_ request: URLRequest, status: Int, json: String) -> (HTTPURLResponse, Data) {
    (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
}

private final class RequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String] = []

    func append(_ entry: String) {
        lock.lock()
        entries.append(entry)
        lock.unlock()
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }
}

extension SyncServiceTests {
    @Test("Opening a session links booking notes made elsewhere to their usage, and leaves linked and unlinkable notes alone")
    func bookingNotesGetLinkedToTheirUsage() async throws {
        let log = RequestLog()
        StubURLProtocol.handler = { request in
            let url = request.url!.absoluteString
            log.append(url)
            if url.contains("instrument-usage-step-annotations/?step_annotation=61") {
                return bookingResponse(request, status: 200, json: #"{"count":1,"next":null,"previous":null,"results":[{"id":5,"step_annotation":61,"instrument_usage":70}]}"#)
            }
            if url.contains("instrument-usage-step-annotations/?") {
                return bookingResponse(request, status: 200, json: #"{"count":0,"next":null,"previous":null,"results":[]}"#)
            }
            if url.hasSuffix("instruments/4/") {
                return bookingResponse(request, status: 200, json: #"{"id":4,"instrument_name":"Retired Q Exactive","instrument_description":null,"enabled":true,"accepts_bookings":true,"allow_overlapping_bookings":false,"maintenance_overdue":false}"#)
            }
            if url.hasSuffix("instrument-usage/70/") {
                return bookingResponse(request, status: 200, json: #"{"id":70,"instrument":4,"instrument_name":"Retired Q Exactive","time_started":"2026-12-20T09:00:00Z","time_ended":"2026-12-20T11:00:00Z","usage_hours":null,"description":"LC-MS run","approved":true,"maintenance":false,"user":3,"user_username":"testuser"}"#)
            }
            return bookingResponse(request, status: 500, json: "{}")
        }

        let container = try makeBookingContainer()
        let sessionClientID = UUID()
        let otherSessionClientID = UUID()
        let stepClientID = UUID()
        let setup = ModelContext(container)
        setup.insert(CachedStepAnnotation(serverID: 61, sessionClientID: sessionClientID, stepClientID: stepClientID, annotationText: "Instrument booking: Retired Q Exactive", annotationType: "booking"))
        setup.insert(CachedStepAnnotation(serverID: 62, sessionClientID: sessionClientID, stepClientID: stepClientID, annotationText: "Instrument booking: Exploris 480", annotationType: "booking", instrumentUsageServerID: 71))
        setup.insert(CachedStepAnnotation(serverID: 63, sessionClientID: sessionClientID, stepClientID: stepClientID, annotationText: "Instrument booking: Orbitrap", annotationType: "booking"))
        setup.insert(CachedStepAnnotation(serverID: 64, sessionClientID: sessionClientID, stepClientID: stepClientID, annotationText: "Gradient looked fine"))
        setup.insert(CachedStepAnnotation(serverID: 65, sessionClientID: otherSessionClientID, stepClientID: stepClientID, annotationText: "Instrument booking: Orbitrap", annotationType: "booking"))
        try setup.save()

        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let annotations = StepAnnotationSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" })
        let instruments = InstrumentSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" })
        let usages = try await annotations.linkBookingAnnotations(sessionClientID: sessionClientID)
        try await instruments.cacheInstrumentUsage(usages)

        let context = ModelContext(container)
        let byID = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<CachedStepAnnotation>()).compactMap { annotation in
            annotation.serverID.map { ($0, annotation) }
        })
        #expect(byID[61]?.instrumentUsageServerID == 70)
        #expect(byID[62]?.instrumentUsageServerID == 71)
        #expect(byID[63]?.instrumentUsageServerID == nil)
        #expect(byID[65]?.instrumentUsageServerID == nil)
        let cachedUsages = try context.fetch(FetchDescriptor<CachedInstrumentUsage>())
        #expect(cachedUsages.map(\.serverID) == [70])
        #expect(cachedUsages.first?.instrumentServerID == 4)
        #expect(Set(log.all) == [
            "https://example.test/api/v1/instrument-usage-step-annotations/?step_annotation=61",
            "https://example.test/api/v1/instrument-usage-step-annotations/?step_annotation=63",
            "https://example.test/api/v1/instrument-usage/70/",
            "https://example.test/api/v1/instruments/4/"
        ])
        #expect(try context.fetch(FetchDescriptor<CachedInstrument>()).map(\.instrumentName) == ["Retired Q Exactive"])
    }

    @Test("Refreshing a job links its bookings made elsewhere and caches each booking and its instrument")
    func jobBookingsGetLinkedToTheirUsage() async throws {
        let log = RequestLog()
        StubURLProtocol.handler = { request in
            let url = request.url!.absoluteString
            log.append(url)
            if url.contains("instrument-job-annotations/?") {
                return bookingResponse(request, status: 200, json: #"{"count":2,"next":null,"previous":null,"results":[{"id":81,"instrument_job":12,"annotation_text":"Instrument booking for Retired Q Exactive","annotation_type":"booking","role":"user","order":0},{"id":82,"instrument_job":12,"annotation_text":"Instrument booking for Exploris 480","annotation_type":"booking","role":"user","order":1}]}"#)
            }
            if url.contains("instrument-usage-job-annotations/?instrument_job_annotation=81") {
                return bookingResponse(request, status: 200, json: #"{"count":1,"next":null,"previous":null,"results":[{"id":9,"instrument_job_annotation":81,"instrument_usage":70}]}"#)
            }
            if url.hasSuffix("instruments/4/") {
                return bookingResponse(request, status: 200, json: #"{"id":4,"instrument_name":"Retired Q Exactive","instrument_description":null,"enabled":true,"accepts_bookings":true,"allow_overlapping_bookings":false,"maintenance_overdue":false}"#)
            }
            if url.hasSuffix("instrument-usage/70/") {
                return bookingResponse(request, status: 200, json: #"{"id":70,"instrument":4,"instrument_name":"Retired Q Exactive","time_started":"2026-12-20T09:00:00Z","time_ended":null,"usage_hours":null,"description":"LC-MS run","approved":true,"maintenance":false,"user":3,"user_username":"testuser"}"#)
            }
            return bookingResponse(request, status: 500, json: "{}")
        }

        let schema = Schema([CachedInstrumentJobAnnotation.self, CachedInstrumentUsage.self, CachedInstrument.self, CachedRecordAuthor.self, CachedSessionAnnotationMetadataLink.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let jobClientID = UUID()
        let setup = ModelContext(container)
        setup.insert(CachedInstrumentJobAnnotation(serverID: 82, instrumentJobClientID: jobClientID, annotationText: "Instrument booking for Exploris 480", annotationType: "booking", order: 1, instrumentUsageServerID: 71))
        try setup.save()

        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let instruments = InstrumentSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" })
        let service = InstrumentJobAnnotationSyncService(
            modelContainer: container,
            apiClient: apiClient,
            deviceToken: { "test-token" },
            instrumentJobSync: InstrumentJobSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" }),
            instrumentSync: instruments
        )
        try await service.refetchAnnotations(jobServerID: 12, jobClientID: jobClientID)

        let context = ModelContext(container)
        let byID = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<CachedInstrumentJobAnnotation>()).map { ($0.serverID, $0) })
        #expect(byID[81]?.instrumentUsageServerID == 70)
        #expect(byID[82]?.instrumentUsageServerID == 71)
        #expect(try context.fetch(FetchDescriptor<CachedInstrumentUsage>()).map(\.instrumentServerID) == [4])
        #expect(try context.fetch(FetchDescriptor<CachedInstrument>()).map(\.instrumentName) == ["Retired Q Exactive"])
        #expect(!log.all.contains { $0.contains("instrument_job_annotation=82") })
    }
}
