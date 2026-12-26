import CupcakeModels
import Foundation
import SwiftData

@MainActor
enum NotebookBackupSnapshot {
    enum Failure: Error {
        case duplicateIdentifier
        case danglingReference
        case invalidPendingFile
    }

    static func writeSupportedPayload(
        from source: URL,
        to destination: URL,
        appVersion: String,
        attachmentContextKey: String? = nil,
        allowLegacyAttachmentFallback: Bool = true,
        downloadedServerAttachments: [String: URL] = [:],
        checklistStore: BenchChecklistStore = .shared
    ) throws {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent("cupcake-backup-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: directory) }

        let resolvedContextKey = attachmentContextKey ?? PendingAnnotationFileStorage.contextKey(forStoreFileName: source.lastPathComponent)
        let snapshot = directory.appendingPathComponent("Notebook.store")
        let contents = try PendingAnnotationFileStorage.withStableFiles {
            try NotebookStoreUpdates.snapshot(source: source, destination: snapshot)
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let configuration = ModelConfiguration(schema: schema, url: snapshot)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            return try collect(
                context: ModelContext(container),
                in: directory,
                attachmentContextKey: resolvedContextKey,
                allowLegacyAttachmentFallback: allowLegacyAttachmentFallback,
                downloadedServerAttachments: downloadedServerAttachments,
                checklistStore: checklistStore
            )
        }

        let sources = try [
            records("notebook_provenance", contents.provenance, in: directory),
            records("projects", contents.projects, in: directory),
            records("lab_groups", contents.labGroups, in: directory),
            records("storage_objects", contents.storageObjects, in: directory),
            records("stored_reagents", contents.storedReagents, in: directory),
            records("reagent_actions", contents.reagentActions, in: directory),
            records("stored_reagent_annotations", contents.storedReagentAnnotations, in: directory),
            records("reagent_subscriptions", contents.reagentSubscriptions, in: directory),
            records("instruments", contents.instruments, in: directory),
            records("instrument_usages", contents.instrumentUsages, in: directory),
            records("maintenance_logs", contents.maintenanceLogs, in: directory),
            records("instrument_jobs", contents.instrumentJobs, in: directory),
            records("instrument_job_annotations", contents.instrumentJobAnnotations, in: directory),
            records("metadata_tables", contents.metadataTables, in: directory),
            records("metadata_table_templates", contents.metadataTableTemplates, in: directory),
            records("favourite_metadata_options", contents.favouriteMetadataOptions, in: directory),
            records("sample_pools", contents.samplePools, in: directory),
            records("sessions", contents.sessions, in: directory),
            records("protocols", contents.protocols, in: directory),
            records("protocol_ratings", contents.protocolRatings, in: directory),
            records("step_variations", contents.stepVariations, in: directory),
            records("reagents", contents.reagents, in: directory),
            records("step_reagents", contents.stepReagents, in: directory),
            records("annotations", contents.annotations, in: directory),
            records("annotation_folders", contents.annotationFolders, in: directory),
            records("folder_annotations", contents.folderAnnotations, in: directory),
            records("time_keepers", contents.timeKeepers, in: directory),
            records("pending_operations", contents.pendingOperations, in: directory, orderedBy: PortablePendingOperationV1.sequenceOrder),
            records("transcription_terms", contents.transcriptionTerms, in: directory),
            records("instrument_job_notes", contents.instrumentJobNotes, in: directory)
        ].compactMap { $0 } + contents.attachments
        let metadata = NotebookBackupPayload.Metadata(
            platform: .apple, appVersion: appVersion, schemaVersion: CupcakeNotebookCurrentSchema.versionIdentifier.description,
            excludedAttachments: contents.excluded.sorted()
        )
        try NotebookBackupPayload.write(metadata: metadata, sources: sources, to: destination)
    }

    private static func collect(
        context: ModelContext,
        in directory: URL,
        attachmentContextKey: String,
        allowLegacyAttachmentFallback: Bool,
        downloadedServerAttachments: [String: URL],
        checklistStore: BenchChecklistStore
    ) throws -> Contents {
        let provenance = try context.fetch(FetchDescriptor<InstanceMetadata>()).map {
            try PortableNotebookProvenanceRecordV1(exporting: $0)
        }
        _ = try uniqueIDs(provenance.map(\.id))

        let projectModels = try context.fetch(FetchDescriptor<CachedProject>())
        let projects = try projectModels.map { try PortableProjectRecordV1(exporting: $0) }
        let projectIDs = try uniqueIDs(projects.map(\.id))
        let projectServerIDsByClientID = Dictionary(uniqueKeysWithValues: projectModels.compactMap { model in
            model.serverID.map { (model.clientID, $0) }
        })

        let labGroupModels = try context.fetch(FetchDescriptor<CachedLabGroup>())
        var labGroupIDsByServerID: [Int64: String] = [:]
        for group in labGroupModels {
            let localID = try PortableLabGroupRecordV1.localID(forServerID: group.serverID)
            if labGroupIDsByServerID.updateValue(localID, forKey: group.serverID) != nil {
                throw Failure.duplicateIdentifier
            }
        }
        let labGroups = try labGroupModels.map { group in
            try PortableLabGroupRecordV1(
                exporting: group,
                resolvedParentID: group.parentGroupServerID.flatMap { labGroupIDsByServerID[$0] }
            )
        }
        let labGroupIDs = try uniqueIDs(labGroups.map(\.id))
        guard labGroups.allSatisfy({ $0.parentGroupId.map(labGroupIDs.contains) != false }) else {
            throw Failure.danglingReference
        }

        let protocolAuthors = context.recordAuthors(.protocolModel)
        let models = try context.fetch(FetchDescriptor<CachedProtocol>())
        let protocols = try models.map { model in
            var record = try PortableProtocolRecordV1(exporting: model)
            record.source.ownerUsername = model.serverID.flatMap { protocolAuthors[$0]?.authorUsername }
            return record
        }
        let protocolIDs = try uniqueIDs(protocols.map(\.id))
        let stepIDs = try uniqueIDs(protocols.flatMap { $0.sections.flatMap { $0.steps.map(\.id) } })
        var protocolsByServerID: [Int64: UUID] = [:]
        var stepIDsByServerID: [Int64: String] = [:]
        for model in models {
            if let serverID = model.serverID,
               protocolsByServerID.updateValue(model.clientID, forKey: serverID) != nil {
                throw Failure.duplicateIdentifier
            }
            for section in model.sections {
                for step in section.steps {
                    if let stepServerID = step.serverID {
                        stepIDsByServerID[stepServerID] = step.clientID.uuidString.lowercased()
                    }
                }
            }
        }

        let reagents = try context.fetch(FetchDescriptor<CachedReagent>()).map { try PortableReagentRecordV1(exporting: $0) }
        let reagentIDs = try uniqueIDs(reagents.map(\.id))
        let links = try context.fetch(FetchDescriptor<CachedStepReagent>()).map { try PortableStepReagentRecordV1(exporting: $0) }
        let stepReagentIDs = try uniqueIDs(links.map(\.id))
        guard links.allSatisfy({ stepIDs.contains($0.stepId) && reagentIDs.contains($0.reagentId) }) else {
            throw Failure.danglingReference
        }

        let sessionModels = try context.fetch(FetchDescriptor<CachedSession>())
        var sessionIDsByServerID: [Int64: String] = [:]
        for session in sessionModels {
            if let serverID = session.serverID {
                sessionIDsByServerID[serverID] = session.clientID.uuidString.lowercased()
            }
        }
        let sessionAuthors = context.recordAuthors(.session)
        let sessions = try sessionModels.map { session in
            let progress = checklistStore.progress(for: session.clientID, contextKey: attachmentContextKey)
            let completedSteps = progress.completedStepIDs.filter { stepIDs.contains($0) }.sorted()
            let completedReagents = progress.completedReagentIDs.filter { stepReagentIDs.contains($0) }.sorted()
            var record = try PortableSessionRecordV1(
                exporting: session,
                resolvedProtocols: session.protocolServerIDs.compactMap { protocolsByServerID[$0] },
                completedStepIDs: completedSteps,
                completedStepReagentIDs: completedReagents
            )
            record.source.ownerUsername = session.serverID.flatMap { sessionAuthors[$0]?.authorUsername }
            return record
        }
        let sessionIDs = try uniqueIDs(sessions.map(\.id))
        guard sessions.allSatisfy({ $0.protocolIds.allSatisfy(protocolIDs.contains) }) else { throw Failure.danglingReference }

        let sessionAnnotationAuthors = context.recordAuthors(.sessionAnnotation)
        let stepAnnotationAuthors = context.recordAuthors(.stepAnnotation)
        let sessionAnnotations = try context.fetch(FetchDescriptor<CachedSessionAnnotation>()).map {
            (try PortableAnnotationRecordV1(exporting: $0).authored(by: $0.serverID.flatMap { sessionAnnotationAuthors[$0] }), $0.pendingFileName)
        }
        let stepAnnotations = try context.fetch(FetchDescriptor<CachedStepAnnotation>()).map {
            (try PortableAnnotationRecordV1(exporting: $0).authored(by: $0.serverID.flatMap { stepAnnotationAuthors[$0] }), $0.pendingFileName)
        }
        let annotationPairs = sessionAnnotations + stepAnnotations
        let annotations = annotationPairs.map(\.0)
        _ = try uniqueIDs(annotations.map(\.id))
        guard annotations.allSatisfy({ sessionIDs.contains($0.sessionId) && $0.stepId.map(stepIDs.contains) != false }) else {
            throw Failure.danglingReference
        }

        let storageModels = try context.fetch(FetchDescriptor<CachedStorageObject>())
        var storageIDsByServerID: [Int64: String] = [:]
        for object in storageModels {
            let localID = try PortableStorageObjectRecordV1.localID(forServerID: object.serverID)
            if storageIDsByServerID.updateValue(localID, forKey: object.serverID) != nil {
                throw Failure.duplicateIdentifier
            }
        }
        let storageObjects = try storageModels.map { object in
            try PortableStorageObjectRecordV1(
                exporting: object,
                resolvedParentID: object.storedAtServerID.flatMap { storageIDsByServerID[$0] }
            )
        }
        let storageObjectIDs = try uniqueIDs(storageObjects.map(\.id))
        guard storageObjects.allSatisfy({ $0.parentStorageObjectId.map(storageObjectIDs.contains) != false }) else {
            throw Failure.danglingReference
        }

        let storedReagentModels = try context.fetch(FetchDescriptor<CachedStoredReagent>())
        var storedReagentIDsByServerID: [Int64: String] = [:]
        for item in storedReagentModels {
            if let serverID = item.serverID,
               storedReagentIDsByServerID.updateValue(item.clientID.uuidString.lowercased(), forKey: serverID) != nil {
                throw Failure.duplicateIdentifier
            }
        }
        let storedReagents = try storedReagentModels.map { item in
            try PortableStoredReagentRecordV1(
                exporting: item,
                resolvedStorageObjectID: item.storageObjectServerID.flatMap { storageIDsByServerID[$0] }
            )
        }
        let storedReagentIDs = try uniqueIDs(storedReagents.map(\.id))
        guard storedReagents.allSatisfy({
            $0.reagentId.map(reagentIDs.contains) != false &&
            $0.storageObjectId.map(storageObjectIDs.contains) != false
        }) else {
            throw Failure.danglingReference
        }

        let reagentActionAuthors = context.recordAuthors(.reagentAction)
        let reagentActions = try context.fetch(FetchDescriptor<CachedReagentAction>()).map {
            try PortableReagentActionRecordV1(exporting: $0).authored(by: $0.serverID.flatMap { reagentActionAuthors[$0] })
        }
        _ = try uniqueIDs(reagentActions.map(\.id))
        guard reagentActions.allSatisfy({ storedReagentIDs.contains($0.storedReagentId) }) else {
            throw Failure.danglingReference
        }

        let storedReagentAnnotationAuthors = context.recordAuthors(.storedReagentAnnotation)
        let storedReagentAnnotations = try context.fetch(FetchDescriptor<CachedStoredReagentAnnotation>()).map { item in
            try PortableStoredReagentAnnotationRecordV1(
                exporting: item,
                resolvedStoredReagentID: storedReagentIDsByServerID[item.storedReagentServerID]
            ).authored(by: storedReagentAnnotationAuthors[item.serverID])
        }
        _ = try uniqueIDs(storedReagentAnnotations.map(\.id))

        let reagentSubscriptions = try context.fetch(FetchDescriptor<CachedReagentSubscription>()).map { item in
            try PortableReagentSubscriptionRecordV1(
                exporting: item,
                resolvedStoredReagentID: storedReagentIDsByServerID[item.storedReagentServerID]
            )
        }
        _ = try uniqueIDs(reagentSubscriptions.map(\.id))

        let instrumentModels = try context.fetch(FetchDescriptor<CachedInstrument>())
        var instrumentIDsByServerID: [Int64: String] = [:]
        for instrument in instrumentModels {
            let localID = try PortableInstrumentRecordV1.localID(forServerID: instrument.serverID)
            if instrumentIDsByServerID.updateValue(localID, forKey: instrument.serverID) != nil {
                throw Failure.duplicateIdentifier
            }
        }
        let instruments = try instrumentModels.map { try PortableInstrumentRecordV1(exporting: $0) }
        _ = try uniqueIDs(instruments.map(\.id))

        let usageModels = try context.fetch(FetchDescriptor<CachedInstrumentUsage>())
        var usageIDsByServerID: [Int64: String] = [:]
        for usage in usageModels {
            if let serverID = usage.serverID,
               usageIDsByServerID.updateValue(usage.clientID.uuidString.lowercased(), forKey: serverID) != nil {
                throw Failure.duplicateIdentifier
            }
        }
        let instrumentUsageAuthors = context.recordAuthors(.instrumentUsage)
        let instrumentUsages = try usageModels.map { usage in
            try PortableInstrumentUsageRecordV1(
                exporting: usage,
                resolvedInstrumentID: instrumentIDsByServerID[usage.instrumentServerID]
            ).authored(by: usage.serverID.flatMap { instrumentUsageAuthors[$0] })
        }
        _ = try uniqueIDs(instrumentUsages.map(\.id))

        let maintenanceLogs = try context.fetch(FetchDescriptor<CachedMaintenanceLog>()).map { log in
            try PortableMaintenanceLogRecordV1(
                exporting: log,
                resolvedInstrumentID: instrumentIDsByServerID[log.instrumentServerID]
            )
        }
        _ = try uniqueIDs(maintenanceLogs.map(\.id))

        let instrumentJobs = try context.fetch(FetchDescriptor<CachedInstrumentJob>()).map { job in
            try PortableInstrumentJobRecordV1(
                exporting: job,
                resolvedProjectServerID: job.projectClientID.flatMap { projectServerIDsByClientID[$0] },
                resolvedInstrumentID: job.instrumentServerID.flatMap { instrumentIDsByServerID[$0] },
                resolvedLabGroupID: job.labGroupServerID.flatMap { labGroupIDsByServerID[$0] }
            )
        }
        let instrumentJobIDs = try uniqueIDs(instrumentJobs.map(\.id))
        guard instrumentJobs.allSatisfy({ $0.projectId.map(projectIDs.contains) != false }) else {
            throw Failure.danglingReference
        }

        let instrumentJobAnnotations = try context.fetch(FetchDescriptor<CachedInstrumentJobAnnotation>()).map { item in
            try PortableInstrumentJobAnnotationRecordV1(
                exporting: item,
                resolvedUsageID: item.instrumentUsageServerID.flatMap { usageIDsByServerID[$0] }
            )
        }
        _ = try uniqueIDs(instrumentJobAnnotations.map(\.id))
        guard instrumentJobAnnotations.allSatisfy({ instrumentJobIDs.contains($0.instrumentJobId) }) else {
            throw Failure.danglingReference
        }

        let jobNoteModels = try context.fetch(FetchDescriptor<CachedInstrumentJobNote>())
        let jobNotePairs = try jobNoteModels.compactMap { note -> (PortableInstrumentJobNoteRecordV1, String?)? in
            guard instrumentJobIDs.contains(note.instrumentJobClientID.uuidString.lowercased()) else { return nil }
            return (try PortableInstrumentJobNoteRecordV1(exporting: note), note.pendingFileName)
        }
        let instrumentJobNotes = jobNotePairs.map(\.0)
        _ = try uniqueIDs(instrumentJobNotes.map(\.id))

        let allColumns = try context.fetch(FetchDescriptor<CachedMetadataColumn>())
        let columnsByTableID = Dictionary(grouping: allColumns, by: \.metadataTableServerID)
        let metadataTableModels = try context.fetch(FetchDescriptor<CachedMetadataTable>())
        let annotationByTableID = Dictionary(
            try context.fetch(FetchDescriptor<CachedSessionAnnotationMetadataLink>()).map { ($0.metadataTableServerID, $0.sessionAnnotationClientID) },
            uniquingKeysWith: { first, _ in first }
        )
        var metadataTableIDsByServerID: [Int64: String] = [:]
        let metadataTables = try metadataTableModels.map { table -> PortableMetadataTableRecordV1 in
            let record = try PortableMetadataTableRecordV1(
                exporting: table,
                columns: columnsByTableID[table.serverID] ?? [],
                sessionAnnotationClientID: annotationByTableID[table.serverID]
            )
            if metadataTableIDsByServerID.updateValue(record.id, forKey: table.serverID) != nil {
                throw Failure.duplicateIdentifier
            }
            return record
        }
        _ = try uniqueIDs(metadataTables.map(\.id))
        let sessionAnnotationIDs = Set(annotations.filter { $0.stepId == nil }.map(\.id))
        guard metadataTables.allSatisfy({
            $0.instrumentJobId.map(instrumentJobIDs.contains) != false && $0.sessionAnnotationId.map(sessionAnnotationIDs.contains) != false
        }) else {
            throw Failure.danglingReference
        }

        let metadataTableTemplates = try context.fetch(FetchDescriptor<CachedMetadataTableTemplate>()).map { item in
            try PortableMetadataTableTemplateRecordV1(
                exporting: item,
                resolvedLabGroupID: item.labGroupServerID.flatMap { labGroupIDsByServerID[$0] }
            )
        }
        _ = try uniqueIDs(metadataTableTemplates.map(\.id))

        let favouriteMetadataOptions = try context.fetch(FetchDescriptor<CachedFavouriteMetadataOption>()).map { item in
            try PortableFavouriteMetadataOptionRecordV1(
                exporting: item,
                resolvedLabGroupID: item.labGroupID.flatMap { labGroupIDsByServerID[$0] }
            )
        }
        _ = try uniqueIDs(favouriteMetadataOptions.map(\.id))

        let projectIDsByServerID = Dictionary(projectModels.compactMap { model in
            model.serverID.map { ($0, model.clientID.uuidString.lowercased()) }
        }, uniquingKeysWith: { first, _ in first })
        let protocolIDsByServerID = Dictionary(models.compactMap { model in
            model.serverID.map { ($0, model.clientID.uuidString.lowercased()) }
        }, uniquingKeysWith: { first, _ in first })
        let transcriptionTerms = try context.fetch(FetchDescriptor<CachedTranscriptionTerm>()).compactMap { term -> PortableTranscriptionTermRecordV1? in
            let projectID = term.projectClientID.map { $0.uuidString.lowercased() }.flatMap { projectIDs.contains($0) ? $0 : nil }
                ?? term.projectServerID.flatMap { projectIDsByServerID[$0] }
            let protocolID = term.protocolClientID.map { $0.uuidString.lowercased() }.flatMap { protocolIDs.contains($0) ? $0 : nil }
                ?? term.protocolServerID.flatMap { protocolIDsByServerID[$0] }
            switch term.scope {
            case .project where projectID == nil && term.projectServerID == nil:
                return nil
            case .protocol where protocolID == nil && term.protocolServerID == nil:
                return nil
            default:
                return try PortableTranscriptionTermRecordV1(exporting: term, resolvedProjectID: projectID, resolvedProtocolID: protocolID)
            }
        }
        _ = try uniqueIDs(transcriptionTerms.map(\.id))

        let samplePools = try context.fetch(FetchDescriptor<CachedSamplePool>()).map { pool in
            try PortableSamplePoolRecordV1(
                exporting: pool,
                resolvedTableID: metadataTableIDsByServerID[pool.metadataTableServerID]
            )
        }
        _ = try uniqueIDs(samplePools.map(\.id))

        let protocolRatings = try context.fetch(FetchDescriptor<CachedProtocolRating>()).map { rating in
            try PortableProtocolRatingRecordV1(
                exporting: rating,
                resolvedProtocolID: protocolsByServerID[rating.protocolServerID]?.uuidString.lowercased()
            )
        }
        _ = try uniqueIDs(protocolRatings.map(\.id))

        let stepVariations = try context.fetch(FetchDescriptor<CachedStepVariation>()).map { variation in
            try PortableStepVariationRecordV1(
                exporting: variation,
                resolvedStepID: stepIDsByServerID[variation.stepServerID],
                resolvedSessionID: variation.sessionServerID.flatMap { sessionIDsByServerID[$0] }
            )
        }
        _ = try uniqueIDs(stepVariations.map(\.id))

        let folderModels = try context.fetch(FetchDescriptor<CachedAnnotationFolder>())
        var folderIDsByServerID: [Int64: String] = [:]
        for folder in folderModels {
            let localID = try PortableAnnotationFolderRecordV1.localID(forServerID: folder.serverID)
            if folderIDsByServerID.updateValue(localID, forKey: folder.serverID) != nil {
                throw Failure.duplicateIdentifier
            }
        }
        let annotationFolderAuthors = context.recordAuthors(.annotationFolder)
        let annotationFolders = try folderModels.map { folder in
            try PortableAnnotationFolderRecordV1(
                exporting: folder,
                resolvedParentID: folder.parentFolderServerID.flatMap { folderIDsByServerID[$0] },
                resolvedSessionID: folder.sessionServerID.flatMap { sessionIDsByServerID[$0] }
            ).authored(by: annotationFolderAuthors[folder.serverID])
        }
        _ = try uniqueIDs(annotationFolders.map(\.id))

        let folderAnnotationAuthors = context.recordAuthors(.folderAnnotation)
        let folderAnnotations = try context.fetch(FetchDescriptor<CachedFolderAnnotation>()).map { item in
            try PortableFolderAnnotationRecordV1(
                exporting: item,
                resolvedFolderID: folderIDsByServerID[item.folderServerID]
            ).authored(by: folderAnnotationAuthors[item.serverID])
        }
        _ = try uniqueIDs(folderAnnotations.map(\.id))

        let timeKeeperAuthors = context.recordAuthors(.timeKeeper)
        let timeKeepers = try context.fetch(FetchDescriptor<CachedTimeKeeper>()).map {
            try PortableTimeKeeperRecordV1(exporting: $0).authored(by: $0.serverID.flatMap { timeKeeperAuthors[$0] })
        }
        _ = try uniqueIDs(timeKeepers.map(\.id))
        guard timeKeepers.allSatisfy({ sessionIDs.contains($0.sessionId) && $0.stepId.map(stepIDs.contains) != false }) else {
            throw Failure.danglingReference
        }

        let pendingDirectory = directory.appendingPathComponent("pending", isDirectory: true)
        let names = annotationPairs.compactMap(\.1) + jobNotePairs.compactMap(\.1)
        guard Set(names).count == names.count, names.allSatisfy({
            !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("/")
        }) else { throw Failure.invalidPendingFile }
        try PendingAnnotationFileStorage.copyForRecovery(
            fileNames: Set(names),
            to: pendingDirectory,
            contextKey: attachmentContextKey,
            allowLegacyFallback: allowLegacyAttachmentFallback
        )

        var attachments: [NotebookBackupPayload.Source] = []
        var excluded: Set<String> = []
        let attachmentPairs = annotationPairs.map { ($0.0.attachment, $0.1) } + jobNotePairs.map { ($0.0.attachment, $0.1) }
        for (recordAttachment, filename) in attachmentPairs {
            guard let attachment = recordAttachment else { continue }
            if let filename {
                attachments.append(.init(kind: .attachment, identifier: attachment.id, file: pendingDirectory.appendingPathComponent(filename)))
            } else if let downloadedURL = downloadedServerAttachments[attachment.id],
                      FileManager.default.fileExists(atPath: downloadedURL.path) {
                attachments.append(.init(kind: .attachment, identifier: attachment.id, file: downloadedURL))
            } else {
                excluded.insert(attachment.id)
            }
        }
        let included = Set(attachments.map(\.identifier))
        for annotation in annotations {
            try annotation.validateAttachmentCoverage(included: included, excluded: excluded)
        }
        guard Set(annotations.map(\.id)).isDisjoint(with: instrumentJobNotes.map(\.id)) else {
            throw Failure.duplicateIdentifier
        }
        for note in instrumentJobNotes {
            try note.validateAttachmentCoverage(included: included, excluded: excluded)
        }

        let operations = try context.fetch(FetchDescriptor<OutboxEntry>()).map {
            try PortablePendingOperationV1(exporting: $0)
        }
        _ = try uniqueIDs(operations.map(\.id))
        for operation in operations {
            try operation.requireAttachments(included: included)
        }

        return Contents(
            provenance: provenance,
            projects: projects, labGroups: labGroups, storageObjects: storageObjects,
            storedReagents: storedReagents, reagentActions: reagentActions,
            storedReagentAnnotations: storedReagentAnnotations, reagentSubscriptions: reagentSubscriptions,
            instruments: instruments, instrumentUsages: instrumentUsages, maintenanceLogs: maintenanceLogs,
            instrumentJobs: instrumentJobs, instrumentJobAnnotations: instrumentJobAnnotations,
            instrumentJobNotes: instrumentJobNotes,
            metadataTables: metadataTables, metadataTableTemplates: metadataTableTemplates,
            favouriteMetadataOptions: favouriteMetadataOptions, transcriptionTerms: transcriptionTerms, samplePools: samplePools,
            protocols: protocols, protocolRatings: protocolRatings, stepVariations: stepVariations,
            sessions: sessions, reagents: reagents, stepReagents: links,
            annotations: annotations, annotationFolders: annotationFolders, folderAnnotations: folderAnnotations,
            timeKeepers: timeKeepers, pendingOperations: operations,
            attachments: attachments.sorted { $0.identifier < $1.identifier }, excluded: excluded
        )
    }

    private static func records<T: Encodable & Identifiable>(
        _ identifier: String, _ values: [T], in directory: URL, orderedBy: ((T, T) -> Bool)? = nil
    ) throws -> NotebookBackupPayload.Source? where T.ID == String {
        guard !values.isEmpty else { return nil }
        let url = directory.appendingPathComponent(identifier)
        guard FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let output = try FileHandle(forWritingTo: url)
        defer { try? output.close() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        for value in values.sorted(by: orderedBy ?? { $0.id < $1.id }) {
            try Task.checkCancellation()
            try output.write(contentsOf: encoder.encode(value))
            try output.write(contentsOf: Data([10]))
        }
        try output.close()
        return .init(kind: .records, identifier: identifier, file: url)
    }

    private static func uniqueIDs(_ ids: [String]) throws -> Set<String> {
        let unique = Set(ids)
        guard unique.count == ids.count else { throw Failure.duplicateIdentifier }
        return unique
    }

    private struct Contents {
        let provenance: [PortableNotebookProvenanceRecordV1]
        let projects: [PortableProjectRecordV1]
        let labGroups: [PortableLabGroupRecordV1]
        let storageObjects: [PortableStorageObjectRecordV1]
        let storedReagents: [PortableStoredReagentRecordV1]
        let reagentActions: [PortableReagentActionRecordV1]
        let storedReagentAnnotations: [PortableStoredReagentAnnotationRecordV1]
        let reagentSubscriptions: [PortableReagentSubscriptionRecordV1]
        let instruments: [PortableInstrumentRecordV1]
        let instrumentUsages: [PortableInstrumentUsageRecordV1]
        let maintenanceLogs: [PortableMaintenanceLogRecordV1]
        let instrumentJobs: [PortableInstrumentJobRecordV1]
        let instrumentJobAnnotations: [PortableInstrumentJobAnnotationRecordV1]
        let instrumentJobNotes: [PortableInstrumentJobNoteRecordV1]
        let metadataTables: [PortableMetadataTableRecordV1]
        let metadataTableTemplates: [PortableMetadataTableTemplateRecordV1]
        let favouriteMetadataOptions: [PortableFavouriteMetadataOptionRecordV1]
        let transcriptionTerms: [PortableTranscriptionTermRecordV1]
        let samplePools: [PortableSamplePoolRecordV1]
        let protocols: [PortableProtocolRecordV1]
        let protocolRatings: [PortableProtocolRatingRecordV1]
        let stepVariations: [PortableStepVariationRecordV1]
        let sessions: [PortableSessionRecordV1]
        let reagents: [PortableReagentRecordV1]
        let stepReagents: [PortableStepReagentRecordV1]
        let annotations: [PortableAnnotationRecordV1]
        let annotationFolders: [PortableAnnotationFolderRecordV1]
        let folderAnnotations: [PortableFolderAnnotationRecordV1]
        let timeKeepers: [PortableTimeKeeperRecordV1]
        let pendingOperations: [PortablePendingOperationV1]
        let attachments: [NotebookBackupPayload.Source]
        let excluded: Set<String>
    }
}

extension PortableProtocolRecordV1: Identifiable {}
extension PortableSessionRecordV1: Identifiable {}
extension PortableReagentRecordV1: Identifiable {}
extension PortableStepReagentRecordV1: Identifiable {}
extension PortableAnnotationRecordV1: Identifiable {}
