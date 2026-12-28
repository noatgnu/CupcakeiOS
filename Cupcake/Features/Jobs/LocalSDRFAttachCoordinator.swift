import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import Foundation
import SwiftData

@MainActor
enum LocalSDRFAttachCoordinator {
    static func skippedStaffColumnNames(
        document: LocalSDRFDocument,
        job: CachedInstrumentJob,
        cachedColumns: [CachedMetadataColumn]
    ) -> [String] {
        guard let tableID = job.metadataTableServerID else { return [] }
        let staffNames = Set(
            cachedColumns
                .filter { $0.metadataTableServerID == tableID && $0.staffOnly }
                .map { $0.name.lowercased() }
        )
        guard !staffNames.isEmpty else { return [] }
        var seen = Set<String>()
        return document.columns
            .sorted { $0.columnPosition < $1.columnPosition }
            .filter { column in
                let key = column.name.lowercased()
                guard staffNames.contains(key), !seen.contains(key) else { return false }
                let hasValue = !(column.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || column.modifiers.contains { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                if hasValue { seen.insert(key) }
                return hasValue
            }
            .map(\.name)
    }

    static func replacePromptMessage(jobName: String, fileName: String, skippedStaffColumns: [String]) -> String {
        var message = "\"\(jobName)\" already has a metadata table. Attaching \"\(fileName)\" replaces its submitter columns and sample rows. Staff-only columns and their values are kept."
        if !skippedStaffColumns.isEmpty {
            message += " Values in \(skippedStaffColumns.joined(separator: ", ")) will not be uploaded because those columns are staff-only on this job."
        }
        return message
    }

    static func jobHasExistingMetadataData(
        job: CachedInstrumentJob,
        cachedColumns: [CachedMetadataColumn],
        pendingDocument: LocalSDRFDocument?
    ) -> Bool {
        if pendingDocument != nil {
            return true
        }
        guard let tableID = job.metadataTableServerID else {
            return false
        }
        let tableCols = cachedColumns.filter { $0.metadataTableServerID == tableID }
        if tableCols.isEmpty {
            return true
        }
        return tableCols.contains { col in
            if let val = col.value, !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return true
            }
            if col.notApplicable || col.notAvailable {
                return true
            }
            return col.modifiers.contains { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
    }

    @discardableResult
    static func attach(
        document: LocalSDRFDocument,
        toJob job: CachedInstrumentJob,
        store: LocalSDRFDocumentStore,
        outboxSync: OutboxService
    ) async throws -> LocalSDRFDocument {
        if case .waitingToAttach(let previousJobClientID, _, let previousEntryID, _) = document.attachmentState,
           previousJobClientID != job.clientID {
            try? await outboxSync.discard(entryID: previousEntryID)
        }
        for other in store.documents where other.id != document.id {
            if case .waitingToAttach(let otherJobClientID, _, _, _) = other.attachmentState,
               otherJobClientID == job.clientID {
                store.setAttachmentState(.detached, for: other.id)
            }
        }
        let tsv = LocalSDRFTSVCodec.write(document: document)
        let jobTitle = job.jobName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? (job.jobName ?? "Untitled Job")
            : "Untitled Job"
        let payload = AttachLocalSDRFToJobPayload(
            documentID: document.id.uuidString,
            fileName: document.suggestedFileName,
            jobClientID: job.clientID,
            jobName: jobTitle,
            jobServerID: job.serverID,
            metadataTableServerID: job.metadataTableServerID,
            replaceExisting: true,
            tsvSnapshot: tsv,
            snapshotVersion: document.localVersion,
            sampleCount: max(1, document.sampleCount)
        )
        let entryID = try await outboxSync.enqueueAttachLocalSDRFToJob(payload)
        var updated = document
        updated.attachmentState = .waitingToAttach(
            jobClientID: job.clientID,
            jobName: jobTitle,
            outboxEntryID: entryID,
            snapshotVersion: document.localVersion
        )
        return try store.save(updated, bumpVersion: false, writeExternal: false)
    }

    static func deleteDocument(
        id: UUID,
        store: LocalSDRFDocumentStore,
        outboxSync: OutboxService?
    ) async {
        if case .waitingToAttach(_, _, let outboxEntryID, _) = store.document(id: id)?.attachmentState {
            try? await outboxSync?.discard(entryID: outboxEntryID)
        }
        store.delete(id: id)
    }

    static func syncPendingJobEdits(
        document: LocalSDRFDocument,
        store: LocalSDRFDocumentStore,
        outboxSync: OutboxService
    ) async {
        guard case .waitingToAttach(let jobClientID, let jobName, let outboxEntryID, _) = document.attachmentState else {
            return
        }
        let tsv = LocalSDRFTSVCodec.write(document: document)
        try? await outboxSync.updateQueuedAttachLocalSDRFSnapshot(
            jobClientID: jobClientID,
            tsvSnapshot: tsv,
            snapshotVersion: document.localVersion,
            sampleCount: max(1, document.sampleCount)
        )
        store.setAttachmentState(
            .waitingToAttach(
                jobClientID: jobClientID,
                jobName: jobName,
                outboxEntryID: outboxEntryID,
                snapshotVersion: document.localVersion
            ),
            for: document.id
        )
    }

    static func handleEvent(
        _ event: AttachLocalSDRFEvent,
        store: LocalSDRFDocumentStore,
        metadataColumnSync: MetadataColumnSyncService?,
        modelContainer: ModelContainer
    ) async -> AttachLocalSDRFFollowUp {
        switch event {
        case .succeeded(
            let documentID,
            let jobClientID,
            let jobServerID,
            let jobName,
            let tableServerID,
            let uploadedTSV,
            let uploadedSnapshotVersion,
            let columns
        ):
            guard let docUUID = UUID(uuidString: documentID) else { return .none }
            if let currentDoc = store.document(id: docUUID),
               currentDoc.localVersion > uploadedSnapshotVersion {
                if !LocalSDRFTSVCodec.canCarryOverAsValueChanges(uploadedTSV: uploadedTSV, currentDocument: currentDoc) {
                    return .reupload(
                        tsvSnapshot: LocalSDRFTSVCodec.write(document: currentDoc),
                        snapshotVersion: currentDoc.localVersion,
                        sampleCount: max(1, currentDoc.sampleCount)
                    )
                }
                let diffs = LocalSDRFTSVCodec.diffChanges(uploadedTSV: uploadedTSV, currentDocument: currentDoc)
                if !diffs.isEmpty {
                    await preservePostSnapshotEdits(
                        diffs: diffs,
                        tableServerID: tableServerID,
                        serverColumns: columns,
                        metadataColumnSync: metadataColumnSync,
                        modelContainer: modelContainer
                    )
                }
            }
            store.setAttachmentState(
                .attached(
                    jobClientID: jobClientID,
                    jobServerID: jobServerID,
                    jobName: jobName,
                    tableServerID: tableServerID
                ),
                for: docUUID
            )
            return .none
        case .failedToSyncIssues(let documentID, _, _):
            guard let docUUID = UUID(uuidString: documentID) else { return .none }
            store.setAttachmentState(.detached, for: docUUID)
            return .none
        case .requeued(let documentID, let jobClientID, let jobName, let outboxEntryID, let snapshotVersion):
            guard let docUUID = UUID(uuidString: documentID) else { return .none }
            store.setAttachmentState(
                .waitingToAttach(
                    jobClientID: jobClientID,
                    jobName: jobName,
                    outboxEntryID: outboxEntryID,
                    snapshotVersion: snapshotVersion
                ),
                for: docUUID
            )
            return .none
        case .discarded(let documentID, _):
            guard let docUUID = UUID(uuidString: documentID) else { return .none }
            if case .waitingToAttach = store.document(id: docUUID)?.attachmentState {
                store.setAttachmentState(.detached, for: docUUID)
            }
            return .none
        }
    }

    private static func preservePostSnapshotEdits(
        diffs: [LocalSDRFColumnDiff],
        tableServerID: Int64,
        serverColumns: [MetadataColumnDTO],
        metadataColumnSync: MetadataColumnSyncService?,
        modelContainer: ModelContainer
    ) async {
        let sortedServer = serverColumns.sorted { ($0.columnPosition ?? 0) < ($1.columnPosition ?? 0) }
        let context = ModelContext(modelContainer)
        var maxSeq = (try? context.fetch(
            FetchDescriptor<OutboxEntry>(sortBy: [SortDescriptor(\.sequence, order: .reverse)])
        ).first?.sequence) ?? 0

        for diff in diffs {
            guard let dto = LocalSDRFTSVCodec.submitterColumn(for: diff, in: sortedServer) else { continue }
            let updates = diff.changes.map { BulkSampleValueUpdate(sampleIndex: $0.sampleIndex, value: $0.value) }
            try? await metadataColumnSync?.applyLocalBulkSampleValueUpdates(
                columnServerID: dto.id,
                updates: updates
            )
            let payload = BulkUpdateMetadataColumnValuesPayload(
                columnServerID: dto.id,
                tableServerID: tableServerID,
                updates: updates,
                expectedUpdatedAt: dto.updatedAt
            )
            if let data = try? JSONEncoder().encode(payload) {
                maxSeq += 1
                let entry = OutboxEntry(
                    operationType: OutboxOperationType.bulkUpdateMetadataColumnValues.rawValue,
                    payloadJSON: data,
                    relatedClientID: UUID(),
                    sequence: maxSeq
                )
                context.insert(entry)
            }
        }
        try? context.save()
    }
}
