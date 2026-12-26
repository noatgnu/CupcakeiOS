import CupcakeModels
import Foundation
import SwiftData

@MainActor
enum NotebookBackupRestore {
    enum Failure: Error, Equatable {
        case invalidPassphrase
        case authenticationFailed
        case unsupportedVersion
        case malformedBackup
        case unsupportedRecordType(String)
        case duplicateIdentifier
        case danglingReference
        case missingAttachment
        case insufficientSpace
    }

    struct Result {
        let storeURL: URL
        let metadata: RestoredNotebookMetadata
    }

    private static let supportedRecordIdentifiers: Set<String> = [
        "notebook_provenance",
        "projects",
        "lab_groups",
        "storage_objects",
        "stored_reagents",
        "reagent_actions",
        "stored_reagent_annotations",
        "reagent_subscriptions",
        "instruments",
        "instrument_usages",
        "maintenance_logs",
        "instrument_jobs",
        "instrument_job_annotations",
        "metadata_tables",
        "metadata_table_templates",
        "favourite_metadata_options",
        "sample_pools",
        "sessions",
        "protocols",
        "protocol_ratings",
        "step_variations",
        "reagents",
        "step_reagents",
        "annotations",
        "annotation_folders",
        "folder_annotations",
        "time_keepers",
        "pending_operations",
        "transcription_terms",
        "instrument_job_notes",
    ]

    static func restore(
        from backupURL: URL,
        passphrase: String,
        into storeDirectory: URL,
        label: String? = nil,
        maximumPlaintextBytes: UInt64 = NotebookBackupEnvelope.maximumPayloadBytes,
        checklistStore: BenchChecklistStore = .shared
    ) throws -> Result {
        let files = FileManager.default
        let sourceSize = try backupURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        try ensureAvailableSpace(at: storeDirectory, requiredBytes: Int64(sourceSize) * 3 + 4_194_304)

        let stagingRoot = files.temporaryDirectory.appendingPathComponent("cupcake-restore-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: stagingRoot, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: stagingRoot) }

        let decryptedPayload = stagingRoot.appendingPathComponent("payload.bin")
        do {
            try NotebookBackupEnvelope.decrypt(
                from: backupURL,
                to: decryptedPayload,
                passphrase: passphrase,
                maximumPlaintextBytes: maximumPlaintextBytes
            )
        } catch let error as NotebookBackupEnvelope.Failure {
            throw mapEnvelopeFailure(error)
        }

        let extractedDir = stagingRoot.appendingPathComponent("extracted", isDirectory: true)
        let manifest: NotebookBackupPayload.Manifest
        do {
            manifest = try NotebookBackupPayload.extract(
                from: decryptedPayload,
                into: extractedDir,
                maximumExtractedBytes: maximumPlaintextBytes
            )
        } catch let error as NotebookBackupPayload.Failure {
            throw mapPayloadFailure(error)
        }

        for entry in manifest.entries where entry.kind == .records {
            guard supportedRecordIdentifiers.contains(entry.identifier) else {
                throw Failure.unsupportedRecordType(entry.identifier)
            }
        }

        let decoded = try decodeAndValidateRecords(in: extractedDir, manifest: manifest)

        let notebookID = UUID()
        let storeFileName = RestoredNotebookSummary.storeFileName(for: notebookID)
        let contextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: storeFileName)
        let finalStoreURL = storeDirectory.appendingPathComponent(storeFileName)
        var published = false
        defer {
            if !published {
                PendingAnnotationFileStorage.removeContext(contextKey)
                checklistStore.clearContext(contextKey)
                NotebookStoreUpdates.removeStoreFiles(at: finalStoreURL)
                try? files.removeItem(at: RestoredNotebookMetadata.sidecarURL(forStoreURL: finalStoreURL))
            }
        }

        let stagedStoreURL = stagingRoot.appendingPathComponent("Staged.store")
        let pendingFileMap = try stageAttachments(
            annotations: decoded.annotations,
            jobNotes: decoded.instrumentJobNotes,
            extractedDir: extractedDir,
            includedAttachmentIDs: decoded.includedAttachmentIDs,
            contextKey: contextKey
        )

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let configuration = ModelConfiguration(schema: schema, url: stagedStoreURL)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            let context = ModelContext(container)
            try insertAll(decoded: decoded, pendingFileMap: pendingFileMap, into: context)
            try context.save()
        }

