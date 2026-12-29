import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData

public actor InstrumentJobAnnotationSyncService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?
    private let instrumentJobSync: InstrumentJobSyncService
    private let instrumentSync: InstrumentSyncService?
    private let store: InstrumentJobAnnotationStore

    public init(
        modelContainer: ModelContainer,
        apiClient: APIClient,
        deviceToken: @escaping @Sendable () -> String?,
        instrumentJobSync: InstrumentJobSyncService,
        instrumentSync: InstrumentSyncService? = nil
    ) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
        self.instrumentJobSync = instrumentJobSync
        self.instrumentSync = instrumentSync
        self.store = InstrumentJobAnnotationStore(modelContainer: modelContainer)
    }

    public func refetchAnnotations(jobServerID: Int64, jobClientID: UUID) async throws {
        guard let token = deviceToken() else { return }
        let authorization = "DeviceToken \(token)"
        try await apiClient.fetchAllPages(
            path: "instrument-job-annotations/",
            query: [URLQueryItem(name: "instrument_job", value: String(jobServerID))],
            authorizationHeader: authorization
        ) { (dtos: [InstrumentJobAnnotationDTO]) in
            try await store.upsert(dtos, jobClientID: jobClientID)
        }
        try await linkBookings(jobClientID: jobClientID, authorization: authorization)
    }

    private func linkBookings(jobClientID: UUID, authorization: String) async throws {
        var usages: [InstrumentUsageDTO] = []
        for annotationServerID in try await store.unlinkedBookingServerIDs(jobClientID: jobClientID) {
            do {
                let page: PaginatedResponse<InstrumentUsageJobAnnotationDTO> = try await apiClient.get(
                    "instrument-usage-job-annotations/",
                    query: [URLQueryItem(name: "instrument_job_annotation", value: String(annotationServerID))],
                    authorizationHeader: authorization
                )
                guard let link = page.results.first else { continue }
                let usage: InstrumentUsageDTO = try await apiClient.get(
                    "instrument-usage/\(link.instrumentUsage)/",
                    authorizationHeader: authorization
                )
                try await store.linkInstrumentUsage(annotationServerID: annotationServerID, usageServerID: usage.id)
                usages.append(usage)
            } catch APIError.transport {
                break
            } catch {
                continue
            }
        }
        try await instrumentSync?.cacheInstrumentUsage(usages)
    }

    @discardableResult
    public func createBookingAnnotation(
        jobServerID: Int64,
        jobClientID: UUID,
        instrumentServerID: Int64,
        instrumentName: String,
        timeStarted: String,
        timeEnded: String?,
        usageDescription: String
    ) async throws -> MetadataTableDTO? {
        guard let token = deviceToken() else {
            throw InstrumentJobAnnotationSyncError.noDeviceToken
        }
        let authorization = "DeviceToken \(token)"

        try await instrumentJobSync.updateInstrument(jobServerID: jobServerID, instrumentServerID: instrumentServerID)

        let usage: InstrumentUsageDTO = try await apiClient.send(
            "instrument-usage/",
            method: .post,
            body: CreateInstrumentUsageRequest(
                instrument: instrumentServerID,
                timeStarted: timeStarted,
                timeEnded: timeEnded,
                description: usageDescription,
                maintenance: false
            ),
            authorizationHeader: authorization
        )

        let annotationText = "Instrument booking for \(instrumentName)"
        let annotation: InstrumentJobAnnotationDTO = try await apiClient.send(
            "instrument-job-annotations/",
            method: .post,
            body: CreateInstrumentJobAnnotationRequest(
                instrumentJob: jobServerID,
                annotationData: AnnotationDataRequest(annotationType: "booking", annotation: annotationText)
            ),
            authorizationHeader: authorization
        )

        _ = try await apiClient.send(
            "instrument-usage-job-annotations/",
            method: .post,
            body: CreateInstrumentUsageJobAnnotationRequest(instrumentJobAnnotation: annotation.id, instrumentUsage: usage.id),
            authorizationHeader: authorization
        ) as InstrumentUsageJobAnnotationDTO

        try await store.upsertSingle(annotation, jobClientID: jobClientID, instrumentUsageServerID: usage.id)
        try? await instrumentSync?.cacheInstrumentUsage([usage])

        return try await instrumentJobSync.refreshMetadataTable(jobServerID: jobServerID, jobClientID: jobClientID)
    }
}

public enum InstrumentJobAnnotationSyncError: Error {
    case noDeviceToken
}

@ModelActor
actor InstrumentJobAnnotationStore {
    func upsert(_ dtos: [InstrumentJobAnnotationDTO], jobClientID: UUID) throws {
        let booking = "booking"
        let stale = try modelContext.fetch(FetchDescriptor<CachedInstrumentJobAnnotation>(
            predicate: #Predicate { $0.instrumentJobClientID == jobClientID && $0.annotationType != booking }
        ))
        for row in stale {
            modelContext.delete(row)
        }
        for dto in dtos where dto.annotationType == booking {
            upsert(dto, jobClientID: jobClientID, instrumentUsageServerID: nil)
        }
        try modelContext.save()
    }

    func unlinkedBookingServerIDs(jobClientID: UUID) throws -> [Int64] {
        let booking = "booking"
        return try modelContext.fetch(FetchDescriptor<CachedInstrumentJobAnnotation>(
            predicate: #Predicate {
                $0.instrumentJobClientID == jobClientID && $0.annotationType == booking && $0.instrumentUsageServerID == nil
            }
        )).map(\.serverID)
    }

    func linkInstrumentUsage(annotationServerID: Int64, usageServerID: Int64) throws {
        let annotation = try modelContext.fetch(
            FetchDescriptor<CachedInstrumentJobAnnotation>(predicate: #Predicate { $0.serverID == annotationServerID })
        ).first
        annotation?.instrumentUsageServerID = usageServerID
        try modelContext.save()
    }

    func upsertSingle(_ dto: InstrumentJobAnnotationDTO, jobClientID: UUID, instrumentUsageServerID: Int64?) throws {
        upsert(dto, jobClientID: jobClientID, instrumentUsageServerID: instrumentUsageServerID)
        try modelContext.save()
    }

    private func upsert(_ dto: InstrumentJobAnnotationDTO, jobClientID: UUID, instrumentUsageServerID: Int64?) {
        let annotationServerID = dto.id
        let existing = try? modelContext.fetch(
            FetchDescriptor<CachedInstrumentJobAnnotation>(predicate: #Predicate { $0.serverID == annotationServerID })
        )
        let annotation = existing?.first ?? {
            let created = CachedInstrumentJobAnnotation(serverID: dto.id, instrumentJobClientID: jobClientID)
            modelContext.insert(created)
            return created
        }()
        annotation.annotationText = dto.annotationText
        annotation.annotationType = dto.annotationType
        annotation.role = dto.role
        annotation.order = dto.order
        if let instrumentUsageServerID {
            annotation.instrumentUsageServerID = instrumentUsageServerID
        }
    }
}
