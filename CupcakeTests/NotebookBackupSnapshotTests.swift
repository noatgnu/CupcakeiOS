import CupcakeModels
import Foundation
import SwiftData
import Testing

@testable import Cupcake

@MainActor
struct NotebookBackupSnapshotTests {
    @Test func exportsPersistedRecordsAndOriginalAttachmentBytes() throws {
        try withStore { directory, source, context in
            let protocolModel = CachedProtocol(serverID: 12, protocolTitle: "Example", enabled: true)
            let section = CachedProtocolSection(order: 0, protocolModel: protocolModel)
            let step = CachedProtocolStep(stepDescription: "Record result", order: 0, section: section)
            protocolModel.sections = [section]
            section.steps = [step]

            let session = CachedSession(name: "Offline session", enabled: true, isRunning: nil, status: "draft", protocolServerIDs: [12])
            let reagent = CachedReagent(name: "Buffer", unit: "µL")
            let link = CachedStepReagent(stepClientID: step.clientID, reagentClientID: reagent.clientID, quantity: 1)
            let photo = Data([0xff, 0xd8, 1, 2, 0xff, 0xd9])
            let photoID = UUID()
            let fileName = try PendingAnnotationFileStorage.persist(photo, clientID: photoID, fileExtension: "jpg")
            defer { PendingAnnotationFileStorage.remove(fileName: fileName) }
            let annotation = CachedStepAnnotation(
                clientID: photoID, sessionClientID: session.clientID, stepClientID: step.clientID,
                annotationText: "Photo", annotationType: "image", pendingFileName: fileName
            )
            let serverPhoto = CachedSessionAnnotation(serverID: 5, sessionClientID: session.clientID, annotationText: "", annotationType: "image")
            context.insert(protocolModel)
            context.insert(session)
            context.insert(reagent)
            context.insert(link)
            context.insert(annotation)
            context.insert(serverPhoto)
            context.insert(OutboxEntry(
                operationType: OutboxOperationType.createStepImageAnnotation.rawValue,
                payloadJSON: Data("{}".utf8), relatedClientID: photoID, sequence: 2
            ))
            let deletePayload = Data(#"{"serverID":9223372036854775807}"#.utf8)
            context.insert(OutboxEntry(
                operationType: OutboxOperationType.deleteStoredReagent.rawValue, payloadJSON: deletePayload,
                relatedClientID: UUID(), status: OutboxEntryStatus.failed.rawValue, retryCount: 2,
                lastError: "A diagnostic that must stay on the source device", sequence: 10
            ))
            try context.save()

            let payload = directory.appendingPathComponent("payload")
            let encrypted = directory.appendingPathComponent("notebook.cupcakebackup")
            let decoded = directory.appendingPathComponent("decoded")
            let extracted = directory.appendingPathComponent("extracted")
            try NotebookBackupSnapshot.writeSupportedPayload(from: source, to: payload, appVersion: "test")
            try NotebookBackupEnvelope.encrypt(from: payload, to: encrypted, passphrase: "test passphrase")
            try NotebookBackupEnvelope.decrypt(
                from: encrypted, to: decoded, passphrase: "test passphrase", maximumPlaintextBytes: 32_768
            )
            let manifest = try NotebookBackupPayload.extract(from: decoded, into: extracted, maximumExtractedBytes: 16_384)
            #expect(manifest.metadata.excludedAttachments == [serverPhoto.clientID.uuidString.lowercased()])
            let sessionRecord = try PortableSessionRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/sessions.ndjson")))
            #expect(sessionRecord.protocolIds == [protocolModel.clientID.uuidString.lowercased()])
            #expect(session.protocolClientIDs.isEmpty)
            let reagentRecord = try PortableReagentRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/reagents.ndjson")))
            let linkRecord = try PortableStepReagentRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/step_reagents.ndjson")))
            #expect(linkRecord.reagentId == reagentRecord.id)
            #expect(linkRecord.stepId == step.clientID.uuidString.lowercased())
            let annotationLines = try Data(contentsOf: extracted.appendingPathComponent("records/annotations.ndjson")).split(separator: 10)
            let annotations = try annotationLines.map { try PortableAnnotationRecordV1.decode(line: Data($0)) }
            let exported = try #require(annotations.first { $0.id == photoID.uuidString.lowercased() })
            #expect(exported.sessionId == session.clientID.uuidString.lowercased())
            #expect(exported.stepId == step.clientID.uuidString.lowercased())
            let bytes = extracted.appendingPathComponent("attachments/\(exported.id).bin")
            #expect(try Data(contentsOf: bytes) == photo)
            #expect(try Data(contentsOf: PendingAnnotationFileStorage.url(forFileName: fileName)) == photo)
            let pendingFile = extracted.appendingPathComponent("records/pending_operations.ndjson")
            let pendingBytes = try Data(contentsOf: pendingFile)
            let operations = try pendingBytes.split(separator: 10).map {
                try PortablePendingOperationV1.decode(line: Data($0))
            }
            #expect(operations.map(\.sequence) == ["2", "10"])
            #expect(operations.map(\.dispatch) == [.paused, .paused])
            #expect(operations[1].sourceState == .failed)
            #expect(operations[1].payloadBase64 == deletePayload.base64EncodedString())
            #expect(!String(decoding: pendingBytes, as: UTF8.self).contains("diagnostic"))
            #expect(try context.fetchCount(FetchDescriptor<OutboxEntry>()) == 2)
        }
    }

    @Test func aMissingPendingAttachmentLeavesNoPayload() throws {
        try withStore { directory, source, context in
            let session = CachedSession(name: "Offline session", enabled: true, isRunning: nil, status: "draft")
            context.insert(session)
            context.insert(CachedSessionAnnotation(
                sessionClientID: session.clientID, annotationText: "Photo", annotationType: "image",
                pendingFileName: "\(UUID().uuidString).jpg"
            ))
            try context.save()
            let payload = directory.appendingPathComponent("payload")
            #expect(throws: (any Error).self) {
                try NotebookBackupSnapshot.writeSupportedPayload(from: source, to: payload, appVersion: "test")
            }
            #expect(!FileManager.default.fileExists(atPath: payload.path))
            #expect(try context.fetchCount(FetchDescriptor<CachedSessionAnnotation>()) == 1)
        }
    }