        try files.createDirectory(at: storeDirectory, withIntermediateDirectories: true)
        try NotebookStoreUpdates.snapshot(source: stagedStoreURL, destination: finalStoreURL)

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let configuration = ModelConfiguration(schema: schema, url: finalStoreURL)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            let verifyContext = ModelContext(container)
            let restoredSessions = try verifyContext.fetchCount(FetchDescriptor<CachedSession>())
            let restoredProtocols = try verifyContext.fetchCount(FetchDescriptor<CachedProtocol>())
            let liveOutboxCount = try verifyContext.fetchCount(FetchDescriptor<OutboxEntry>())
            guard restoredSessions == decoded.sessions.count,
                  restoredProtocols == decoded.protocols.count,
                  liveOutboxCount == 0 else {
                throw Failure.malformedBackup
            }
        }

        let primaryProvenance = decoded.provenance.first
        let defaultLabel: String
        if let host = primaryProvenance?.baseUrl.flatMap(URL.init(string:))?.host, !host.isEmpty {
            defaultLabel = "Restored \(host)"
        } else {
            defaultLabel = "Restored Notebook"
        }

        let restoredAtMs = Int64((Date().timeIntervalSince1970 * 1_000.0).rounded())
        let metadata = RestoredNotebookMetadata(
            id: notebookID,
            label: label?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? label! : defaultLabel,
            storeFileName: storeFileName,
            restoredAt: Date(timeIntervalSince1970: Double(restoredAtMs) / 1_000.0),
            sourcePlatform: manifest.metadata.platform,
            sourceAppVersion: manifest.metadata.appVersion,
            sourceSchemaVersion: manifest.metadata.schemaVersion,
            sourceBaseURL: primaryProvenance?.baseUrl,
            sourceUsername: primaryProvenance?.username,
            excludedAttachmentIDs: manifest.metadata.excludedAttachments.sorted(),
            pausedPendingOperations: decoded.pendingOperations,
            recordCounts: decoded.counts
        )
        try metadata.save(forStoreURL: finalStoreURL)
        let validStepIDs = Set(decoded.protocols.flatMap { $0.sections.flatMap { $0.steps.map(\.id) } })
        let validStepReagentIDs = Set(decoded.stepReagents.map(\.id))
        for session in decoded.sessions {
            guard let sessionUUID = UUID(uuidString: session.id) else { continue }
            let filteredSteps = Set((session.completedStepIds ?? []).map { $0.lowercased() }.filter { validStepIDs.contains($0) })
            let filteredReagents = Set((session.completedStepReagentIds ?? []).map { $0.lowercased() }.filter { validStepReagentIDs.contains($0) })
            if !filteredSteps.isEmpty || !filteredReagents.isEmpty {
                checklistStore.setProgress(
                    BenchSessionChecklistProgress(
                        completedStepIDs: filteredSteps,
                        completedReagentIDs: filteredReagents
                    ),
                    for: sessionUUID,
                    contextKey: contextKey
                )
            }
        }
        published = true
        return Result(storeURL: finalStoreURL, metadata: metadata)
    }

    private struct DecodedNotebook {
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
        let includedAttachmentIDs: Set<String>

        var counts: [String: Int] {
            var dict: [String: Int] = [:]
            let pairs: [(String, Int)] = [
                ("notebook_provenance", provenance.count),
                ("projects", projects.count),
                ("lab_groups", labGroups.count),
                ("storage_objects", storageObjects.count),
                ("stored_reagents", storedReagents.count),
                ("reagent_actions", reagentActions.count),
                ("stored_reagent_annotations", storedReagentAnnotations.count),
                ("reagent_subscriptions", reagentSubscriptions.count),
                ("instruments", instruments.count),
                ("instrument_usages", instrumentUsages.count),
                ("maintenance_logs", maintenanceLogs.count),
                ("instrument_jobs", instrumentJobs.count),
                ("instrument_job_annotations", instrumentJobAnnotations.count),
                ("metadata_tables", metadataTables.count),
                ("metadata_table_templates", metadataTableTemplates.count),
                ("favourite_metadata_options", favouriteMetadataOptions.count),
                ("sample_pools", samplePools.count),
                ("protocols", protocols.count),
                ("protocol_ratings", protocolRatings.count),
                ("step_variations", stepVariations.count),
                ("sessions", sessions.count),
                ("reagents", reagents.count),
                ("step_reagents", stepReagents.count),
                ("annotations", annotations.count),
                ("annotation_folders", annotationFolders.count),
                ("folder_annotations", folderAnnotations.count),
                ("time_keepers", timeKeepers.count),
                ("pending_operations", pendingOperations.count),
                ("transcription_terms", transcriptionTerms.count),
                ("instrument_job_notes", instrumentJobNotes.count),
            ]
            for (key, value) in pairs where value > 0 {
                dict[key] = value
            }
            return dict
        }
    }

    private static func decodeAndValidateRecords(
        in extractedDir: URL,
        manifest: NotebookBackupPayload.Manifest
    ) throws -> DecodedNotebook {
        let provenance = try readNDJSON("notebook_provenance", in: extractedDir, decode: PortableNotebookProvenanceRecordV1.decode)
        let projects = try readNDJSON("projects", in: extractedDir, decode: PortableProjectRecordV1.decode)
        let labGroups = try readNDJSON("lab_groups", in: extractedDir, decode: PortableLabGroupRecordV1.decode)
        let storageObjects = try readNDJSON("storage_objects", in: extractedDir, decode: PortableStorageObjectRecordV1.decode)
        let storedReagents = try readNDJSON("stored_reagents", in: extractedDir, decode: PortableStoredReagentRecordV1.decode)
        let reagentActions = try readNDJSON("reagent_actions", in: extractedDir, decode: PortableReagentActionRecordV1.decode)
        let storedReagentAnnotations = try readNDJSON("stored_reagent_annotations", in: extractedDir, decode: PortableStoredReagentAnnotationRecordV1.decode)
        let reagentSubscriptions = try readNDJSON("reagent_subscriptions", in: extractedDir, decode: PortableReagentSubscriptionRecordV1.decode)
        let instruments = try readNDJSON("instruments", in: extractedDir, decode: PortableInstrumentRecordV1.decode)
        let instrumentUsages = try readNDJSON("instrument_usages", in: extractedDir, decode: PortableInstrumentUsageRecordV1.decode)
        let maintenanceLogs = try readNDJSON("maintenance_logs", in: extractedDir, decode: PortableMaintenanceLogRecordV1.decode)
        let instrumentJobs = try readNDJSON("instrument_jobs", in: extractedDir, decode: PortableInstrumentJobRecordV1.decode)
        let instrumentJobAnnotations = try readNDJSON("instrument_job_annotations", in: extractedDir, decode: PortableInstrumentJobAnnotationRecordV1.decode)
        let metadataTables = try readNDJSON("metadata_tables", in: extractedDir, decode: PortableMetadataTableRecordV1.decode)
        let metadataTableTemplates = try readNDJSON("metadata_table_templates", in: extractedDir, decode: PortableMetadataTableTemplateRecordV1.decode)
        let favouriteMetadataOptions = try readNDJSON("favourite_metadata_options", in: extractedDir, decode: PortableFavouriteMetadataOptionRecordV1.decode)
        let samplePools = try readNDJSON("sample_pools", in: extractedDir, decode: PortableSamplePoolRecordV1.decode)
        let protocols = try readNDJSON("protocols", in: extractedDir, decode: PortableProtocolRecordV1.decode)
        let protocolRatings = try readNDJSON("protocol_ratings", in: extractedDir, decode: PortableProtocolRatingRecordV1.decode)
        let stepVariations = try readNDJSON("step_variations", in: extractedDir, decode: PortableStepVariationRecordV1.decode)
        let sessions = try readNDJSON("sessions", in: extractedDir, decode: PortableSessionRecordV1.decode)
        let reagents = try readNDJSON("reagents", in: extractedDir, decode: PortableReagentRecordV1.decode)
        let stepReagents = try readNDJSON("step_reagents", in: extractedDir, decode: PortableStepReagentRecordV1.decode)
        let annotations = try readNDJSON("annotations", in: extractedDir, decode: PortableAnnotationRecordV1.decode)
        let annotationFolders = try readNDJSON("annotation_folders", in: extractedDir, decode: PortableAnnotationFolderRecordV1.decode)
        let folderAnnotations = try readNDJSON("folder_annotations", in: extractedDir, decode: PortableFolderAnnotationRecordV1.decode)
        let timeKeepers = try readNDJSON("time_keepers", in: extractedDir, decode: PortableTimeKeeperRecordV1.decode)
        let pendingOperations = try readNDJSON("pending_operations", in: extractedDir, decode: PortablePendingOperationV1.decode)
        let transcriptionTerms = try readNDJSON("transcription_terms", in: extractedDir, decode: PortableTranscriptionTermRecordV1.decode)
        let instrumentJobNotes = try readNDJSON("instrument_job_notes", in: extractedDir, decode: PortableInstrumentJobNoteRecordV1.decode)

        let projectIDs = try uniqueIDs(projects.map(\.id))
        let labGroupIDs = try uniqueIDs(labGroups.map(\.id))
        let storageObjectIDs = try uniqueIDs(storageObjects.map(\.id))
        let reagentIDs = try uniqueIDs(reagents.map(\.id))
        let storedReagentIDs = try uniqueIDs(storedReagents.map(\.id))
        _ = try uniqueIDs(reagentActions.map(\.id))
        _ = try uniqueIDs(storedReagentAnnotations.map(\.id))
        _ = try uniqueIDs(reagentSubscriptions.map(\.id))
        _ = try uniqueIDs(instruments.map(\.id))
        _ = try uniqueIDs(instrumentUsages.map(\.id))
        _ = try uniqueIDs(maintenanceLogs.map(\.id))
        let instrumentJobIDs = try uniqueIDs(instrumentJobs.map(\.id))
        _ = try uniqueIDs(instrumentJobAnnotations.map(\.id))
        _ = try uniqueIDs(metadataTables.map(\.id))
        _ = try uniqueIDs(metadataTableTemplates.map(\.id))
        _ = try uniqueIDs(favouriteMetadataOptions.map(\.id))
        _ = try uniqueIDs(samplePools.map(\.id))
        let protocolIDs = try uniqueIDs(protocols.map(\.id))
        let stepIDs = try uniqueIDs(protocols.flatMap { $0.sections.flatMap { $0.steps.map(\.id) } })
        _ = try uniqueIDs(protocolRatings.map(\.id))
        _ = try uniqueIDs(stepVariations.map(\.id))
        let sessionIDs = try uniqueIDs(sessions.map(\.id))
        _ = try uniqueIDs(stepReagents.map(\.id))
        _ = try uniqueIDs(annotations.map(\.id))
        _ = try uniqueIDs(annotationFolders.map(\.id))
        _ = try uniqueIDs(folderAnnotations.map(\.id))
        _ = try uniqueIDs(timeKeepers.map(\.id))
        _ = try uniqueIDs(pendingOperations.map(\.id))
        _ = try uniqueIDs(provenance.map(\.id))
        _ = try uniqueIDs(transcriptionTerms.map(\.id))
        let jobNoteIDs = try uniqueIDs(instrumentJobNotes.map(\.id))
        guard jobNoteIDs.isDisjoint(with: annotations.map(\.id)) else { throw Failure.malformedBackup }

        guard labGroups.allSatisfy({ $0.parentGroupId.map(labGroupIDs.contains) != false }),
              storageObjects.allSatisfy({ $0.parentStorageObjectId.map(storageObjectIDs.contains) != false }),
              sessions.allSatisfy({ $0.protocolIds.allSatisfy(protocolIDs.contains) }),
              stepReagents.allSatisfy({ stepIDs.contains($0.stepId) && reagentIDs.contains($0.reagentId) }),
              annotations.allSatisfy({ sessionIDs.contains($0.sessionId) && $0.stepId.map(stepIDs.contains) != false }),
              timeKeepers.allSatisfy({ sessionIDs.contains($0.sessionId) && $0.stepId.map(stepIDs.contains) != false }),
              storedReagents.allSatisfy({ $0.reagentId.map(reagentIDs.contains) != false && $0.storageObjectId.map(storageObjectIDs.contains) != false }),
              reagentActions.allSatisfy({ storedReagentIDs.contains($0.storedReagentId) }),
              instrumentJobs.allSatisfy({ $0.projectId.map(projectIDs.contains) != false }),
              instrumentJobAnnotations.allSatisfy({ instrumentJobIDs.contains($0.instrumentJobId) }),
              instrumentJobNotes.allSatisfy({ instrumentJobIDs.contains($0.instrumentJobId) }),
              metadataTables.allSatisfy({ $0.instrumentJobId.map(instrumentJobIDs.contains) != false }),
              metadataTables.allSatisfy({ table in
                  table.sessionAnnotationId.map { id in annotations.contains { $0.id == id && $0.stepId == nil } } != false
              }),
              transcriptionTerms.allSatisfy({ $0.projectId.map(projectIDs.contains) != false && $0.protocolId.map(protocolIDs.contains) != false }) else {
            throw Failure.danglingReference
        }

        let includedAttachmentIDs = Set(manifest.entries.filter { $0.kind == .attachment }.map(\.identifier))
        let excludedAttachmentIDs = Set(manifest.metadata.excludedAttachments)
        for annotation in annotations {
            do {
                try annotation.validateAttachmentCoverage(included: includedAttachmentIDs, excluded: excludedAttachmentIDs)
            } catch {
                throw Failure.missingAttachment
            }
        }
        for note in instrumentJobNotes {
            do {
                try note.validateAttachmentCoverage(included: includedAttachmentIDs, excluded: excludedAttachmentIDs)
            } catch {
                throw Failure.missingAttachment
            }
        }
        for operation in pendingOperations {
            do {
                try operation.requireAttachments(included: includedAttachmentIDs)
            } catch {
                throw Failure.missingAttachment
            }
        }

        return DecodedNotebook(
            provenance: provenance,
            projects: projects,
            labGroups: labGroups,
            storageObjects: storageObjects,
            storedReagents: storedReagents,
            reagentActions: reagentActions,
            storedReagentAnnotations: storedReagentAnnotations,
            reagentSubscriptions: reagentSubscriptions,
            instruments: instruments,
            instrumentUsages: instrumentUsages,
            maintenanceLogs: maintenanceLogs,
            instrumentJobs: instrumentJobs,
            instrumentJobAnnotations: instrumentJobAnnotations,
            instrumentJobNotes: instrumentJobNotes,
            metadataTables: metadataTables,
            metadataTableTemplates: metadataTableTemplates,
            favouriteMetadataOptions: favouriteMetadataOptions,
            transcriptionTerms: transcriptionTerms,
            samplePools: samplePools,
            protocols: protocols,
            protocolRatings: protocolRatings,
            stepVariations: stepVariations,
            sessions: sessions,
            reagents: reagents,
            stepReagents: stepReagents,
            annotations: annotations,
            annotationFolders: annotationFolders,
            folderAnnotations: folderAnnotations,
            timeKeepers: timeKeepers,
            pendingOperations: pendingOperations,
            includedAttachmentIDs: includedAttachmentIDs
        )
    }

    private static func stageAttachments(
        annotations: [PortableAnnotationRecordV1],
        jobNotes: [PortableInstrumentJobNoteRecordV1] = [],
        extractedDir: URL,
        includedAttachmentIDs: Set<String>,
        contextKey: String
    ) throws -> [String: String] {
        var pendingFileMap: [String: String] = [:]
        let annotationExtensions = annotations.compactMap { ann -> (String, String)? in
            guard let attachment = ann.attachment else { return nil }
            return (attachment.id, attachment.fileExtension ?? defaultExtension(for: ann.annotationType))
        }
        let jobNoteExtensions = jobNotes.compactMap { note -> (String, String)? in
            guard let attachment = note.attachment else { return nil }
            return (attachment.id, attachment.fileExtension ?? defaultExtension(for: note.annotationType))
        }
        let extensionsByID = Dictionary(annotationExtensions + jobNoteExtensions, uniquingKeysWith: { first, _ in first })
        for attachmentID in includedAttachmentIDs.sorted() {
            guard let uuid = UUID(uuidString: attachmentID) else { throw Failure.malformedBackup }
            let sourceFile = extractedDir.appendingPathComponent("attachments/\(attachmentID).bin")
            guard FileManager.default.fileExists(atPath: sourceFile.path) else { throw Failure.missingAttachment }
            let ext = extensionsByID[attachmentID] ?? "bin"
            let fileName = try PendingAnnotationFileStorage.persist(
                sourceFile,
                clientID: uuid,
                fileExtension: ext,
                contextKey: contextKey
            )
            pendingFileMap[attachmentID] = fileName
        }
        return pendingFileMap
    }

    private static func insertAll(
        decoded: DecodedNotebook,
        pendingFileMap: [String: String],
        into context: ModelContext
    ) throws {
        if let prov = decoded.provenance.first {
            context.insert(InstanceMetadata(
                singletonKey: "singleton",
                currentUserID: prov.currentUserServerId.flatMap(Int64.init),
                isStaff: prov.isStaff,
                baseURLString: prov.baseUrl,
                username: prov.username,
                email: prov.email,
                firstName: prov.firstName,
                lastName: prov.lastName,
                isForceOffline: true,
                defaultSDRFSchemaOverride: prov.defaultSdrfSchema
            ))
        }

        for record in decoded.projects {
            guard let clientID = UUID(uuidString: record.id) else { throw Failure.malformedBackup }
            let created = date(fromUnixMs: record.createdAtUnixMs)
            context.insert(CachedProject(
                clientID: clientID,
                serverID: record.sourceServerId.flatMap(Int64.init),
                projectName: record.name,
                projectDescription: record.description,
                createdAt: created,
                updatedAt: record.updatedAtUnixMs.map(date(fromUnixMs:)) ?? created
            ))
        }

        for record in decoded.labGroups {
            guard let serverID = Int64(record.sourceServerId) else { throw Failure.malformedBackup }
            context.insert(CachedLabGroup(
                serverID: serverID,
                name: record.name,
                groupDescription: record.description,
                parentGroupServerID: record.parentGroupServerId.flatMap(Int64.init),
                fullPathNames: record.fullPathNames ?? [],
                creatorServerID: record.creatorServerId.flatMap(Int64.init),
                creatorName: record.creatorName,
                isActive: record.isActive,
                allowMemberInvites: record.allowMemberInvites,
                allowProcessJobs: record.allowProcessJobs,
                memberCount: Int(record.memberCount),
                subGroupsCount: Int(record.subGroupsCount),
                isCreator: record.isCreator,
                isMember: record.isMember,
                canInvite: record.canInvite,
                canManage: record.canManage,
                canProcessJobs: record.canProcessJobs,
                createdAt: record.createdAtUnixMs.map(date(fromUnixMs:)) ?? Date(),
                updatedAt: record.updatedAtUnixMs.map(date(fromUnixMs:)) ?? Date()
            ))
        }

        for record in decoded.storageObjects {
            guard let serverID = Int64(record.sourceServerId) else { throw Failure.malformedBackup }
            context.insert(CachedStorageObject(
                serverID: serverID,
                objectType: record.objectType,
                objectName: record.name,
                objectDescription: record.description,
                storedAtServerID: record.parentStorageObjectServerId.flatMap(Int64.init),
                accessLabGroups: record.accessLabGroupServerIds.compactMap(Int64.init),
                pngBase64: record.pngBase64,
                createdAt: record.createdAtUnixMs.map(date(fromUnixMs:)) ?? Date(),
                updatedAt: record.updatedAtUnixMs.map(date(fromUnixMs:)) ?? Date()
            ))
        }

        for record in decoded.reagents {
            guard let clientID = UUID(uuidString: record.id) else { throw Failure.malformedBackup }
            context.insert(CachedReagent(
                clientID: clientID,
                serverID: record.sourceServerId.flatMap(Int64.init),
                name: record.name,
                unit: record.unit,
                createdAt: record.createdAtUnixMs.map(date(fromUnixMs:)) ?? Date(),
                updatedAt: record.updatedAtUnixMs.map(date(fromUnixMs:)) ?? Date()
            ))
        }

        for record in decoded.storedReagents {
            guard let clientID = UUID(uuidString: record.id) else { throw Failure.malformedBackup }
            let created = date(fromUnixMs: record.createdAtUnixMs)
            context.insert(CachedStoredReagent(
                clientID: clientID,
                serverID: record.sourceServerId.flatMap(Int64.init),
                reagentServerID: record.reagentServerId.flatMap(Int64.init),
                reagentClientID: record.reagentId.flatMap(UUID.init(uuidString:)),
                reagentName: record.reagentName,
                reagentUnit: record.reagentUnit,
                storageObjectServerID: record.storageObjectServerId.flatMap(Int64.init),
                storageObjectName: record.storageObjectName,
                quantity: record.quantity,
                currentQuantity: record.currentQuantity ?? record.quantity,
                barcode: record.barcode,
                expirationDate: record.expirationDate,
                lowStockThreshold: record.lowStockThreshold,
                molecularWeight: record.molecularWeight,
                notes: record.notes,
                shareable: record.shareable,
                accessAll: record.accessAll,
                accessUsers: record.accessUserServerIds.compactMap(Int64.init),
                accessLabGroups: record.accessLabGroupServerIds.compactMap(Int64.init),
                notifyOnLowStock: record.notifyOnLowStock,
                pngBase64: record.pngBase64,
                metadataTableServerID: record.metadataTableServerId.flatMap(Int64.init),
                createdAt: created,
                updatedAt: record.updatedAtUnixMs.map(date(fromUnixMs:)) ?? created
            ))
        }

        for record in decoded.reagentActions {
            guard let clientID = UUID(uuidString: record.id),
                  let storedID = UUID(uuidString: record.storedReagentId) else { throw Failure.malformedBackup }
            if let authorRecordID = record.sourceServerId.flatMap(Int64.init) {
                context.setRecordAuthor(.reagentAction, serverID: authorRecordID, authorServerID: record.createdByServerId.flatMap(Int64.init), authorUsername: record.createdByUsername)
            }
            context.insert(CachedReagentAction(
                clientID: clientID,
                serverID: record.sourceServerId.flatMap(Int64.init),
                storedReagentClientID: storedID,
                actionType: record.actionType,
                quantity: record.quantity,
                notes: record.notes,
                sessionServerID: record.sessionServerId.flatMap(Int64.init),
                stepServerID: record.stepServerId.flatMap(Int64.init),
                stepReagentServerID: record.stepReagentServerId.flatMap(Int64.init),
                createdAt: date(fromUnixMs: record.createdAtUnixMs)
            ))
        }

        for record in decoded.storedReagentAnnotations {
            guard let serverID = Int64(record.sourceServerId),
                  let storedServerID = Int64(record.storedReagentServerId),
                  let folderServerID = Int64(record.folderServerId) else { throw Failure.malformedBackup }
            context.setRecordAuthor(.storedReagentAnnotation, serverID: serverID, authorServerID: record.createdByServerId.flatMap(Int64.init), authorUsername: record.createdByUsername)
            context.insert(CachedStoredReagentAnnotation(
                serverID: serverID,
                storedReagentServerID: storedServerID,
                folderServerID: folderServerID,
                folderName: record.folderName,
                annotationText: record.text,
                annotationType: record.type,
                scratched: record.scratched
            ))
        }

        for record in decoded.reagentSubscriptions {
            guard let serverID = Int64(record.sourceServerId),
                  let storedServerID = Int64(record.storedReagentServerId) else { throw Failure.malformedBackup }
            context.insert(CachedReagentSubscription(
                storedReagentServerID: storedServerID,
                serverID: serverID,
                notifyOnLowStock: record.notifyOnLowStock,
                notifyOnExpiry: record.notifyOnExpiry
            ))
        }

        for record in decoded.instruments {
            guard let serverID = Int64(record.sourceServerId) else { throw Failure.malformedBackup }
            context.insert(CachedInstrument(
                serverID: serverID,
                instrumentName: record.name,
                instrumentDescription: record.description,
                enabled: record.enabled,
                acceptsBookings: record.acceptsBookings,
                allowOverlappingBookings: record.allowOverlappingBookings,
                maintenanceOverdue: record.maintenanceOverdue,
                metadataTableServerID: record.metadataTableServerId.flatMap(Int64.init),
                ownerServerID: record.ownerServerId.flatMap(Int64.init),
                isVaulted: record.isVaulted ?? false,
                createdAt: record.createdAtUnixMs.map(date(fromUnixMs:)) ?? Date(),
                updatedAt: record.updatedAtUnixMs.map(date(fromUnixMs:)) ?? Date()
            ))
        }

        for record in decoded.instrumentUsages {
            guard let clientID = UUID(uuidString: record.id),
                  let instrumentServerID = Int64(record.instrumentServerId) else { throw Failure.malformedBackup }
            if let authorRecordID = record.sourceServerId.flatMap(Int64.init) {
                context.setRecordAuthor(.instrumentUsage, serverID: authorRecordID, authorServerID: record.createdByServerId.flatMap(Int64.init), authorUsername: record.createdByUsername)
            }
            let isoFormatter = ISO8601DateFormatter()
            context.insert(CachedInstrumentUsage(
                clientID: clientID,
                serverID: record.sourceServerId.flatMap(Int64.init),
                instrumentServerID: instrumentServerID,
                instrumentName: record.instrumentName ?? "",
                timeStarted: record.timeStartedIso ?? record.timeStartedUnixMs.map { isoFormatter.string(from: date(fromUnixMs: $0)) },
                timeEnded: record.timeEndedIso ?? record.timeEndedUnixMs.map { isoFormatter.string(from: date(fromUnixMs: $0)) },
                usageDescription: record.description,
                approved: record.approved,
                maintenance: record.maintenance
            ))
        }

        for record in decoded.maintenanceLogs {
            guard let serverID = Int64(record.sourceServerId),
                  let instrumentServerID = Int64(record.instrumentServerId) else { throw Failure.malformedBackup }
            context.insert(CachedMaintenanceLog(
                serverID: serverID,
                instrumentServerID: instrumentServerID,
                instrumentName: record.instrumentName,
                maintenanceDate: record.maintenanceDate,
                maintenanceType: record.maintenanceType,
                status: record.status,
                maintenanceDescription: record.description,
                maintenanceNotes: record.notes,
                isTemplate: record.isTemplate
            ))
        }

        for record in decoded.instrumentJobs {
            guard let clientID = UUID(uuidString: record.id) else { throw Failure.malformedBackup }
            context.insert(CachedInstrumentJob(
                clientID: clientID,
                serverID: record.sourceServerId.flatMap(Int64.init),
                jobName: record.jobName,
                jobType: record.jobType,
                status: record.status,
                projectClientID: record.projectId.flatMap(UUID.init(uuidString:)),
                instrumentServerID: record.instrumentServerId.flatMap(Int64.init),
                submittedAt: record.submittedAt,
                completedAt: record.completedAt,
                metadataTableServerID: record.metadataTableServerId.flatMap(Int64.init),
                labGroupServerID: record.labGroupServerId.flatMap(Int64.init),
                staffServerIDs: record.staffServerIds.compactMap(Int64.init),
                staffUsernames: record.staffUsernames,
                canEditStaffOnlyColumns: record.canEditStaffOnlyColumns,
                funder: record.funder,
                costCenter: record.costCenter,
                createdAt: date(fromUnixMs: record.createdAtUnixMs),
                updatedAt: date(fromUnixMs: record.updatedAtUnixMs),
                ownerServerID: record.ownerServerId.flatMap(Int64.init),
                ownerUsername: record.ownerUsername
            ))
        }

        for record in decoded.instrumentJobAnnotations {
            guard let serverID = Int64(record.sourceServerId),
                  let jobClientID = UUID(uuidString: record.instrumentJobId) else { throw Failure.malformedBackup }
            context.insert(CachedInstrumentJobAnnotation(
                serverID: serverID,
                instrumentJobClientID: jobClientID,
                annotationText: record.text,
                annotationType: record.type,
                role: record.role,
                order: Int(record.order),
                instrumentUsageServerID: record.instrumentUsageServerId.flatMap(Int64.init)
            ))
        }

        for record in decoded.instrumentJobNotes {
            guard let noteID = UUID(uuidString: record.id),
                  let jobClientID = UUID(uuidString: record.instrumentJobId) else { throw Failure.malformedBackup }
            let pendingFileName = record.attachment.flatMap { pendingFileMap[$0.id] }
            context.insert(CachedInstrumentJobNote(
                clientID: noteID,
                serverID: record.sourceServerId.flatMap(Int64.init),
                annotationServerID: record.sourceAnnotationServerId.flatMap(Int64.init),
                instrumentJobClientID: jobClientID,
                annotationText: record.text,
                annotationType: record.annotationType,
                role: record.role,
                order: Int(record.order),
                authorUsername: record.createdByUsername,
                transcription: record.transcription,
                language: record.language,
                translation: record.translation,
                transcribed: record.transcribed ?? (record.transcription != nil),
                pendingFileName: pendingFileName,
                hasFile: record.attachment != nil,
                scratched: record.scratched,
                canEdit: record.canEdit ?? (record.sourceServerId == nil),
                canDelete: record.canDelete ?? (record.sourceServerId == nil),
                createdAt: record.createdAtISO
            ))
        }

        var nextSyntheticTableID: Int64 = -1
        var seenTableServerIDs: Set<Int64> = []
        var seenColumnServerIDs: Set<Int64> = []
        var nextSyntheticColID: Int64 = -10_000
        for record in decoded.metadataTables {
            let tableServerID: Int64
            if let parsed = record.sourceServerId.flatMap(Int64.init), seenTableServerIDs.insert(parsed).inserted {
                tableServerID = parsed
            } else {
                tableServerID = nextSyntheticTableID
                nextSyntheticTableID -= 1
            }
            context.insert(CachedMetadataTable(
                serverID: tableServerID,
                name: record.name,
                tableDescription: record.description,
                sampleCount: Int(record.sampleCount),
                version: record.version ?? "1.0",
                ownerUsername: record.ownerUsername,
                labGroupName: record.labGroupName,
                isPublished: record.isPublished ?? false,
                canEdit: record.canEdit,
                instrumentJobClientID: record.instrumentJobId.flatMap(UUID.init(uuidString:))
            ))
            if let annotationClientID = record.sessionAnnotationId.flatMap(UUID.init(uuidString:)) {
                context.insert(CachedSessionAnnotationMetadataLink(sessionAnnotationClientID: annotationClientID, metadataTableServerID: tableServerID))
            }
            for col in record.columns {
                let colServerID: Int64
                if let parsed = col.sourceServerId.flatMap(Int64.init), seenColumnServerIDs.insert(parsed).inserted {
                    colServerID = parsed
                } else if let temp = col.localTempColumnId.flatMap(Int64.init), seenColumnServerIDs.insert(temp).inserted {
                    colServerID = temp
                } else {
                    colServerID = nextSyntheticColID
                    nextSyntheticColID -= 1
                }
                context.insert(CachedMetadataColumn(
                    serverID: colServerID,
                    metadataTableServerID: tableServerID,
                    name: col.name,
                    displayName: col.displayName,
                    type: col.type,
                    columnPosition: Int(col.columnPosition),
                    value: col.value,
                    notApplicable: col.notApplicable,
                    notAvailable: col.notAvailable,
                    mandatory: col.mandatory,
                    hidden: col.hidden,
                    readonly: col.readonly,
                    ontologyType: col.ontologyType,
                    staffOnly: col.staffOnly,
                    modifiers: col.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) }
                ))
            }
        }

        for record in decoded.metadataTableTemplates {
            guard let serverID = Int64(record.sourceServerId) else { throw Failure.malformedBackup }
            context.insert(CachedMetadataTableTemplate(
                serverID: serverID,
                name: record.name,
                templateDescription: record.description,
                ownerUsername: record.ownerUsername,
                visibility: record.visibility,
                isDefault: record.isDefault,
                columnCount: Int(record.columnCount),
                labGroupServerID: record.labGroupServerId.flatMap(Int64.init),
                canEdit: record.canEdit,
                canDelete: record.canDelete,
                schemaNames: record.schemaNames,
                createdAt: record.createdAtUnixMs.map(date(fromUnixMs:)) ?? Date(),
                updatedAt: record.updatedAtUnixMs.map(date(fromUnixMs:)) ?? Date()
            ))
        }

        for record in decoded.favouriteMetadataOptions {
            guard let clientID = UUID(uuidString: record.id) else { throw Failure.malformedBackup }
            context.insert(CachedFavouriteMetadataOption(
                clientID: clientID,
                serverID: record.sourceServerId.flatMap(Int64.init),
                name: record.name,
                type: record.type,
                value: record.value,
                displayValue: record.displayValue,
                userID: record.userServerId.flatMap(Int64.init),
                userUsername: record.userUsername,
                labGroupID: record.labGroupServerId.flatMap(Int64.init),
                labGroupName: record.labGroupName,
                isGlobal: record.isGlobal,
                pendingDeletion: record.pendingDeletion
            ))
        }

        for record in decoded.transcriptionTerms {
            guard let clientID = UUID(uuidString: record.id), let scope = record.termScope else { throw Failure.malformedBackup }
            context.insert(CachedTranscriptionTerm(
                clientID: clientID,
                serverID: record.sourceServerId.flatMap(Int64.init),
                text: record.text,
                spokenForm: record.spokenForm,
                scope: scope,
                projectClientID: record.projectId.flatMap(UUID.init(uuidString:)),
                projectServerID: record.projectServerId.flatMap(Int64.init),
                protocolClientID: record.protocolId.flatMap(UUID.init(uuidString:)),
                protocolServerID: record.protocolServerId.flatMap(Int64.init),
                canEdit: record.canEdit,
                pendingDeletion: record.pendingDeletion,
                pendingUpdate: record.pendingUpdate,
                createdAt: date(fromUnixMs: record.createdAtUnixMs)
            ))
        }

        for record in decoded.samplePools {
            guard let serverID = Int64(record.sourceServerId),
                  let tableServerID = Int64(record.metadataTableServerId) else { throw Failure.malformedBackup }
            context.insert(CachedSamplePool(
                serverID: serverID,
                metadataTableServerID: tableServerID,
                poolName: record.poolName,
                poolDescription: record.poolDescription,
                pooledOnlySamples: record.pooledOnlySamples.map(Int.init),
                pooledAndIndependentSamples: record.pooledAndIndependentSamples.map(Int.init),
                isReference: record.isReference,
                sdrfValue: record.sdrfValue,
                totalSamples: Int(record.totalSamples)
            ))
        }

        for record in decoded.protocols {
            guard let protoID = UUID(uuidString: record.id) else { throw Failure.malformedBackup }
            if let protocolServerID = record.source.serverId.flatMap(Int64.init) {
                context.setRecordAuthor(.protocolModel, serverID: protocolServerID, authorServerID: record.source.ownerServerId.flatMap(Int64.init), authorUsername: record.source.ownerUsername)
            }
            let proto = CachedProtocol(
                clientID: protoID,
                serverID: record.source.serverId.flatMap(Int64.init),
                protocolTitle: record.title,
                protocolDescription: record.description,
                enabled: record.enabled,
                isLocallyAuthored: record.isLocallyAuthored,
                createdAt: date(fromUnixMs: record.createdAtUnixMs),
                updatedAt: date(fromUnixMs: record.updatedAtUnixMs),
                ownerServerID: record.source.ownerServerId.flatMap(Int64.init),
                editorServerIDs: (record.source.editorServerIds ?? []).compactMap(Int64.init),
                viewerServerIDs: (record.source.viewerServerIds ?? []).compactMap(Int64.init)
            )
            var restoredSections: [CachedProtocolSection] = []
            for sec in record.sections {
                guard let secID = UUID(uuidString: sec.id) else { throw Failure.malformedBackup }
                let sectionModel = CachedProtocolSection(
                    clientID: secID,
                    serverID: sec.sourceServerId.flatMap(Int64.init),
                    sectionDescription: sec.description,
                    order: Int(sec.order),
                    sectionDuration: sec.durationSeconds.map(Int.init),
                    protocolModel: proto
                )
                var restoredSteps: [CachedProtocolStep] = []
                for step in sec.steps {
                    guard let stepID = UUID(uuidString: step.id) else { throw Failure.malformedBackup }
                    let stepModel = CachedProtocolStep(
                        clientID: stepID,
                        serverID: step.sourceServerId.flatMap(Int64.init),
                        stepDescription: step.description,
                        order: Int(step.order),
                        stepDuration: step.durationSeconds.map(Int.init),
                        section: sectionModel
                    )
                    restoredSteps.append(stepModel)
                }
                sectionModel.steps = restoredSteps
                restoredSections.append(sectionModel)
            }
            proto.sections = restoredSections
            context.insert(proto)
        }

        for record in decoded.protocolRatings {
            guard let serverID = Int64(record.sourceServerId),
                  let protocolServerID = Int64(record.protocolServerId) else { throw Failure.malformedBackup }
            context.insert(CachedProtocolRating(
                protocolServerID: protocolServerID,
                serverID: serverID,
                complexityRating: Int(record.complexityRating),
                durationRating: Int(record.durationRating)
            ))
        }

        for record in decoded.stepVariations {
            guard let serverID = Int64(record.sourceServerId),
                  let stepServerID = Int64(record.stepServerId) else { throw Failure.malformedBackup }
            context.insert(CachedStepVariation(
                serverID: serverID,
                stepServerID: stepServerID,
                sessionServerID: record.sessionServerId.flatMap(Int64.init),
                variationDescription: record.description,
                variationDuration: Int(record.durationSeconds)
            ))
        }

        for record in decoded.sessions {
            guard let sessionID = UUID(uuidString: record.id) else { throw Failure.malformedBackup }
            if let sessionServerID = record.source.serverId.flatMap(Int64.init) {
                context.setRecordAuthor(.session, serverID: sessionServerID, authorServerID: record.source.ownerServerId.flatMap(Int64.init), authorUsername: record.source.ownerUsername)
            }
            let protocolClientIDs = record.protocolIds.compactMap(UUID.init(uuidString:))
            context.insert(CachedSession(
                clientID: sessionID,
                serverID: record.source.serverId.flatMap(Int64.init),
                uniqueID: record.source.uniqueId,
                name: record.name,
                enabled: record.enabled,
                isRunning: record.isRunning,
                status: record.status,
                projectServerIDs: record.source.projectServerIds?.compactMap(Int64.init),
                protocolServerIDs: record.source.protocolServerIds.compactMap(Int64.init),
                protocolClientIDs: protocolClientIDs,
                primaryProtocolClientID: protocolClientIDs.first,
                createdAt: date(fromUnixMs: record.createdAtUnixMs),
                ownerServerID: record.source.ownerServerId.flatMap(Int64.init),
                editorServerIDs: (record.source.editorServerIds ?? []).compactMap(Int64.init),
                viewerServerIDs: (record.source.viewerServerIds ?? []).compactMap(Int64.init)
            ))
        }

        for record in decoded.stepReagents {
            guard let linkID = UUID(uuidString: record.id),
                  let stepID = UUID(uuidString: record.stepId),
                  let reagentID = UUID(uuidString: record.reagentId) else { throw Failure.malformedBackup }
            context.insert(CachedStepReagent(
                clientID: linkID,
                serverID: record.sourceServerId.flatMap(Int64.init),
                stepClientID: stepID,
                reagentClientID: reagentID,
                quantity: record.quantity,
                scalable: record.scalable,
                scalableFactor: record.scalableFactor
            ))
        }

        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for record in decoded.annotations {
            guard let annID = UUID(uuidString: record.id),
                  let sessionID = UUID(uuidString: record.sessionId) else { throw Failure.malformedBackup }
            let createdISO = isoFormatter.string(from: date(fromUnixMs: record.createdAtUnixMs))
            let pendingFileName = record.attachment.flatMap { pendingFileMap[$0.id] }
            if let annotationServerID = record.sourceServerId.flatMap(Int64.init) {
                context.setRecordAuthor(
                    record.stepId == nil ? .sessionAnnotation : .stepAnnotation,
                    serverID: annotationServerID,
                    authorServerID: record.createdByServerId.flatMap(Int64.init),
                    authorUsername: record.createdByUsername
                )
            }
            if let rawStepID = record.stepId {
                guard let stepID = UUID(uuidString: rawStepID) else { throw Failure.malformedBackup }
                context.insert(CachedStepAnnotation(
                    clientID: annID,
                    serverID: record.sourceServerId.flatMap(Int64.init),
                    sessionClientID: sessionID,
                    stepClientID: stepID,
                    annotationText: record.text,
                    annotationType: record.annotationType,
                    order: Int(record.order),
                    transcription: record.transcription,
                    language: record.language,
                    translation: record.translation,
                    pendingFileName: pendingFileName,
                    scratched: record.scratched,
                    instrumentUsageServerID: record.sourceInstrumentUsageId.flatMap(Int64.init),
                    createdAt: createdISO
                ))
            } else {
                context.insert(CachedSessionAnnotation(
                    clientID: annID,
                    serverID: record.sourceServerId.flatMap(Int64.init),
                    sessionClientID: sessionID,
                    annotationText: record.text,
                    annotationType: record.annotationType,
                    order: Int(record.order),
                    transcription: record.transcription,
                    language: record.language,
                    translation: record.translation,
                    pendingFileName: pendingFileName,
                    scratched: record.scratched,
                    createdAt: createdISO
                ))
            }
        }

        for record in decoded.annotationFolders {
            guard let serverID = Int64(record.sourceServerId) else { throw Failure.malformedBackup }
            context.setRecordAuthor(.annotationFolder, serverID: serverID, authorServerID: record.createdByServerId.flatMap(Int64.init), authorUsername: record.createdByUsername)
            context.insert(CachedAnnotationFolder(
                serverID: serverID,
                folderName: record.folderName,
                parentFolderServerID: record.parentFolderServerId.flatMap(Int64.init),
                sessionServerID: record.sessionServerId.flatMap(Int64.init),
                childFoldersCount: Int(record.childFoldersCount),
                annotationsCount: Int(record.annotationsCount),
                canEdit: record.canEdit,
                canDelete: record.canDelete
            ))
        }

        for record in decoded.folderAnnotations {
            guard let serverID = Int64(record.sourceServerId),
                  let folderServerID = Int64(record.folderServerId) else { throw Failure.malformedBackup }
            context.setRecordAuthor(.folderAnnotation, serverID: serverID, authorServerID: record.createdByServerId.flatMap(Int64.init), authorUsername: record.createdByUsername)
            context.insert(CachedFolderAnnotation(
                serverID: serverID,
                folderServerID: folderServerID,
                annotationText: record.text,
                annotationType: record.type,
                transcribed: record.transcribed,
                transcription: record.transcription,
                language: record.language,
                translation: record.translation
            ))
        }

        for record in decoded.timeKeepers {
            guard let timerID = UUID(uuidString: record.id),
                  let sessionID = UUID(uuidString: record.sessionId) else { throw Failure.malformedBackup }
            if let authorRecordID = record.sourceServerId.flatMap(Int64.init) {
                context.setRecordAuthor(.timeKeeper, serverID: authorRecordID, authorServerID: record.createdByServerId.flatMap(Int64.init), authorUsername: record.createdByUsername)
            }
            context.insert(CachedTimeKeeper(
                clientID: timerID,
                serverID: record.sourceServerId.flatMap(Int64.init),
                sessionClientID: sessionID,
                stepClientID: record.stepId.flatMap(UUID.init(uuidString:)),
                started: record.started,
                startTime: record.startTimeIso,
                currentDuration: Int(record.currentDurationSeconds),
                originalDuration: Int(record.originalDurationSeconds)
            ))
        }
    }

    private static func readNDJSON<T>(
        _ identifier: String,
        in extractedDir: URL,
        decode: (Data) throws -> T
    ) throws -> [T] {
        let file = extractedDir.appendingPathComponent("records/\(identifier).ndjson")
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let data = try Data(contentsOf: file)
        var results: [T] = []
        for slice in data.split(separator: 10, omittingEmptySubsequences: true) {
            try Task.checkCancellation()
            do {
                results.append(try decode(Data(slice)))
            } catch {
                throw Failure.malformedBackup
            }
        }
        return results
    }

    private static func uniqueIDs(_ ids: [String]) throws -> Set<String> {
        let set = Set(ids)
        guard set.count == ids.count else { throw Failure.duplicateIdentifier }
        return set
    }

    private static func date(fromUnixMs unixMs: Int64) -> Date {
        Date(timeIntervalSince1970: Double(unixMs) / 1_000.0)
    }

    private static func defaultExtension(for annotationType: String) -> String {
        switch annotationType {
        case "image": return "jpg"
        case "audio": return "m4a"
        case "video": return "mp4"
        case "sketch": return "json"
        default: return "bin"
        }
    }

    private static func ensureAvailableSpace(at directory: URL, requiredBytes: Int64) throws {
        let probe = FileManager.default.fileExists(atPath: directory.path) ? directory : directory.deletingLastPathComponent()
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: probe.path),
           let freeBytes = attrs[.systemFreeSize] as? NSNumber,
           freeBytes.int64Value < requiredBytes {
            throw Failure.insufficientSpace
        }
    }

    private static func mapEnvelopeFailure(_ error: NotebookBackupEnvelope.Failure) -> Failure {
        switch error {
        case .invalidPassphrase: return .invalidPassphrase
        case .authenticationFailed: return .authenticationFailed
        case .unsupportedFormat: return .unsupportedVersion
        case .sizeLimitExceeded: return .insufficientSpace
        case .malformedFile, .randomGenerationFailed, .keyDerivationFailed: return .malformedBackup
        }
    }

    private static func mapPayloadFailure(_ error: NotebookBackupPayload.Failure) -> Failure {
        switch error {
        case .unsupportedRecordSchema: return .unsupportedVersion
        case .sizeLimitExceeded: return .insufficientSpace
        case .invalidManifest, .invalidContents: return .malformedBackup
        }
    }
}
