import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData

public struct RejectedOutboxEntry: Sendable, Identifiable, Equatable {
    public let id: UUID
    public let operationType: String
    public let relatedClientID: UUID
    public let reason: String
    public let createdAt: Date
}

public enum OutboxOutcome: Sendable, Equatable {
    case sent
    case waiting(String?)
    case rejected(String)
}

public enum AttachLocalSDRFEvent: Sendable {
    case succeeded(
        documentID: String,
        jobClientID: UUID,
        jobServerID: Int64,
        jobName: String,
        tableServerID: Int64,
        uploadedTSV: String,
        uploadedSnapshotVersion: Int,
        columns: [MetadataColumnDTO]
    )
    case failedToSyncIssues(
        documentID: String,
        jobClientID: UUID,
        reason: String
    )
    case requeued(
        documentID: String,
        jobClientID: UUID,
        jobName: String,
        outboxEntryID: UUID,
        snapshotVersion: Int
    )
    case discarded(
        documentID: String,
        jobClientID: UUID
    )
}

public enum AttachLocalSDRFFollowUp: Sendable, Equatable {
    case none
    case reupload(tsvSnapshot: String, snapshotVersion: Int, sampleCount: Int)
}

public enum AttachLocalSDRFError: Error, LocalizedError {
    case jobDeleted
    case serviceUnavailable
    case serverTableHasData

    public var errorDescription: String? {
        switch self {
        case .jobDeleted:
            return "The target job was deleted."
        case .serviceUnavailable:
            return "Metadata table sync service is unavailable."
        case .serverTableHasData:
            return "This job already has a metadata table on the server. Retry replaces it with this file; Discard keeps the server table."
        }
    }
}