    @Test func anUploadWithoutAnyAttachmentBlocksExport() throws {
        try withStore { directory, source, context in
            context.insert(OutboxEntry(
                operationType: OutboxOperationType.createStepImageAnnotation.rawValue,
                payloadJSON: Data("{}".utf8), relatedClientID: UUID(), sequence: 1
            ))
            try context.save()
            let payload = directory.appendingPathComponent("payload")
            #expect(throws: PortablePendingOperationV1.ValidationError.missingAttachment) {
                try NotebookBackupSnapshot.writeSupportedPayload(from: source, to: payload, appVersion: "test")
            }
            #expect(!FileManager.default.fileExists(atPath: payload.path))
        }
    }

    @Test func readsAnAndroidServerTargetWithoutEnablingDispatch() throws {
        let fixture = #"{"id":"00000000-0000-0000-0000-000000000001","sourcePlatform":"android","operation":"updateStorageLocationAccess","targetKind":"server","relatedId":"9223372036854775807","sourceState":"pending","dispatch":"paused","retryCount":0,"createdAtUnixMs":1,"sequence":"9223372036854775807"}"#
        let record = try PortablePendingOperationV1.decode(line: Data(fixture.utf8))
        #expect(record.targetKind == .server)
        #expect(record.relatedId == "9223372036854775807")
        #expect(record.sequence == "9223372036854775807")
        #expect(record.payloadBase64 == nil)
        let modified = fixture.replacingOccurrences(of: #""paused""#, with: #""pending""#)
        #expect(throws: (any Error).self) { try PortablePendingOperationV1.decode(line: Data(modified.utf8)) }
    }

    @Test func exportsProjectsLabGroupsAndTimeKeepersAndRejectsDanglingTimer() throws {
        try withStore { directory, source, context in
            let project = CachedProject(serverID: 7, projectName: "Cohort A")
            let parentGroup = CachedLabGroup(serverID: 10, name: "Proteomics")
            let childGroup = CachedLabGroup(serverID: 11, name: "MS Core", parentGroupServerID: 10, fullPathNames: ["Proteomics", "MS Core"])
            let proto = CachedProtocol(serverID: 12, protocolTitle: "Digestion", enabled: true)
            let section = CachedProtocolSection(order: 0, protocolModel: proto)
            let step = CachedProtocolStep(stepDescription: "Incubate", order: 0, section: section)
            proto.sections = [section]
            section.steps = [step]
            let session = CachedSession(name: "Run 1", enabled: true, isRunning: true, status: "active", protocolServerIDs: [12])
            let timer = CachedTimeKeeper(
                serverID: 99,
                sessionClientID: session.clientID,
                stepClientID: step.clientID,
                started: true,
                startTime: "2026-12-13T12:00:00Z",
                currentDuration: 180,
                originalDuration: 300
            )
            context.insert(project)
            context.insert(parentGroup)
            context.insert(childGroup)
            context.insert(proto)
            context.insert(session)
            context.insert(timer)
            try context.save()

            let payload = directory.appendingPathComponent("payload")
            let extracted = directory.appendingPathComponent("extracted")
            try NotebookBackupSnapshot.writeSupportedPayload(from: source, to: payload, appVersion: "test")
            _ = try NotebookBackupPayload.extract(from: payload, into: extracted, maximumExtractedBytes: 32_768)

            let exportedProject = try PortableProjectRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/projects.ndjson")))
            #expect(exportedProject.id == project.clientID.uuidString.lowercased())
            #expect(exportedProject.name == "Cohort A")

            let groupLines = try Data(contentsOf: extracted.appendingPathComponent("records/lab_groups.ndjson")).split(separator: 10)
            let exportedGroups = try groupLines.map { try PortableLabGroupRecordV1.decode(line: Data($0)) }
            let exportedParent = try #require(exportedGroups.first { $0.sourceServerId == "10" })
            let exportedChild = try #require(exportedGroups.first { $0.sourceServerId == "11" })
            #expect(exportedChild.parentGroupId == exportedParent.id)

            let exportedTimer = try PortableTimeKeeperRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/time_keepers.ndjson")))
            #expect(exportedTimer.sessionId == session.clientID.uuidString.lowercased())
            #expect(exportedTimer.stepId == step.clientID.uuidString.lowercased())
            #expect(exportedTimer.currentDurationSeconds == 180)
        }

        try withStore { directory, source, context in
            let danglingTimer = CachedTimeKeeper(
                sessionClientID: UUID(),
                currentDuration: 60,
                originalDuration: 60
            )
            context.insert(danglingTimer)
            try context.save()
            let payload = directory.appendingPathComponent("dangling-payload")
            #expect(throws: NotebookBackupSnapshot.Failure.danglingReference) {
                try NotebookBackupSnapshot.writeSupportedPayload(from: source, to: payload, appVersion: "test")
            }
        }
    }

    @Test func exportsInventoryRecordsAndRejectsDanglingReagentAction() throws {
        try withStore { directory, source, context in
            let freezer = CachedStorageObject(serverID: 100, objectType: "freezer", objectName: "Freezer A")
            let shelf = CachedStorageObject(serverID: 101, objectType: "shelf", objectName: "Shelf 1", storedAtServerID: 100)
            let reagent = CachedReagent(serverID: 20, name: "Trypsin", unit: "µg")
            let stored = CachedStoredReagent(
                serverID: 200,
                reagentServerID: 20,
                reagentClientID: reagent.clientID,
                reagentName: "Trypsin",
                reagentUnit: "µg",
                storageObjectServerID: 101,
                storageObjectName: "Shelf 1",
                quantity: 100,
                currentQuantity: 80,
                barcode: "TRYP-200"
            )
            let action = CachedReagentAction(
                storedReagentClientID: stored.clientID,
                actionType: "reserve",
                quantity: 20,
                notes: "Bench reservation"
            )
            let doc = CachedStoredReagentAnnotation(
                serverID: 400,
                storedReagentServerID: 200,
                folderServerID: 9,
                folderName: "Certificates",
                annotationText: "Lot verified",
                annotationType: "text"
            )
            let sub = CachedReagentSubscription(
                storedReagentServerID: 200,
                serverID: 500,
                notifyOnLowStock: true,
                notifyOnExpiry: false
            )
            context.insert(freezer)
            context.insert(shelf)
            context.insert(reagent)
            context.insert(stored)
            context.insert(action)
            context.insert(doc)
            context.insert(sub)
            try context.save()

            let payload = directory.appendingPathComponent("inventory-payload")
            let extracted = directory.appendingPathComponent("inventory-extracted")
            try NotebookBackupSnapshot.writeSupportedPayload(from: source, to: payload, appVersion: "test")
            _ = try NotebookBackupPayload.extract(from: payload, into: extracted, maximumExtractedBytes: 65_536)

            let storageLines = try Data(contentsOf: extracted.appendingPathComponent("records/storage_objects.ndjson")).split(separator: 10)
            let exportedStorage = try storageLines.map { try PortableStorageObjectRecordV1.decode(line: Data($0)) }
            let exportedFreezer = try #require(exportedStorage.first { $0.sourceServerId == "100" })
            let exportedShelf = try #require(exportedStorage.first { $0.sourceServerId == "101" })
            #expect(exportedShelf.parentStorageObjectId == exportedFreezer.id)

            let exportedStored = try PortableStoredReagentRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/stored_reagents.ndjson")))
            #expect(exportedStored.storageObjectId == exportedShelf.id)
            #expect(exportedStored.reagentId == reagent.clientID.uuidString.lowercased())

            let exportedAction = try PortableReagentActionRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/reagent_actions.ndjson")))
            #expect(exportedAction.storedReagentId == exportedStored.id)

            let exportedDoc = try PortableStoredReagentAnnotationRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/stored_reagent_annotations.ndjson")))
            #expect(exportedDoc.storedReagentId == exportedStored.id)

            let exportedSub = try PortableReagentSubscriptionRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/reagent_subscriptions.ndjson")))
            #expect(exportedSub.storedReagentId == exportedStored.id)
        }

        try withStore { directory, source, context in
            let orphan = CachedReagentAction(storedReagentClientID: UUID(), actionType: "reserve", quantity: 5)
            context.insert(orphan)
            try context.save()
            let payload = directory.appendingPathComponent("orphan-action-payload")
            #expect(throws: NotebookBackupSnapshot.Failure.danglingReference) {
                try NotebookBackupSnapshot.writeSupportedPayload(from: source, to: payload, appVersion: "test")
            }
        }
    }

    @Test func exportsInstrumentsJobsAndRejectsDanglingJobAnnotation() throws {
        try withStore { directory, source, context in
            let project = CachedProject(serverID: 7, projectName: "Cohort B")
            let group = CachedLabGroup(serverID: 10, name: "MS Facility")
            let instrument = CachedInstrument(
                serverID: 50,
                instrumentName: "LC-MS System",
                enabled: true,
                acceptsBookings: true,
                allowOverlappingBookings: false,
                maintenanceOverdue: false
            )
            let usage = CachedInstrumentUsage(
                serverID: 51,
                instrumentServerID: 50,
                instrumentName: "LC-MS System",
                timeStarted: "2026-12-13T09:00:00Z",
                usageDescription: "Run",
                approved: true,
                maintenance: false
            )
            let log = CachedMaintenanceLog(
                serverID: 52,
                instrumentServerID: 50,
                instrumentName: "LC-MS System",
                maintenanceType: "routine",
                status: "completed"
            )
            let job = CachedInstrumentJob(
                serverID: 60,
                jobName: "Batch 1",
                projectClientID: project.clientID,
                instrumentServerID: 50,
                labGroupServerID: 10
            )
            let jobAnn = CachedInstrumentJobAnnotation(
                serverID: 61,
                instrumentJobClientID: job.clientID,
                annotationText: "QC passed",
                annotationType: "text",
                role: "staff",
                order: 0,
                instrumentUsageServerID: 51
            )
            context.insert(project)
            context.insert(group)
            context.insert(instrument)
            context.insert(usage)
            context.insert(log)
            context.insert(job)
            context.insert(jobAnn)
            try context.save()

            let payload = directory.appendingPathComponent("jobs-payload")
            let extracted = directory.appendingPathComponent("jobs-extracted")
            try NotebookBackupSnapshot.writeSupportedPayload(from: source, to: payload, appVersion: "test")
            _ = try NotebookBackupPayload.extract(from: payload, into: extracted, maximumExtractedBytes: 65_536)

            let exportedInst = try PortableInstrumentRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/instruments.ndjson")))
            let exportedUsage = try PortableInstrumentUsageRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/instrument_usages.ndjson")))
            #expect(exportedUsage.instrumentId == exportedInst.id)
            let exportedLog = try PortableMaintenanceLogRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/maintenance_logs.ndjson")))
            #expect(exportedLog.instrumentId == exportedInst.id)
            let exportedJob = try PortableInstrumentJobRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/instrument_jobs.ndjson")))
            #expect(exportedJob.projectId == project.clientID.uuidString.lowercased())
            #expect(exportedJob.projectServerId == "7")
            #expect(exportedJob.instrumentId == exportedInst.id)
            let exportedJobAnn = try PortableInstrumentJobAnnotationRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/instrument_job_annotations.ndjson")))
            #expect(exportedJobAnn.instrumentJobId == exportedJob.id)
            #expect(exportedJobAnn.instrumentUsageId == exportedUsage.id)
        }

        try withStore { directory, source, context in
            let orphanAnn = CachedInstrumentJobAnnotation(serverID: 99, instrumentJobClientID: UUID(), annotationText: "Orphan")
            context.insert(orphanAnn)
            try context.save()
            let payload = directory.appendingPathComponent("orphan-job-ann-payload")
            #expect(throws: NotebookBackupSnapshot.Failure.danglingReference) {
                try NotebookBackupSnapshot.writeSupportedPayload(from: source, to: payload, appVersion: "test")
            }
        }
    }

    @Test func exportsMetadataRatingsVariationsFoldersAndProvenance() throws {
        try withStore { directory, source, context in
            let meta = InstanceMetadata(currentUserID: 5, isStaff: true, baseURLString: "https://cupcake.example.org", username: "lead")
            let group = CachedLabGroup(serverID: 10, name: "Proteomics")
            let proto = CachedProtocol(serverID: 12, protocolTitle: "Digestion", enabled: true)
            let section = CachedProtocolSection(order: 0, protocolModel: proto)
            let step = CachedProtocolStep(serverID: 101, stepDescription: "Incubate", order: 0, section: section)
            proto.sections = [section]
            section.steps = [step]
            let session = CachedSession(serverID: 201, name: "Run 1", enabled: true, isRunning: false, status: "active", protocolServerIDs: [12])
            let table = CachedMetadataTable(serverID: 70, name: "Run 1 SDRF", sampleCount: 6, canEdit: true)
            let col = CachedMetadataColumn(serverID: -1, metadataTableServerID: 70, name: "treatment", type: "factor_value", columnPosition: 0, value: "DMSO")
            let template = CachedMetadataTableTemplate(serverID: 80, name: "MS", columnCount: 4, labGroupServerID: 10, schemaNames: ["ms"])
            let fav = CachedFavouriteMetadataOption(serverID: 81, name: "organism", type: "characteristics", value: "Homo sapiens", labGroupID: 10)
            let pool = CachedSamplePool(serverID: 82, metadataTableServerID: 70, poolName: "Pool A", pooledOnlySamples: [1, 2], totalSamples: 2)
            let rating = CachedProtocolRating(protocolServerID: 12, serverID: 83, complexityRating: 4, durationRating: 3)
            let variation = CachedStepVariation(serverID: 84, stepServerID: 101, sessionServerID: 201, variationDescription: "Longer", variationDuration: 600)
            let folder = CachedAnnotationFolder(serverID: 85, folderName: "Gels", sessionServerID: 201)
            let folderAnn = CachedFolderAnnotation(serverID: 86, folderServerID: 85, annotationText: "Clean", annotationType: "text")

            context.insert(meta)
            context.insert(group)
            context.insert(proto)
            context.insert(session)
            context.insert(table)
            context.insert(col)
            context.insert(template)
            context.insert(fav)
            context.insert(pool)
            context.insert(rating)
            context.insert(variation)
            context.insert(folder)
            context.insert(folderAnn)
            try context.save()

            let payload = directory.appendingPathComponent("meta-payload")
            let extracted = directory.appendingPathComponent("meta-extracted")
            try NotebookBackupSnapshot.writeSupportedPayload(from: source, to: payload, appVersion: "test")
            _ = try NotebookBackupPayload.extract(from: payload, into: extracted, maximumExtractedBytes: 65_536)

            let exportedProv = try PortableNotebookProvenanceRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/notebook_provenance.ndjson")))
            #expect(exportedProv.baseUrl == "https://cupcake.example.org")
            let exportedTable = try PortableMetadataTableRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/metadata_tables.ndjson")))
            #expect(exportedTable.columns.first?.localTempColumnId == "-1")
            let exportedPool = try PortableSamplePoolRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/sample_pools.ndjson")))
            #expect(exportedPool.metadataTableId == exportedTable.id)
            let exportedRating = try PortableProtocolRatingRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/protocol_ratings.ndjson")))
            #expect(exportedRating.protocolId == proto.clientID.uuidString.lowercased())
            let exportedVar = try PortableStepVariationRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/step_variations.ndjson")))
            #expect(exportedVar.stepId == step.clientID.uuidString.lowercased())
            #expect(exportedVar.sessionId == session.clientID.uuidString.lowercased())
            let exportedFolder = try PortableAnnotationFolderRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/annotation_folders.ndjson")))
            let exportedFolderAnn = try PortableFolderAnnotationRecordV1.decode(line: Data(contentsOf: extracted.appendingPathComponent("records/folder_annotations.ndjson")))
            #expect(exportedFolderAnn.folderId == exportedFolder.id)
        }
    }

    private func withStore(_ run: (URL, URL, ModelContext) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = directory.appendingPathComponent("Notebook.store")
        let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
        let configuration = ModelConfiguration(schema: schema, url: source)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        try run(directory, source, ModelContext(container))
    }
}