public actor OutboxService {
    public static let parentRejectedReason = "Parent change was rejected"
    public static let stillProcessingReason = "The server is still saving an earlier copy of this change. It is checked again on the next sync."
    public static let unavailableReason = "What this change belongs to is no longer available to you. It may have been deleted, or you may no longer have access to it."
    public static let metadataConflictReason = "This metadata column changed on the server since your last sync. Choose Keep Mine to overwrite the server, or Use Server to drop this local edit."
    static let unavailableHTTPStatuses: Set<Int> = [403, 404, 410]
    static let maxAttachReuploads = 3
    static let permanentHTTPStatuses: Set<Int> = [400, 403, 404, 410, 422]
    static let conflictHTTPStatus: Int = 409
    static let metadataValueOperations: Set<String> = [
        OutboxOperationType.updateMetadataColumnValue.rawValue,
        OutboxOperationType.bulkUpdateMetadataColumnValues.rawValue,
    ]

    private let protocolSync: ProtocolSyncService
    private let sessionSync: SessionSyncService
    private let stepReagentSync: StepReagentSyncService
    private let stepAnnotationSync: StepAnnotationSyncService
    private let sessionAnnotationSync: SessionAnnotationSyncService
    private let inventorySync: InventorySyncService
    private let instrumentSync: InstrumentSyncService
    private let projectSync: ProjectSyncService
    private let instrumentJobSync: InstrumentJobSyncService
    private let timeKeeperSync: TimeKeeperSyncService?
    private let favouriteMetadataOptionSync: FavouriteMetadataOptionSyncService?
    private let metadataColumnSync: MetadataColumnSyncService?
    private let metadataTableSync: MetadataTableSyncService?
    private let transcriptionTermSync: TranscriptionTermSyncService?
    private let instrumentJobNoteSync: InstrumentJobNoteSyncService?
    private let onAttachLocalSDRFEvent: (@Sendable (AttachLocalSDRFEvent) async -> AttachLocalSDRFFollowUp)?
    private let holdsAttachLocalSDRF: Bool
    private let store: OutboxStore

    public init(
        modelContainer: ModelContainer,
        protocolSync: ProtocolSyncService,
        sessionSync: SessionSyncService,
        stepReagentSync: StepReagentSyncService,
        stepAnnotationSync: StepAnnotationSyncService,
        sessionAnnotationSync: SessionAnnotationSyncService,
        inventorySync: InventorySyncService,
        instrumentSync: InstrumentSyncService,
        projectSync: ProjectSyncService,
        instrumentJobSync: InstrumentJobSyncService,
        timeKeeperSync: TimeKeeperSyncService? = nil,
        favouriteMetadataOptionSync: FavouriteMetadataOptionSyncService? = nil,
        metadataColumnSync: MetadataColumnSyncService? = nil,
        metadataTableSync: MetadataTableSyncService? = nil,
        transcriptionTermSync: TranscriptionTermSyncService? = nil,
        instrumentJobNoteSync: InstrumentJobNoteSyncService? = nil,
        onAttachLocalSDRFEvent: (@Sendable (AttachLocalSDRFEvent) async -> AttachLocalSDRFFollowUp)? = nil,
        holdsAttachLocalSDRF: Bool = false
    ) {
        self.protocolSync = protocolSync
        self.sessionSync = sessionSync
        self.stepReagentSync = stepReagentSync
        self.stepAnnotationSync = stepAnnotationSync
        self.sessionAnnotationSync = sessionAnnotationSync
        self.inventorySync = inventorySync
        self.instrumentSync = instrumentSync
        self.projectSync = projectSync
        self.instrumentJobSync = instrumentJobSync
        self.timeKeeperSync = timeKeeperSync
        self.favouriteMetadataOptionSync = favouriteMetadataOptionSync
        self.metadataColumnSync = metadataColumnSync
        self.metadataTableSync = metadataTableSync
        self.transcriptionTermSync = transcriptionTermSync
        self.instrumentJobNoteSync = instrumentJobNoteSync
        self.onAttachLocalSDRFEvent = onAttachLocalSDRFEvent
        self.holdsAttachLocalSDRF = holdsAttachLocalSDRF
        self.store = OutboxStore(modelContainer: modelContainer)
    }

    public func enqueueCreateProtocol(clientID: UUID, title: String, description: String?, enabled: Bool) async throws {
        let payload = CreateProtocolPayload(title: title, description: description, enabled: enabled)
        let data = try JSONEncoder().encode(payload)
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createProtocol.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateSection(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createSection.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateStep(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createStep.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateSession(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createSession.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateStepReagent(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createStepReagent.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateTextAnnotation(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createTextAnnotation.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateStoredReagent(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createStoredReagent.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueUpdateStoredReagent(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.updateStoredReagent.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueDeleteStoredReagent(clientID: UUID, serverID: Int64) async throws {
        let payload = DeleteStoredReagentPayload(serverID: serverID)
        let data = try JSONEncoder().encode(payload)
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.deleteStoredReagent.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateReagentAction(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createReagentAction.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateInstrumentUsage(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createInstrumentUsage.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateProject(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createProject.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateInstrumentJob(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createInstrumentJob.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateStepAudioAnnotation(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createStepAudioAnnotation.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueUpdateStepAnnotationTranscription(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.updateStepAnnotationTranscription.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueRequestStepAnnotationTranscription(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.requestStepAnnotationTranscription.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueUpdateSessionAnnotationTranscription(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.updateSessionAnnotationTranscription.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueRequestSessionAnnotationTranscription(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.requestSessionAnnotationTranscription.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateSessionAudioAnnotation(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createSessionAudioAnnotation.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateStepImageAnnotation(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createStepImageAnnotation.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateSessionImageAnnotation(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createSessionImageAnnotation.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateStepVideoAnnotation(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createStepVideoAnnotation.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateSessionVideoAnnotation(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createSessionVideoAnnotation.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateStepSketchAnnotation(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createStepSketchAnnotation.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateSessionSketchAnnotation(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createSessionSketchAnnotation.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueTimeKeeperAction(clientID: UUID, action: TimeKeeperActionKind) async throws {
        let payload = TimeKeeperActionPayload(action: action)
        let data = try JSONEncoder().encode(payload)
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.syncTimeKeeperAction.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateFavouriteMetadataOption(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createFavouriteMetadataOption.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueCreateTranscriptionTerm(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createTranscriptionTerm.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueUpdateTranscriptionTerm(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.updateTranscriptionTerm.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueDeleteTranscriptionTerm(clientID: UUID, serverID: Int64) async throws {
        let data = try JSONEncoder().encode(DeleteTranscriptionTermPayload(serverID: serverID))
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.deleteTranscriptionTerm.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueDeleteFavouriteMetadataOption(clientID: UUID, serverID: Int64) async throws {
        let payload = DeleteFavouriteMetadataOptionPayload(serverID: serverID)
        let data = try JSONEncoder().encode(payload)
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.deleteFavouriteMetadataOption.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueUpdateMetadataColumnValue(
        columnServerID: Int64,
        tableServerID: Int64? = nil,
        value: String,
        sampleIndices: [Int]? = nil,
        valueType: ColumnValueUpdateType = .default,
        expectedUpdatedAt: String? = nil
    ) async throws {
        let payload = UpdateMetadataColumnValuePayload(
            columnServerID: columnServerID,
            tableServerID: tableServerID,
            value: value,
            sampleIndices: sampleIndices,
            valueType: valueType.rawValue,
            expectedUpdatedAt: expectedUpdatedAt
        )
        try await store.enqueueOrMergeMetadataColumnValue(payload)
    }

    public func enqueueBulkUpdateMetadataColumnValues(
        columnServerID: Int64,
        tableServerID: Int64? = nil,
        updates: [BulkSampleValueUpdate],
        expectedUpdatedAt: String? = nil
    ) async throws {
        guard !updates.isEmpty else { return }
        let merged = BulkUpdateMetadataColumnValuesPayload.mergedUpdates(existing: [], incoming: updates)
        let payload = BulkUpdateMetadataColumnValuesPayload(
            columnServerID: columnServerID,
            tableServerID: tableServerID,
            updates: merged,
            expectedUpdatedAt: expectedUpdatedAt
        )
        try await store.enqueueOrMergeBulkMetadataColumnValues(payload)
    }

    public func keepLocalMetadataConflict(entryID: UUID) async throws {
        try await store.requeueConflictWithoutVersionCheck(entryID)
    }

    public func useServerForMetadataConflict(entryID: UUID) async throws {
        guard let entry = try await store.snapshot(for: entryID) else { return }
        let target = Self.metadataTarget(for: entry)
        var resolvedTableID = target?.tableServerID
        if resolvedTableID == nil, let columnID = target?.columnServerID {
            resolvedTableID = try await metadataColumnSync?.cachedTableServerID(forColumnServerID: columnID)
        }
        if let tableID = resolvedTableID, tableID > 0 {
            try await metadataColumnSync?.refreshTableColumnsFromServer(tableServerID: tableID)
        }
        try await store.delete(entryID)
    }

    private static func metadataTarget(for entry: OutboxEntrySnapshot) -> (columnServerID: Int64, tableServerID: Int64?)? {
        guard let op = OutboxOperationType(rawValue: entry.operationType) else { return nil }
        switch op {
        case .bulkUpdateMetadataColumnValues:
            guard let payload = try? JSONDecoder().decode(BulkUpdateMetadataColumnValuesPayload.self, from: entry.payloadJSON) else {
                return nil
            }
            return (payload.columnServerID, payload.tableServerID)
        case .updateMetadataColumnValue:
            guard let payload = try? JSONDecoder().decode(UpdateMetadataColumnValuePayload.self, from: entry.payloadJSON) else {
                return nil
            }
            return (payload.columnServerID, payload.tableServerID)
        default:
            return nil
        }
    }

    @discardableResult
    public func enqueueAttachLocalSDRFToJob(_ payload: AttachLocalSDRFToJobPayload) async throws -> UUID {
        try await store.enqueueOrUpdateAttachLocalSDRFToJob(payload)
    }

    public func updateQueuedAttachLocalSDRFSnapshot(
        jobClientID: UUID,
        tsvSnapshot: String,
        snapshotVersion: Int,
        sampleCount: Int
    ) async throws {
        try await store.updateQueuedAttachLocalSDRFSnapshot(
            jobClientID: jobClientID,
            tsvSnapshot: tsvSnapshot,
            snapshotVersion: snapshotVersion,
            sampleCount: sampleCount
        )
    }

    public func pendingAttachLocalSDRFPayload(forJobClientID jobClientID: UUID) async throws -> (entryID: UUID, payload: AttachLocalSDRFToJobPayload)? {
        try await store.pendingAttachLocalSDRFPayload(forJobClientID: jobClientID)
    }

    public func enqueueAddMetadataColumn(
        tableServerID: Int64,
        columnData: AddColumnDataRequest,
        localColumnServerID: Int64? = nil
    ) async throws {
        let payload = AddMetadataColumnPayload(
            tableServerID: tableServerID,
            name: columnData.name,
            type: columnData.type,
            ontologyType: columnData.ontologyType,
            value: columnData.value,
            localColumnServerID: localColumnServerID
        )
        let data = try JSONEncoder().encode(payload)
        try await store.enqueue(OutboxEntry(
            operationType: OutboxOperationType.addMetadataColumn.rawValue,
            payloadJSON: data,
            relatedClientID: UUID()
        ))
    }

    public func enqueueCreateSessionTextAnnotation(clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: OutboxOperationType.createSessionTextAnnotation.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func enqueueSetSessionAnnotationMetadataValue(annotationClientID: UUID, columnName: String, value: String) async throws {
        let data = try JSONEncoder().encode(SetSessionAnnotationMetadataValuePayload(columnName: columnName, value: value))
        try await store.enqueue(OutboxEntry(
            operationType: OutboxOperationType.setSessionAnnotationMetadataValue.rawValue,
            payloadJSON: data,
            relatedClientID: annotationClientID
        ))
    }

    public func enqueueCreateInstrumentJobTextNote(clientID: UUID) async throws {
        try await enqueueEmpty(.createInstrumentJobTextNote, clientID: clientID)
    }

    public func enqueueCreateInstrumentJobFileNote(clientID: UUID) async throws {
        try await enqueueEmpty(.createInstrumentJobFileNote, clientID: clientID)
    }

    public func enqueueUpdateInstrumentJobNoteTranscription(clientID: UUID) async throws {
        try await enqueueEmpty(.updateInstrumentJobNoteTranscription, clientID: clientID)
    }

    public func enqueueRequestInstrumentJobNoteTranscription(clientID: UUID) async throws {
        try await enqueueEmpty(.requestInstrumentJobNoteTranscription, clientID: clientID)
    }

    private func enqueueEmpty(_ type: OutboxOperationType, clientID: UUID) async throws {
        let data = try JSONEncoder().encode(EmptyOutboxPayload())
        try await store.enqueue(OutboxEntry(operationType: type.rawValue, payloadJSON: data, relatedClientID: clientID))
    }

    public func hasPendingEntries(relatedClientID: UUID) async throws -> Bool {
        try await store.hasPending(relatedClientID: relatedClientID)
    }

    public func enqueueUpdateStorageObjectAccess(serverID: Int64) async throws {
        let payload = UpdateStorageObjectAccessPayload(serverID: serverID)
        let data = try JSONEncoder().encode(payload)
        try await store.enqueue(OutboxEntry(
            operationType: OutboxOperationType.updateStorageObjectAccess.rawValue,
            payloadJSON: data,
            relatedClientID: UUID()
        ))
    }

    public func rejectedEntries() async throws -> [RejectedOutboxEntry] {
        try await store.fetchRejected()
    }

    public func retry(entryID: UUID) async throws {
        if let entry = try await store.snapshot(for: entryID),
           entry.operationType == OutboxOperationType.attachLocalSdrfToJob.rawValue,
           let payload = try? JSONDecoder().decode(AttachLocalSDRFToJobPayload.self, from: entry.payloadJSON) {
            try await store.requeue(entryID)
            _ = await onAttachLocalSDRFEvent?(.requeued(
                documentID: payload.documentID,
                jobClientID: payload.jobClientID,
                jobName: payload.jobName,
                outboxEntryID: entryID,
                snapshotVersion: payload.snapshotVersion
            ))
            return
        }
        try await store.requeue(entryID)
    }

    public func retryAllRejected() async throws {
        for entry in try await store.fetchRejected() {
            try await retry(entryID: entry.id)
        }
    }

    public func discard(entryID: UUID) async throws {
        let attachPayload: AttachLocalSDRFToJobPayload?
        if let entry = try await store.snapshot(for: entryID),
           entry.operationType == OutboxOperationType.attachLocalSdrfToJob.rawValue {
            attachPayload = try? JSONDecoder().decode(AttachLocalSDRFToJobPayload.self, from: entry.payloadJSON)
        } else {
            attachPayload = nil
        }
        try await store.delete(entryID)
        if let attachPayload {
            _ = await onAttachLocalSDRFEvent?(.discarded(
                documentID: attachPayload.documentID,
                jobClientID: attachPayload.jobClientID
            ))
        }
    }

    public func discardEntries(relatedClientID: UUID) async throws {
        try await store.deleteEntries(relatedClientID: relatedClientID)
    }

    public func replayPending(onProgress: (@MainActor @Sendable (SyncProgress) -> Void)? = nil) async {
        let entries = (try? await store.fetchPending()) ?? []
        var remappedColumnIDs: [Int64: Int64] = [:]
        for snapshot in entries {
            var entry = snapshot
            if Self.metadataValueOperations.contains(snapshot.operationType)
                || snapshot.operationType == OutboxOperationType.attachLocalSdrfToJob.rawValue {
                guard let current = try? await store.snapshot(for: snapshot.id) else { continue }
                entry = current
            }
            if let operationType = OutboxOperationType(rawValue: entry.operationType) {
                await onProgress?(SyncProgress(direction: .push, label: "Pushing \(operationType.pushDisplayLabel)…"))
            }
            do {
                try await IdempotencyKey.$current.withValue(entry.id.uuidString.lowercased()) {
                    try await replay(entry, remappedColumnIDs: &remappedColumnIDs)
                }
                try? await store.delete(entry.id)
            } catch let error as APIError {
                if case .transport = error {
                    try? await store.recordRetry(entry.id, error: error.userFacingMessage)
                } else if error.isIdempotentRequestInProgress {
                    try? await store.recordRetry(entry.id, error: Self.stillProcessingReason)
                } else if case let .http(status, _) = error,
                          status == Self.conflictHTTPStatus,
                          entry.operationType == OutboxOperationType.updateMetadataColumnValue.rawValue
                              || entry.operationType == OutboxOperationType.bulkUpdateMetadataColumnValues.rawValue {
                    try? await store.markConflict(entry.id, error: Self.metadataConflictReason)
                } else if case let .http(status, _) = error, Self.unavailableHTTPStatuses.contains(status) {
                    let reason = entry.operationType == OutboxOperationType.attachLocalSdrfToJob.rawValue
                        ? (status == 403 ? "You do not have permission to attach metadata to this job." : "The target job or metadata table was deleted on the server.")
                        : Self.unavailableReason
                    try? await store.markRejected(entry.id, error: reason)
                    await notifyAttachFailureIfNeeded(entry: entry, reason: reason)
                } else if case let .http(status, _) = error, Self.permanentHTTPStatuses.contains(status) {
                    try? await store.markRejected(entry.id, error: error.userFacingMessage)
                    await notifyAttachFailureIfNeeded(entry: entry, reason: error.userFacingMessage)
                } else if entry.operationType == OutboxOperationType.attachLocalSdrfToJob.rawValue {
                    try? await store.recordRetry(entry.id, error: error.userFacingMessage)
                } else {
                    try? await store.markFailed(entry.id, error: error.userFacingMessage)
                }
            } catch let error as AttachLocalSDRFError {
                let reason = error.localizedDescription
                try? await store.markRejected(entry.id, error: reason)
                await notifyAttachFailureIfNeeded(entry: entry, reason: reason)
            } catch SyncDependencyError.parentNotSynced {
                if (try? await store.hasRejectedParent(operationType: entry.operationType, relatedClientID: entry.relatedClientID)) == true {
                    try? await store.markRejected(entry.id, error: Self.parentRejectedReason)
                    await notifyAttachFailureIfNeeded(entry: entry, reason: Self.parentRejectedReason)
                } else {
                    try? await store.recordRetry(entry.id, error: "Waiting for its parent to sync first")
                }
            } catch {
                if entry.operationType == OutboxOperationType.attachLocalSdrfToJob.rawValue {
                    try? await store.markRejected(entry.id, error: error.userFacingMessage)
                    await notifyAttachFailureIfNeeded(entry: entry, reason: error.userFacingMessage)
                } else {
                    try? await store.markFailed(entry.id, error: error.userFacingMessage)
                }
            }
        }
    }

    public func outcomes(for ids: [UUID]) async throws -> [UUID: OutboxOutcome] {
        let states = try await store.states(for: ids)
        var result: [UUID: OutboxOutcome] = [:]
        for id in ids {
            guard let state = states[id] else {
                result[id] = .sent
                continue
            }
            result[id] = (state.status == OutboxEntryStatus.rejected.rawValue || state.status == OutboxEntryStatus.conflict.rawValue)
                ? .rejected(state.lastError ?? "")
                : .waiting(state.lastError)
        }
        return result
    }

    private func replay(_ entry: OutboxEntrySnapshot, remappedColumnIDs: inout [Int64: Int64]) async throws {
        guard let operationType = OutboxOperationType(rawValue: entry.operationType) else { return }
        switch operationType {
        case .createProtocol:
            try await protocolSync.syncLocallyCreatedProtocol(clientID: entry.relatedClientID)
        case .createSection:
            try await protocolSync.syncLocallyCreatedSection(clientID: entry.relatedClientID)
        case .createStep:
            try await protocolSync.syncLocallyCreatedStep(clientID: entry.relatedClientID)
        case .createSession:
            try await sessionSync.syncLocallyCreatedSession(clientID: entry.relatedClientID)
        case .createStepReagent:
            try await stepReagentSync.syncLocallyCreatedStepReagent(clientID: entry.relatedClientID)
        case .createTextAnnotation:
            try await stepAnnotationSync.syncLocallyCreatedTextAnnotation(clientID: entry.relatedClientID)
        case .createStoredReagent:
            try await inventorySync.syncLocallyCreatedStoredReagent(clientID: entry.relatedClientID)
        case .updateStoredReagent:
            try await inventorySync.syncLocallyUpdatedStoredReagent(clientID: entry.relatedClientID)
        case .deleteStoredReagent:
            let payload = try JSONDecoder().decode(DeleteStoredReagentPayload.self, from: entry.payloadJSON)
            try await inventorySync.deleteStoredReagent(serverID: payload.serverID)
        case .createReagentAction:
            try await inventorySync.syncLocallyCreatedReagentAction(clientID: entry.relatedClientID)
        case .createInstrumentUsage:
            try await instrumentSync.syncLocallyCreatedInstrumentUsage(clientID: entry.relatedClientID)
        case .createProject:
            try await projectSync.syncLocallyCreatedProject(clientID: entry.relatedClientID)
        case .createInstrumentJob:
            try await instrumentJobSync.syncLocallyCreatedInstrumentJob(clientID: entry.relatedClientID)
        case .createStepAudioAnnotation:
            try await stepAnnotationSync.syncLocallyCreatedAudioAnnotation(clientID: entry.relatedClientID)
        case .createSessionAudioAnnotation:
            try await sessionAnnotationSync.syncLocallyCreatedAudioAnnotation(clientID: entry.relatedClientID)
        case .createStepImageAnnotation:
            try await stepAnnotationSync.syncLocallyCreatedImageAnnotation(clientID: entry.relatedClientID)
        case .createSessionImageAnnotation:
            try await sessionAnnotationSync.syncLocallyCreatedImageAnnotation(clientID: entry.relatedClientID)
        case .createStepVideoAnnotation:
            try await stepAnnotationSync.syncLocallyCreatedVideoAnnotation(clientID: entry.relatedClientID)
        case .createSessionVideoAnnotation:
            try await sessionAnnotationSync.syncLocallyCreatedVideoAnnotation(clientID: entry.relatedClientID)
        case .createStepSketchAnnotation:
            try await stepAnnotationSync.syncLocallyCreatedSketchAnnotation(clientID: entry.relatedClientID)
        case .createSessionSketchAnnotation:
            try await sessionAnnotationSync.syncLocallyCreatedSketchAnnotation(clientID: entry.relatedClientID)
        case .syncTimeKeeperAction:
            let payload = try JSONDecoder().decode(TimeKeeperActionPayload.self, from: entry.payloadJSON)
            try await timeKeeperSync?.syncLocalAction(clientID: entry.relatedClientID, action: payload.action)
        case .createFavouriteMetadataOption:
            try await favouriteMetadataOptionSync?.syncLocallyCreatedFavourite(clientID: entry.relatedClientID)
        case .deleteFavouriteMetadataOption:
            let payload = try JSONDecoder().decode(DeleteFavouriteMetadataOptionPayload.self, from: entry.payloadJSON)
            try await favouriteMetadataOptionSync?.deleteFavourite(id: payload.serverID)
        case .updateStepAnnotationTranscription:
            try await stepAnnotationSync.syncLocalTranscription(clientID: entry.relatedClientID)
        case .requestStepAnnotationTranscription:
            try await stepAnnotationSync.syncServerTranscriptionRequest(clientID: entry.relatedClientID)
        case .updateSessionAnnotationTranscription:
            try await sessionAnnotationSync.syncLocalTranscription(clientID: entry.relatedClientID)
        case .requestSessionAnnotationTranscription:
            try await sessionAnnotationSync.syncServerTranscriptionRequest(clientID: entry.relatedClientID)
        case .createTranscriptionTerm:
            try await transcriptionTermSync?.syncLocallyCreatedTerm(clientID: entry.relatedClientID)
        case .updateTranscriptionTerm:
            try await transcriptionTermSync?.syncLocalUpdate(clientID: entry.relatedClientID)
        case .deleteTranscriptionTerm:
            let payload = try JSONDecoder().decode(DeleteTranscriptionTermPayload.self, from: entry.payloadJSON)
            try await transcriptionTermSync?.deleteTerm(serverID: payload.serverID)
        case .updateMetadataColumnValue:
            var payload = try JSONDecoder().decode(UpdateMetadataColumnValuePayload.self, from: entry.payloadJSON)
            if let remappedID = remappedColumnIDs[payload.columnServerID] {
                payload.columnServerID = remappedID
            }
            let newUpdatedAt = try await metadataColumnSync?.syncQueuedColumnValueUpdate(payload: payload)
            try await store.restampMetadataExpectation(
                columnServerID: payload.columnServerID,
                from: payload.expectedUpdatedAt,
                to: newUpdatedAt,
                excluding: entry.id
            )
        case .bulkUpdateMetadataColumnValues:
            var payload = try JSONDecoder().decode(BulkUpdateMetadataColumnValuesPayload.self, from: entry.payloadJSON)
            if let remappedID = remappedColumnIDs[payload.columnServerID] {
                payload.columnServerID = remappedID
            }
            let newUpdatedAt = try await metadataColumnSync?.syncQueuedBulkColumnValues(payload: payload)
            try await store.restampMetadataExpectation(
                columnServerID: payload.columnServerID,
                from: payload.expectedUpdatedAt,
                to: newUpdatedAt,
                excluding: entry.id
            )
        case .addMetadataColumn:
            let payload = try JSONDecoder().decode(AddMetadataColumnPayload.self, from: entry.payloadJSON)
            if let assignedServerID = try await metadataColumnSync?.syncQueuedAddColumn(payload: payload),
               let localColumnServerID = payload.localColumnServerID {
                remappedColumnIDs[localColumnServerID] = assignedServerID
                try? await store.remapMetadataColumnServerID(from: localColumnServerID, to: assignedServerID)
            }
        case .updateStorageObjectAccess:
            let payload = try JSONDecoder().decode(UpdateStorageObjectAccessPayload.self, from: entry.payloadJSON)
            try await inventorySync.syncLocallyUpdatedStorageObjectAccess(serverID: payload.serverID)
        case .createSessionTextAnnotation:
            try await sessionAnnotationSync.syncLocallyCreatedTextAnnotation(clientID: entry.relatedClientID)
        case .setSessionAnnotationMetadataValue:
            let payload = try JSONDecoder().decode(SetSessionAnnotationMetadataValuePayload.self, from: entry.payloadJSON)
            try await sessionAnnotationSync.syncQueuedMetadataValue(annotationClientID: entry.relatedClientID, payload: payload)
        case .createInstrumentJobTextNote:
            try await instrumentJobNoteSync?.syncLocallyCreatedTextNote(clientID: entry.relatedClientID)
        case .createInstrumentJobFileNote:
            try await instrumentJobNoteSync?.syncLocallyCreatedFileNote(clientID: entry.relatedClientID)
        case .updateInstrumentJobNoteTranscription:
            try await instrumentJobNoteSync?.syncLocalTranscription(clientID: entry.relatedClientID)
        case .requestInstrumentJobNoteTranscription:
            try await instrumentJobNoteSync?.syncServerTranscriptionRequest(clientID: entry.relatedClientID)
        case .attachLocalSdrfToJob:
            if holdsAttachLocalSDRF {
                throw SyncDependencyError.parentNotSynced
            }
            try await replayAttachLocalSDRF(entry)
        }
    }

    private func notifyAttachFailureIfNeeded(entry: OutboxEntrySnapshot, reason: String) async {
        guard entry.operationType == OutboxOperationType.attachLocalSdrfToJob.rawValue,
              let payload = try? JSONDecoder().decode(AttachLocalSDRFToJobPayload.self, from: entry.payloadJSON) else {
            return
        }
        _ = await onAttachLocalSDRFEvent?(.failedToSyncIssues(
            documentID: payload.documentID,
            jobClientID: payload.jobClientID,
            reason: reason
        ))
    }

    private func replayAttachLocalSDRF(_ entry: OutboxEntrySnapshot) async throws {
        guard let metadataTableSync else {
            throw AttachLocalSDRFError.serviceUnavailable
        }
        var payload = try JSONDecoder().decode(AttachLocalSDRFToJobPayload.self, from: entry.payloadJSON)
        let jobState = try await instrumentJobSync.cachedJobServerID(clientID: payload.jobClientID)
        guard jobState.exists else {
            throw AttachLocalSDRFError.jobDeleted
        }
        guard let jobServerID = jobState.serverID ?? payload.jobServerID else {
            throw SyncDependencyError.parentNotSynced
        }

        var resolvedJobName = payload.jobName
        let tableServerID: Int64
        if let confirmedTableID = payload.metadataTableServerID {
            tableServerID = confirmedTableID
        } else {
            var discoveredTableID = jobState.metadataTableServerID
            if discoveredTableID == nil {
                let serverJob = try await instrumentJobSync.fetchJob(serverID: jobServerID)
                if let serverName = serverJob.jobName, !serverName.isEmpty {
                    resolvedJobName = serverName
                }
                discoveredTableID = serverJob.metadataTable
            }
            if let discoveredTableID {
                let existing = try await metadataTableSync.fetchDetail(tableServerID: discoveredTableID)
                try? await store.updateAttachLocalSDRFTargetIDs(
                    entryID: entry.id,
                    jobServerID: jobServerID,
                    tableServerID: discoveredTableID
                )
                if !existing.columns.isEmpty {
                    throw AttachLocalSDRFError.serverTableHasData
                }
                tableServerID = discoveredTableID
            } else {
                let tableName = "\(resolvedJobName) - Metadata"
                let createdTable = try await metadataTableSync.create(
                    name: tableName,
                    sampleCount: max(1, payload.sampleCount)
                )
                try? await store.updateAttachLocalSDRFTargetIDs(
                    entryID: entry.id,
                    jobServerID: jobServerID,
                    tableServerID: createdTable.id
                )
                _ = try await instrumentJobSync.attachMetadataTable(
                    jobServerID: jobServerID,
                    jobClientID: payload.jobClientID,
                    tableServerID: createdTable.id
                )
                tableServerID = createdTable.id
            }
        }

        var reuploads = 0
        while true {
            let importKey = "\(entry.id.uuidString.lowercased()):v\(payload.snapshotVersion)"
            let fileData = Data(payload.tsvSnapshot.utf8)
            let fileName = payload.fileName
            try await IdempotencyKey.$current.withValue(importKey) {
                _ = try await metadataTableSync.importSDRFFileSync(
                    metadataTableServerID: tableServerID,
                    fileData: fileData,
                    fileName: fileName,
                    replaceExisting: true,
                    createPools: true,
                    importType: "user_metadata",
                    overrideSampleCount: true
                )
            }

            let refreshedTable = try await metadataTableSync.fetchDetail(tableServerID: tableServerID)
            try await instrumentJobSync.upsertMetadataTable(refreshedTable, jobClientID: payload.jobClientID)
            let followUp = await onAttachLocalSDRFEvent?(.succeeded(
                documentID: payload.documentID,
                jobClientID: payload.jobClientID,
                jobServerID: jobServerID,
                jobName: resolvedJobName,
                tableServerID: tableServerID,
                uploadedTSV: payload.tsvSnapshot,
                uploadedSnapshotVersion: payload.snapshotVersion,
                columns: refreshedTable.columns
            )) ?? AttachLocalSDRFFollowUp.none
            guard case let .reupload(tsvSnapshot, snapshotVersion, sampleCount) = followUp,
                  snapshotVersion > payload.snapshotVersion,
                  reuploads < Self.maxAttachReuploads else {
                return
            }
            reuploads += 1
            payload.tsvSnapshot = tsvSnapshot
            payload.snapshotVersion = snapshotVersion
            payload.sampleCount = sampleCount
            payload.jobServerID = jobServerID
            payload.metadataTableServerID = tableServerID
            try? await store.replaceAttachLocalSDRFPayload(entryID: entry.id, payload: payload)
        }
    }
}

struct OutboxEntrySnapshot: Sendable {
    let id: UUID
    let operationType: String
    let payloadJSON: Data
    let relatedClientID: UUID
}

@ModelActor
actor OutboxStore {
    func enqueue(_ entry: OutboxEntry) throws {
        let maxSequence = try modelContext.fetch(
            FetchDescriptor<OutboxEntry>(sortBy: [SortDescriptor(\.sequence, order: .reverse)])
        ).first?.sequence ?? 0
        entry.sequence = maxSequence + 1
        modelContext.insert(entry)
        try modelContext.save()
    }

    func fetchPending() throws -> [OutboxEntrySnapshot] {
        let rejected = OutboxEntryStatus.rejected.rawValue
        let conflict = OutboxEntryStatus.conflict.rawValue
        return try modelContext.fetch(FetchDescriptor<OutboxEntry>(
            predicate: #Predicate { $0.status != rejected && $0.status != conflict },
            sortBy: [SortDescriptor(\.sequence)]
        ))
            .map { OutboxEntrySnapshot(id: $0.id, operationType: $0.operationType, payloadJSON: $0.payloadJSON, relatedClientID: $0.relatedClientID) }
    }

    func snapshot(for id: UUID) throws -> OutboxEntrySnapshot? {
        guard let entry = try modelContext.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.id == id })).first else {
            return nil
        }
        return OutboxEntrySnapshot(id: entry.id, operationType: entry.operationType, payloadJSON: entry.payloadJSON, relatedClientID: entry.relatedClientID)
    }

    func hasPending(relatedClientID: UUID) throws -> Bool {
        let rejected = OutboxEntryStatus.rejected.rawValue
        let conflict = OutboxEntryStatus.conflict.rawValue
        return try modelContext.fetchCount(FetchDescriptor<OutboxEntry>(
            predicate: #Predicate { $0.relatedClientID == relatedClientID && $0.status != rejected && $0.status != conflict }
        )) > 0
    }

    func deleteEntries(relatedClientID: UUID) throws {
        let entries = try modelContext.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.relatedClientID == relatedClientID }))
        for entry in entries {
            modelContext.delete(entry)
        }
        try modelContext.save()
    }

    func delete(_ id: UUID) throws {
        guard let entry = try modelContext.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.id == id })).first else { return }
        modelContext.delete(entry)
        try modelContext.save()
    }

    func recordRetry(_ id: UUID, error: String) throws {
        guard let entry = try modelContext.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.id == id })).first else { return }
        entry.retryCount += 1
        entry.lastError = error
        try modelContext.save()
    }

    func markRejected(_ id: UUID, error: String) throws {
        guard let entry = try modelContext.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.id == id })).first else { return }
        entry.status = OutboxEntryStatus.rejected.rawValue
        entry.lastError = error
        try modelContext.save()
    }

    func states(for ids: [UUID]) throws -> [UUID: (status: String, lastError: String?)] {
        let wanted = Set(ids)
        var result: [UUID: (status: String, lastError: String?)] = [:]
        for entry in try modelContext.fetch(FetchDescriptor<OutboxEntry>()) where wanted.contains(entry.id) {
            result[entry.id] = (entry.status, entry.lastError)
        }
        return result
    }

    func fetchRejected() throws -> [RejectedOutboxEntry] {
        let rejected = OutboxEntryStatus.rejected.rawValue
        return try modelContext.fetch(FetchDescriptor<OutboxEntry>(
            predicate: #Predicate { $0.status == rejected },
            sortBy: [SortDescriptor(\.sequence)]
        )).map {
            RejectedOutboxEntry(
                id: $0.id,
                operationType: $0.operationType,
                relatedClientID: $0.relatedClientID,
                reason: $0.lastError ?? "",
                createdAt: $0.createdAt
            )
        }
    }

    func requeue(_ id: UUID) throws {
        let rejected = OutboxEntryStatus.rejected.rawValue
        let parentReason = OutboxService.parentRejectedReason
        let entries = try modelContext.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.status == rejected }))
        for entry in entries where entry.id == id || entry.lastError == parentReason {
            entry.status = OutboxEntryStatus.pending.rawValue
            entry.lastError = nil
        }
        try modelContext.save()
    }

    func hasRejectedParent(operationType: String, relatedClientID: UUID) throws -> Bool {
        let rejected = OutboxEntryStatus.rejected.rawValue
        let rejectedEntries = try modelContext.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.status == rejected }))
        guard !rejectedEntries.isEmpty else { return false }
        let parents = try parentClientIDs(operationType: operationType, relatedClientID: relatedClientID)
        return rejectedEntries.contains { parents.contains($0.relatedClientID) }
    }

    private func parentClientIDs(operationType: String, relatedClientID id: UUID) throws -> Set<UUID> {
        guard let type = OutboxOperationType(rawValue: operationType) else { return [] }
        switch type {
        case .createSection:
            let section = try modelContext.fetch(FetchDescriptor<CachedProtocolSection>(predicate: #Predicate { $0.clientID == id })).first
            return Set([section?.protocolModel?.clientID].compactMap { $0 })
        case .createStep:
            let step = try modelContext.fetch(FetchDescriptor<CachedProtocolStep>(predicate: #Predicate { $0.clientID == id })).first
            return Set([step?.section?.clientID].compactMap { $0 })
        case .createSession:
            let session = try modelContext.fetch(FetchDescriptor<CachedSession>(predicate: #Predicate { $0.clientID == id })).first
            return Set(session?.protocolClientIDs ?? [])
        case .createStepReagent:
            guard let row = try modelContext.fetch(FetchDescriptor<CachedStepReagent>(predicate: #Predicate { $0.clientID == id })).first else { return [] }
            return [row.stepClientID, row.reagentClientID]
        case .createTextAnnotation, .createStepAudioAnnotation, .createStepImageAnnotation,
             .createStepVideoAnnotation, .createStepSketchAnnotation:
            guard let row = try modelContext.fetch(FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == id })).first else { return [] }
            return [row.sessionClientID, row.stepClientID]
        case .createSessionAudioAnnotation, .createSessionImageAnnotation,
             .createSessionVideoAnnotation, .createSessionSketchAnnotation, .createSessionTextAnnotation:
            guard let row = try modelContext.fetch(FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.clientID == id })).first else { return [] }
            return [row.sessionClientID]
        case .createStoredReagent, .updateStoredReagent:
            let row = try modelContext.fetch(FetchDescriptor<CachedStoredReagent>(predicate: #Predicate { $0.clientID == id })).first
            return Set([row?.reagentClientID].compactMap { $0 })
        case .createReagentAction:
            guard let row = try modelContext.fetch(FetchDescriptor<CachedReagentAction>(predicate: #Predicate { $0.clientID == id })).first else { return [] }
            return [row.storedReagentClientID]
        case .createInstrumentJob:
            let row = try modelContext.fetch(FetchDescriptor<CachedInstrumentJob>(predicate: #Predicate { $0.clientID == id })).first
            return Set([row?.projectClientID].compactMap { $0 })
        case .syncTimeKeeperAction:
            guard let row = try modelContext.fetch(FetchDescriptor<CachedTimeKeeper>(predicate: #Predicate { $0.clientID == id })).first else { return [] }
            return Set([row.sessionClientID, row.stepClientID].compactMap { $0 })
        case .setSessionAnnotationMetadataValue, .updateStepAnnotationTranscription, .requestStepAnnotationTranscription,
             .updateSessionAnnotationTranscription, .requestSessionAnnotationTranscription,
             .updateInstrumentJobNoteTranscription, .requestInstrumentJobNoteTranscription:
            return [id]
        case .createInstrumentJobTextNote, .createInstrumentJobFileNote:
            guard let row = try modelContext.fetch(FetchDescriptor<CachedInstrumentJobNote>(predicate: #Predicate { $0.clientID == id })).first else { return [] }
            return [row.instrumentJobClientID]
        case .createTranscriptionTerm:
            guard let row = try modelContext.fetch(FetchDescriptor<CachedTranscriptionTerm>(predicate: #Predicate { $0.clientID == id })).first else { return [] }
            return Set([row.projectClientID, row.protocolClientID].compactMap { $0 })
        case .attachLocalSdrfToJob:
            return [id]
        default:
            return []
        }
    }

    func markFailed(_ id: UUID, error: String) throws {
        guard let entry = try modelContext.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.id == id })).first else { return }
        entry.status = OutboxEntryStatus.failed.rawValue
        entry.lastError = error
        try modelContext.save()
    }

    func markConflict(_ id: UUID, error: String) throws {
        guard let entry = try modelContext.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.id == id })).first else { return }
        entry.status = OutboxEntryStatus.conflict.rawValue
        entry.lastError = error
        try modelContext.save()
    }

    func requeueConflictWithoutVersionCheck(_ id: UUID) throws {
        guard let entry = try modelContext.fetch(FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.id == id })).first else { return }
        if entry.operationType == OutboxOperationType.bulkUpdateMetadataColumnValues.rawValue,
           var payload = try? JSONDecoder().decode(BulkUpdateMetadataColumnValuesPayload.self, from: entry.payloadJSON) {
            payload.expectedUpdatedAt = nil
            entry.payloadJSON = try JSONEncoder().encode(payload)
        } else if entry.operationType == OutboxOperationType.updateMetadataColumnValue.rawValue,
                  var payload = try? JSONDecoder().decode(UpdateMetadataColumnValuePayload.self, from: entry.payloadJSON) {
            payload.expectedUpdatedAt = nil
            entry.payloadJSON = try JSONEncoder().encode(payload)
        }
        entry.status = OutboxEntryStatus.pending.rawValue
        entry.lastError = nil
        try modelContext.save()
    }

    func enqueueOrMergeBulkMetadataColumnValues(_ incoming: BulkUpdateMetadataColumnValuesPayload) throws {
        let rejected = OutboxEntryStatus.rejected.rawValue
        let conflict = OutboxEntryStatus.conflict.rawValue
        let bulkOp = OutboxOperationType.bulkUpdateMetadataColumnValues.rawValue
        let singleOp = OutboxOperationType.updateMetadataColumnValue.rawValue
        let entries = try modelContext.fetch(FetchDescriptor<OutboxEntry>(
            predicate: #Predicate { $0.status != rejected && $0.status != conflict && ($0.operationType == bulkOp || $0.operationType == singleOp) },
            sortBy: [SortDescriptor(\.sequence)]
        ))

        var combinedUpdates: [BulkSampleValueUpdate] = []
        var earliestExpected: String?
        var resolvedTableID: Int64? = incoming.tableServerID
        var obsoleteEntries: [OutboxEntry] = []

        for entry in entries {
            if entry.operationType == bulkOp,
               let decoded = try? JSONDecoder().decode(BulkUpdateMetadataColumnValuesPayload.self, from: entry.payloadJSON),
               decoded.columnServerID == incoming.columnServerID {
                combinedUpdates = BulkUpdateMetadataColumnValuesPayload.mergedUpdates(existing: combinedUpdates, incoming: decoded.updates)
                if earliestExpected == nil { earliestExpected = decoded.expectedUpdatedAt }
                if resolvedTableID == nil { resolvedTableID = decoded.tableServerID }
                obsoleteEntries.append(entry)
            } else if entry.operationType == singleOp,
                      let decoded = try? JSONDecoder().decode(UpdateMetadataColumnValuePayload.self, from: entry.payloadJSON),
                      decoded.columnServerID == incoming.columnServerID,
                      decoded.valueType == ColumnValueUpdateType.sampleSpecific.rawValue,
                      let sampleIndices = decoded.sampleIndices,
                      !sampleIndices.isEmpty {
                let converted = sampleIndices.map { BulkSampleValueUpdate(sampleIndex: $0, value: decoded.value) }
                combinedUpdates = BulkUpdateMetadataColumnValuesPayload.mergedUpdates(existing: combinedUpdates, incoming: converted)
                if earliestExpected == nil { earliestExpected = decoded.expectedUpdatedAt }
                if resolvedTableID == nil { resolvedTableID = decoded.tableServerID }
                obsoleteEntries.append(entry)
            }
        }

        let finalUpdates = BulkUpdateMetadataColumnValuesPayload.mergedUpdates(existing: combinedUpdates, incoming: incoming.updates)
        let mergedPayload = BulkUpdateMetadataColumnValuesPayload(
            columnServerID: incoming.columnServerID,
            tableServerID: resolvedTableID ?? incoming.tableServerID,
            updates: finalUpdates,
            expectedUpdatedAt: earliestExpected ?? incoming.expectedUpdatedAt
        )
        let encoded = try JSONEncoder().encode(mergedPayload)

        for obsolete in obsoleteEntries {
            modelContext.delete(obsolete)
        }
        try enqueue(OutboxEntry(
            operationType: bulkOp,
            payloadJSON: encoded,
            relatedClientID: UUID()
        ))
    }

    func enqueueOrMergeMetadataColumnValue(_ incoming: UpdateMetadataColumnValuePayload) throws {
        let rejected = OutboxEntryStatus.rejected.rawValue
        let conflict = OutboxEntryStatus.conflict.rawValue
        let bulkOp = OutboxOperationType.bulkUpdateMetadataColumnValues.rawValue
        let singleOp = OutboxOperationType.updateMetadataColumnValue.rawValue
        let entries = try modelContext.fetch(FetchDescriptor<OutboxEntry>(
            predicate: #Predicate { $0.status != rejected && $0.status != conflict && ($0.operationType == bulkOp || $0.operationType == singleOp) },
            sortBy: [SortDescriptor(\.sequence)]
        ))

        if incoming.valueType == ColumnValueUpdateType.sampleSpecific.rawValue,
           let sampleIndices = incoming.sampleIndices,
           !sampleIndices.isEmpty {
            let hasExistingSampleEdit = entries.contains { entry in
                if entry.operationType == bulkOp,
                   let decoded = try? JSONDecoder().decode(BulkUpdateMetadataColumnValuesPayload.self, from: entry.payloadJSON),
                   decoded.columnServerID == incoming.columnServerID {
                    return true
                }
                if entry.operationType == singleOp,
                   let decoded = try? JSONDecoder().decode(UpdateMetadataColumnValuePayload.self, from: entry.payloadJSON),
                   decoded.columnServerID == incoming.columnServerID,
                   decoded.valueType == ColumnValueUpdateType.sampleSpecific.rawValue {
                    return true
                }
                return false
            }
            if hasExistingSampleEdit {
                let updates = sampleIndices.map { BulkSampleValueUpdate(sampleIndex: $0, value: incoming.value) }
                try enqueueOrMergeBulkMetadataColumnValues(BulkUpdateMetadataColumnValuesPayload(
                    columnServerID: incoming.columnServerID,
                    tableServerID: incoming.tableServerID,
                    updates: updates,
                    expectedUpdatedAt: incoming.expectedUpdatedAt
                ))
                return
            }
        }

        var earliestExpected: String?
        var resolvedTableID: Int64? = incoming.tableServerID
        var obsoleteEntries: [OutboxEntry] = []

        for entry in entries {
            if entry.operationType == singleOp,
               let decoded = try? JSONDecoder().decode(UpdateMetadataColumnValuePayload.self, from: entry.payloadJSON),
               decoded.columnServerID == incoming.columnServerID {
                if incoming.valueType == ColumnValueUpdateType.replaceAll.rawValue || decoded.valueType == incoming.valueType {
                    if earliestExpected == nil { earliestExpected = decoded.expectedUpdatedAt }
                    if resolvedTableID == nil { resolvedTableID = decoded.tableServerID }
                    obsoleteEntries.append(entry)
                }
            } else if incoming.valueType == ColumnValueUpdateType.replaceAll.rawValue,
                      entry.operationType == bulkOp,
                      let decoded = try? JSONDecoder().decode(BulkUpdateMetadataColumnValuesPayload.self, from: entry.payloadJSON),
                      decoded.columnServerID == incoming.columnServerID {
                if earliestExpected == nil { earliestExpected = decoded.expectedUpdatedAt }
                if resolvedTableID == nil { resolvedTableID = decoded.tableServerID }
                obsoleteEntries.append(entry)
            }
        }

        let finalPayload = UpdateMetadataColumnValuePayload(
            columnServerID: incoming.columnServerID,
            tableServerID: resolvedTableID ?? incoming.tableServerID,
            value: incoming.value,
            sampleIndices: incoming.sampleIndices,
            valueType: incoming.valueType,
            expectedUpdatedAt: earliestExpected ?? incoming.expectedUpdatedAt
        )
        let encoded = try JSONEncoder().encode(finalPayload)

        for obsolete in obsoleteEntries {
            modelContext.delete(obsolete)
        }
        try enqueue(OutboxEntry(
            operationType: singleOp,
            payloadJSON: encoded,
            relatedClientID: UUID()
        ))
    }

    func restampMetadataExpectation(columnServerID: Int64, from oldValue: String?, to newValue: String?, excluding sentID: UUID) throws {
        guard let oldValue, let newValue, oldValue != newValue else { return }
        let updateOp = OutboxOperationType.updateMetadataColumnValue.rawValue
        let bulkOp = OutboxOperationType.bulkUpdateMetadataColumnValues.rawValue
        let entries = try modelContext.fetch(
            FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.operationType == updateOp || $0.operationType == bulkOp })
        )
        var changed = false
        for entry in entries where entry.id != sentID {
            if entry.operationType == updateOp,
               var payload = try? JSONDecoder().decode(UpdateMetadataColumnValuePayload.self, from: entry.payloadJSON),
               payload.columnServerID == columnServerID,
               payload.expectedUpdatedAt == oldValue {
                payload.expectedUpdatedAt = newValue
                entry.payloadJSON = try JSONEncoder().encode(payload)
                changed = true
            } else if entry.operationType == bulkOp,
                      var payload = try? JSONDecoder().decode(BulkUpdateMetadataColumnValuesPayload.self, from: entry.payloadJSON),
                      payload.columnServerID == columnServerID,
                      payload.expectedUpdatedAt == oldValue {
                payload.expectedUpdatedAt = newValue
                entry.payloadJSON = try JSONEncoder().encode(payload)
                changed = true
            }
        }
        if changed {
            try modelContext.save()
        }
    }

    func remapMetadataColumnServerID(from oldID: Int64, to newID: Int64) throws {
        let updateOp = OutboxOperationType.updateMetadataColumnValue.rawValue
        let bulkOp = OutboxOperationType.bulkUpdateMetadataColumnValues.rawValue
        let entries = try modelContext.fetch(
            FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.operationType == updateOp || $0.operationType == bulkOp })
        )
        var changed = false
        for entry in entries {
            if entry.operationType == updateOp,
               var payload = try? JSONDecoder().decode(UpdateMetadataColumnValuePayload.self, from: entry.payloadJSON),
               payload.columnServerID == oldID {
                payload.columnServerID = newID
                if let encoded = try? JSONEncoder().encode(payload) {
                    entry.payloadJSON = encoded
                    changed = true
                }
            } else if entry.operationType == bulkOp,
                      var payload = try? JSONDecoder().decode(BulkUpdateMetadataColumnValuesPayload.self, from: entry.payloadJSON),
                      payload.columnServerID == oldID {
                payload.columnServerID = newID
                if let encoded = try? JSONEncoder().encode(payload) {
                    entry.payloadJSON = encoded
                    changed = true
                }
            }
        }
        if changed {
            try modelContext.save()
        }
    }

    func enqueueOrUpdateAttachLocalSDRFToJob(_ payload: AttachLocalSDRFToJobPayload) throws -> UUID {
        let op = OutboxOperationType.attachLocalSdrfToJob.rawValue
        let targetJobID = payload.jobClientID
        let pending = OutboxEntryStatus.pending.rawValue
        let existing = try modelContext.fetch(
            FetchDescriptor<OutboxEntry>(
                predicate: #Predicate { $0.operationType == op && $0.relatedClientID == targetJobID && $0.status == pending },
                sortBy: [SortDescriptor(\.sequence)]
            )
        )
        let encoded = try JSONEncoder().encode(payload)
        if let first = existing.first {
            first.payloadJSON = encoded
            first.lastError = nil
            for extra in existing.dropFirst() {
                modelContext.delete(extra)
            }
            try modelContext.save()
            return first.id
        }
        let entry = OutboxEntry(
            operationType: op,
            payloadJSON: encoded,
            relatedClientID: targetJobID
        )
        try enqueue(entry)
        return entry.id
    }

    func updateQueuedAttachLocalSDRFSnapshot(
        jobClientID: UUID,
        tsvSnapshot: String,
        snapshotVersion: Int,
        sampleCount: Int
    ) throws {
        let op = OutboxOperationType.attachLocalSdrfToJob.rawValue
        let pending = OutboxEntryStatus.pending.rawValue
        let entries = try modelContext.fetch(
            FetchDescriptor<OutboxEntry>(
                predicate: #Predicate { $0.operationType == op && $0.relatedClientID == jobClientID && $0.status == pending }
            )
        )
        var changed = false
        for entry in entries {
            guard var payload = try? JSONDecoder().decode(AttachLocalSDRFToJobPayload.self, from: entry.payloadJSON) else {
                continue
            }
            payload.tsvSnapshot = tsvSnapshot
            payload.snapshotVersion = snapshotVersion
            payload.sampleCount = sampleCount
            entry.payloadJSON = try JSONEncoder().encode(payload)
            changed = true
        }
        if changed {
            try modelContext.save()
        }
    }

    func replaceAttachLocalSDRFPayload(entryID: UUID, payload: AttachLocalSDRFToJobPayload) throws {
        guard let entry = try modelContext.fetch(
            FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.id == entryID })
        ).first else {
            return
        }
        entry.payloadJSON = try JSONEncoder().encode(payload)
        try modelContext.save()
    }

    func updateAttachLocalSDRFTargetIDs(entryID: UUID, jobServerID: Int64, tableServerID: Int64) throws {
        guard let entry = try modelContext.fetch(
            FetchDescriptor<OutboxEntry>(predicate: #Predicate { $0.id == entryID })
        ).first,
              var payload = try? JSONDecoder().decode(AttachLocalSDRFToJobPayload.self, from: entry.payloadJSON) else {
            return
        }
        payload.jobServerID = jobServerID
        payload.metadataTableServerID = tableServerID
        entry.payloadJSON = try JSONEncoder().encode(payload)
        try modelContext.save()
    }

    func pendingAttachLocalSDRFPayload(forJobClientID jobClientID: UUID) throws -> (entryID: UUID, payload: AttachLocalSDRFToJobPayload)? {
        let op = OutboxOperationType.attachLocalSdrfToJob.rawValue
        let pending = OutboxEntryStatus.pending.rawValue
        guard let entry = try modelContext.fetch(
            FetchDescriptor<OutboxEntry>(
                predicate: #Predicate { $0.operationType == op && $0.relatedClientID == jobClientID && $0.status == pending },
                sortBy: [SortDescriptor(\.sequence)]
            )
        ).first,
              let payload = try? JSONDecoder().decode(AttachLocalSDRFToJobPayload.self, from: entry.payloadJSON) else {
            return nil
        }
        return (entry.id, payload)
    }
}
