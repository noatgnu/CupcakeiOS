import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import Foundation
import SwiftData
import Testing

@testable import Cupcake

@MainActor
struct NotebookBackupRestoreTests {
    @Test func restoredNotebookLocksServerRecordsButKeepsNewOnesEditable() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-lock-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let defaults = try #require(UserDefaults(suiteName: "cupcake-lock-\(UUID().uuidString)"))
        let metadata = RestoredNotebookMetadata(
            id: UUID(),
            label: "Restored",
            storeFileName: RestoredNotebookSummary.storeFileName(for: UUID()),
            restoredAt: Date(),
            sourcePlatform: .apple,
            sourceAppVersion: "1.0",
            sourceSchemaVersion: "1.0.0",
            sourceBaseURL: "https://lab.example.org",
            sourceUsername: "jane.doe",
            excludedAttachmentIDs: [],
            pausedPendingOperations: [],
            recordCounts: [:]
        )
        func session(_ context: AppSession.ActiveContext) throws -> AppSession {
            AppSession(
                modelContainer: try CupcakeApp.makeCupcakeStore(inMemoryOnly: true, storeDirectory: root),
                activeContext: context,
                isUITesting: false,
                storeDirectory: root,
                defaults: defaults
            )
        }

        let restored = try session(.restored(metadata.summary))
        #expect(restored.locksServerRecords)
        #expect(!restored.isEditableInContext(serverID: 42))
        #expect(restored.isEditableInContext(serverID: nil))

        let tutorial = try session(.tutorial)
        #expect(!tutorial.locksServerRecords)
        #expect(tutorial.isEditableInContext(serverID: 42))

        let live = try session(.instance(KnownInstance(label: "Lab", baseURLString: "https://lab.example.org", lastUsername: "jane.doe")))
        #expect(!live.locksServerRecords)
        #expect(live.isEditableInContext(serverID: 42))
    }

    @Test func restoresCompleteEncryptedBackupOfflineWithIsolatedAttachmentsAndZeroLiveOutbox() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-restore-e2e-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sourceStoreURL = root.appendingPathComponent("SourceNotebook.store")
        let sourceContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: sourceStoreURL.lastPathComponent)
        defer { PendingAnnotationFileStorage.removeContext(sourceContextKey) }

        let photoBytes = Data([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4, 5, 0xff, 0xd9])
        let photoClientID = UUID()
        let photoFileName = try PendingAnnotationFileStorage.persist(
            photoBytes,
            clientID: photoClientID,
            fileExtension: "jpg",
            contextKey: sourceContextKey
        )

        var expectedExcludedID = ""
        var expectedSessionID = UUID()
        var expectedProtocolID = UUID()
        var expectedStepID = UUID()

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: sourceStoreURL)])
            let context = ModelContext(container)

            context.insert(InstanceMetadata(
                singletonKey: "singleton",
                currentUserID: 42,
                isStaff: true,
                baseURLString: "https://lab.example.org",
                username: "researcher",
                email: "researcher@example.org",
                firstName: "Alex",
                lastName: "Taylor",
                isForceOffline: false,
                defaultSDRFSchemaOverride: "proteomics"
            ))

            let project = CachedProject(serverID: 7, projectName: "Cohort Alpha", projectDescription: "Benchmark run")
            let parentGroup = CachedLabGroup(serverID: 10, name: "Core Lab")
            let childGroup = CachedLabGroup(serverID: 11, name: "Analytical Unit", parentGroupServerID: 10, fullPathNames: ["Core Lab", "Analytical Unit"])
            let freezer = CachedStorageObject(serverID: 100, objectType: "freezer", objectName: "Freezer -80C")
            let shelf = CachedStorageObject(serverID: 101, objectType: "shelf", objectName: "Shelf B", storedAtServerID: 100)

            let proto = CachedProtocol(serverID: 12, protocolTitle: "Sample Prep", protocolDescription: "Standard prep", enabled: true)
            let section = CachedProtocolSection(serverID: 21, sectionDescription: "Lysis", order: 0, sectionDuration: 300, protocolModel: proto)
            let step = CachedProtocolStep(serverID: 31, stepDescription: "Add lysis buffer and incubate", order: 0, stepDuration: 180, section: section)
            proto.sections = [section]
            section.steps = [step]
            expectedProtocolID = proto.clientID
            expectedStepID = step.clientID

            let rating = CachedProtocolRating(protocolServerID: 12, serverID: 40, complexityRating: 3, durationRating: 4)
            let variation = CachedStepVariation(serverID: 41, stepServerID: 31, sessionServerID: 50, variationDescription: "Extended incubation", variationDuration: 240)

            let session = CachedSession(
                serverID: 50,
                uniqueID: "sess-alpha-1",
                name: "Bench Session 1",
                enabled: true,
                isRunning: true,
                status: "active",
                projectServerIDs: [7],
                protocolServerIDs: [12]
            )
            expectedSessionID = session.clientID

            let reagent = CachedReagent(serverID: 20, name: "Lysis Buffer", unit: "mL")
            let stepReagent = CachedStepReagent(serverID: 22, stepClientID: step.clientID, reagentClientID: reagent.clientID, quantity: 2.5, scalable: true, scalableFactor: 1.5)
            let storedReagent = CachedStoredReagent(
                serverID: 200,
                reagentServerID: 20,
                reagentClientID: reagent.clientID,
                reagentName: "Lysis Buffer",
                reagentUnit: "mL",
                storageObjectServerID: 101,
                storageObjectName: "Shelf B",
                quantity: 50.0,
                currentQuantity: 47.5,
                barcode: "BUF-001"
            )
            let action = CachedReagentAction(
                serverID: 201,
                storedReagentClientID: storedReagent.clientID,
                actionType: "reserve",
                quantity: 2.5,
                notes: "Reserved for Bench Session 1",
                sessionServerID: 50,
                stepServerID: 31
            )
            let storedDoc = CachedStoredReagentAnnotation(
                serverID: 202,
                storedReagentServerID: 200,
                folderServerID: 9,
                folderName: "QC",
                annotationText: "Verified pH 7.4",
                annotationType: "text"
            )
            let subscription = CachedReagentSubscription(
                storedReagentServerID: 200,
                serverID: 203,
                notifyOnLowStock: true,
                notifyOnExpiry: true
            )

            let instrument = CachedInstrument(
                serverID: 300,
                instrumentName: "Analytical Balance A",
                instrumentDescription: "0.1 mg resolution",
                enabled: true,
                acceptsBookings: true,
                allowOverlappingBookings: false,
                maintenanceOverdue: false
            )
            let usage = CachedInstrumentUsage(serverID: 301, instrumentServerID: 300, instrumentName: "Analytical Balance A", timeStarted: "2026-12-13T10:00:00Z", usageDescription: "Weighing", approved: true, maintenance: false)
            let maintenance = CachedMaintenanceLog(serverID: 302, instrumentServerID: 300, instrumentName: "Analytical Balance A", maintenanceDate: "2026-12-01", maintenanceType: "calibration", status: "completed", maintenanceDescription: "Annual calibration")
            let job = CachedInstrumentJob(serverID: 303, jobName: "Run 1", jobType: "analysis", status: "submitted", projectClientID: project.clientID, instrumentServerID: 300, labGroupServerID: 11)
            let jobAnnotation = CachedInstrumentJobAnnotation(serverID: 304, instrumentJobClientID: job.clientID, annotationText: "Sample tube checked", annotationType: "text", role: "user", order: 0)

            let table = CachedMetadataTable(serverID: 400, name: "Sample Sheet", tableDescription: "Run 1 metadata", sampleCount: 3, version: "1.0", instrumentJobClientID: job.clientID)
            let syncedCol = CachedMetadataColumn(serverID: 401, metadataTableServerID: 400, name: "characteristics[organism]", displayName: "Organism", type: "characteristics", columnPosition: 0, value: "Homo sapiens", modifiers: [MetadataColumnModifier(samples: "1-2", value: "Mus musculus")])
            let offlineCol = CachedMetadataColumn(serverID: -1, metadataTableServerID: 400, name: "comment[note]", displayName: "Note", type: "comment", columnPosition: 1, value: "Offline draft")
            let template = CachedMetadataTableTemplate(serverID: 402, name: "Default Template", templateDescription: "Base schema", visibility: "private", isDefault: true, columnCount: 2, schemaNames: ["proteomics"])
            let favourite = CachedFavouriteMetadataOption(serverID: 403, name: "Organism", type: "characteristics", value: "Homo sapiens", displayValue: "Human", isGlobal: false)
            let pool = CachedSamplePool(serverID: 404, metadataTableServerID: 400, poolName: "Pool 1", pooledOnlySamples: [1, 2], pooledAndIndependentSamples: [3], isReference: true, totalSamples: 3)

            let stepPhotoAnnotation = CachedStepAnnotation(
                clientID: photoClientID,
                sessionClientID: session.clientID,
                stepClientID: step.clientID,
                annotationText: "Gel band photo",
                annotationType: "image",
                order: 0,
                pendingFileName: photoFileName
            )
            let excludedServerAnnotation = CachedSessionAnnotation(
                serverID: 500,
                sessionClientID: session.clientID,
                annotationText: "Server archived image",
                annotationType: "image",
                order: 1
            )
            expectedExcludedID = excludedServerAnnotation.clientID.uuidString.lowercased()

            let folder = CachedAnnotationFolder(serverID: 600, folderName: "Session Notes", sessionServerID: 50, annotationsCount: 1)
            let folderAnnotation = CachedFolderAnnotation(serverID: 601, folderServerID: 600, annotationText: "Summary note", annotationType: "text", transcribed: false)
            let timer = CachedTimeKeeper(serverID: 700, sessionClientID: session.clientID, stepClientID: step.clientID, started: true, startTime: "2026-12-13T10:05:00Z", currentDuration: 120, originalDuration: 180)

            context.insert(project)
            context.insert(parentGroup)
            context.insert(childGroup)
            context.insert(freezer)
            context.insert(shelf)
            context.insert(proto)
            context.insert(rating)
            context.insert(variation)
            context.insert(session)
            context.insert(reagent)
            context.insert(stepReagent)
            context.insert(storedReagent)
            context.insert(action)
            context.insert(storedDoc)
            context.insert(subscription)
            context.insert(instrument)
            context.insert(usage)
            context.insert(maintenance)
            context.insert(job)
            context.insert(jobAnnotation)
            context.insert(table)
            context.insert(syncedCol)
            context.insert(offlineCol)
            context.insert(template)
            context.insert(favourite)
            context.insert(pool)
            context.insert(stepPhotoAnnotation)
            context.insert(excludedServerAnnotation)
            context.insert(folder)
            context.insert(folderAnnotation)
            context.insert(timer)

            context.insert(OutboxEntry(
                operationType: OutboxOperationType.createStepImageAnnotation.rawValue,
                payloadJSON: Data(#"{"text":"Gel band photo"}"#.utf8),
                relatedClientID: photoClientID,
                sequence: 1
            ))
            context.insert(OutboxEntry(
                operationType: OutboxOperationType.deleteStoredReagent.rawValue,
                payloadJSON: Data(#"{"serverID":200}"#.utf8),
                relatedClientID: storedReagent.clientID,
                status: OutboxEntryStatus.failed.rawValue,
                retryCount: 3,
                lastError: "Must stay local",
                sequence: 2
            ))
            try context.save()
        }

        let payloadURL = root.appendingPathComponent("payload.bin")
        let backupURL = root.appendingPathComponent("notebook.cupcakebackup")
        try NotebookBackupSnapshot.writeSupportedPayload(
            from: sourceStoreURL,
            to: payloadURL,
            appVersion: "1.0.0",
            attachmentContextKey: sourceContextKey
        )
        try NotebookBackupEnvelope.encrypt(from: payloadURL, to: backupURL, passphrase: "correct horse battery staple")

        let restoreDirectory = root.appendingPathComponent("RestoredStores", isDirectory: true)
        let restored = try NotebookBackupRestore.restore(
            from: backupURL,
            passphrase: "correct horse battery staple",
            into: restoreDirectory
        )
        defer { PendingAnnotationFileStorage.removeContext(restored.metadata.summary.attachmentContextKey) }

        #expect(restored.metadata.label == "Restored lab.example.org")
        #expect(restored.metadata.sourcePlatform == .apple)
        #expect(restored.metadata.sourceAppVersion == "1.0.0")
        #expect(restored.metadata.sourceBaseURL == "https://lab.example.org")
        #expect(restored.metadata.sourceUsername == "researcher")
        #expect(restored.metadata.excludedAttachmentIDs == [expectedExcludedID])
        #expect(restored.metadata.pausedPendingOperations.count == 2)
        #expect(restored.metadata.pausedPendingOperations.allSatisfy { $0.dispatch == .paused })

        let reloadedSidecar = try #require(RestoredNotebookMetadata.load(forStoreURL: restored.storeURL))
        #expect(reloadedSidecar == restored.metadata)

        PendingAnnotationFileStorage.removeContext(sourceContextKey)

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restored.storeURL)])
            let context = ModelContext(container)

            #expect(try context.fetchCount(FetchDescriptor<OutboxEntry>()) == 0)

            let meta = try #require(try context.fetch(FetchDescriptor<InstanceMetadata>()).first)
            #expect(meta.isForceOffline == true)
            #expect(meta.baseURLString == "https://lab.example.org")
            #expect(meta.username == "researcher")
            #expect(meta.defaultSDRFSchemaOverride == "proteomics")

            #expect(try context.fetchCount(FetchDescriptor<CachedProject>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedLabGroup>()) == 2)
            #expect(try context.fetchCount(FetchDescriptor<CachedStorageObject>()) == 2)
            #expect(try context.fetchCount(FetchDescriptor<CachedReagent>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedStoredReagent>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedReagentAction>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedStoredReagentAnnotation>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedReagentSubscription>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedInstrument>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedInstrumentUsage>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedMaintenanceLog>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedInstrumentJob>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedInstrumentJobAnnotation>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedMetadataTable>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedMetadataTableTemplate>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedFavouriteMetadataOption>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedSamplePool>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedProtocolRating>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedStepVariation>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedStepReagent>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedAnnotationFolder>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedFolderAnnotation>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedTimeKeeper>()) == 1)

            let cols = try context.fetch(FetchDescriptor<CachedMetadataColumn>())
            #expect(cols.count == 2)
            #expect(cols.contains { $0.serverID == 401 && $0.modifiers.count == 1 })
            #expect(cols.contains { $0.serverID == -1 && $0.value == "Offline draft" })

            let sessions = try context.fetch(FetchDescriptor<CachedSession>())
            #expect(sessions.count == 1)
            #expect(sessions[0].clientID == expectedSessionID)
            #expect(sessions[0].protocolClientIDs == [expectedProtocolID])

            let protocols = try context.fetch(FetchDescriptor<CachedProtocol>())
            #expect(protocols.count == 1)
            #expect(protocols[0].sections.count == 1)
            #expect(protocols[0].sections[0].steps.count == 1)
            #expect(protocols[0].sections[0].steps[0].clientID == expectedStepID)

            let stepAnnotations = try context.fetch(FetchDescriptor<CachedStepAnnotation>())
            #expect(stepAnnotations.count == 1)
            let restoredFileName = try #require(stepAnnotations[0].pendingFileName)
            let restoredAttachmentURL = PendingAnnotationFileStorage.url(
                forFileName: restoredFileName,
                contextKey: restored.metadata.summary.attachmentContextKey,
                allowLegacyFallback: false
            )
            #expect(FileManager.default.fileExists(atPath: restoredAttachmentURL.path))
            #expect(try Data(contentsOf: restoredAttachmentURL) == photoBytes)

            let sessionAnnotations = try context.fetch(FetchDescriptor<CachedSessionAnnotation>())
            #expect(sessionAnnotations.count == 1)
            #expect(sessionAnnotations[0].pendingFileName == nil)
        }
    }

    @Test func rejectsWrongPassphraseAndTamperedBackupWithoutPublishingFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-restore-auth-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let backupURL = try createMinimalEncryptedBackup(in: root, passphrase: "alpha-beta-passphrase")
        let restoreDir = root.appendingPathComponent("Restored", isDirectory: true)
        try FileManager.default.createDirectory(at: restoreDir, withIntermediateDirectories: true)

        #expect(throws: NotebookBackupRestore.Failure.authenticationFailed) {
            _ = try NotebookBackupRestore.restore(from: backupURL, passphrase: "wrong passphrase", into: restoreDir)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: restoreDir.path).isEmpty)

        var tampered = try Data(contentsOf: backupURL)
        tampered[tampered.count - 1] ^= 0x55
        let tamperedURL = root.appendingPathComponent("tampered.cupcakebackup")
        try tampered.write(to: tamperedURL)

        #expect(throws: NotebookBackupRestore.Failure.authenticationFailed) {
            _ = try NotebookBackupRestore.restore(from: tamperedURL, passphrase: "alpha-beta-passphrase", into: restoreDir)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: restoreDir.path).isEmpty)

        let truncatedURL = root.appendingPathComponent("truncated.cupcakebackup")
        try tampered.prefix(24).write(to: truncatedURL)
        #expect(throws: (any Error).self) {
            _ = try NotebookBackupRestore.restore(from: truncatedURL, passphrase: "alpha-beta-passphrase", into: restoreDir)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: restoreDir.path).isEmpty)
    }

    @Test func rejectsUnsupportedRecordTypeNewerSchemaDanglingReferenceAndMissingAttachment() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-restore-validation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let restoreDir = root.appendingPathComponent("Restored", isDirectory: true)
        try FileManager.default.createDirectory(at: restoreDir, withIntermediateDirectories: true)

        let unknownTypeFile = root.appendingPathComponent("future.ndjson")
        try Data("{\"id\":\"1\"}\n".utf8).write(to: unknownTypeFile)
        let unknownPayload = root.appendingPathComponent("unknown-payload.bin")
        let unknownBackup = root.appendingPathComponent("unknown.cupcakebackup")
        try NotebookBackupPayload.write(
            metadata: .init(platform: .apple, appVersion: "1.0", schemaVersion: "1.0.0", excludedAttachments: []),
            sources: [.init(kind: .records, identifier: "future_table", file: unknownTypeFile)],
            to: unknownPayload
        )
        try NotebookBackupEnvelope.encrypt(from: unknownPayload, to: unknownBackup, passphrase: "pass")
        #expect(throws: NotebookBackupRestore.Failure.unsupportedRecordType("future_table")) {
            _ = try NotebookBackupRestore.restore(from: unknownBackup, passphrase: "pass", into: restoreDir)
        }

        let futureSchemaPayload = root.appendingPathComponent("future-schema-payload.bin")
        let futureSchemaBackup = root.appendingPathComponent("future-schema.cupcakebackup")
        let futureManifestJSON = Data(#"{"entries":[],"metadata":{"appVersion":"2.0","excludedAttachments":[],"platform":"apple","schemaVersion":"2.0.0"},"recordSchemaVersion":2,"version":1}"#.utf8)
        var rawFuturePayload = Data("CUPPAY01".utf8)
        var lengthBE = UInt32(futureManifestJSON.count).bigEndian
        rawFuturePayload.append(Data(bytes: &lengthBE, count: 4))
        rawFuturePayload.append(futureManifestJSON)
        try rawFuturePayload.write(to: futureSchemaPayload)
        try NotebookBackupEnvelope.encrypt(from: futureSchemaPayload, to: futureSchemaBackup, passphrase: "pass")
        #expect(throws: NotebookBackupRestore.Failure.unsupportedVersion) {
            _ = try NotebookBackupRestore.restore(from: futureSchemaBackup, passphrase: "pass", into: restoreDir)
        }

        let danglingAnnFile = root.appendingPathComponent("dangling-ann.ndjson")
        let danglingAnnJSON = #"{"id":"00000000-0000-4000-8000-000000000001","sessionId":"00000000-0000-4000-8000-000000000099","annotationType":"text","text":"Orphan note","order":0,"scratched":false,"createdAtUnixMs":1700000000000}"# + "\n"
        try Data(danglingAnnJSON.utf8).write(to: danglingAnnFile)
        let danglingPayload = root.appendingPathComponent("dangling-payload.bin")
        let danglingBackup = root.appendingPathComponent("dangling.cupcakebackup")
        try NotebookBackupPayload.write(
            metadata: .init(platform: .apple, appVersion: "1.0", schemaVersion: "1.0.0", excludedAttachments: []),
            sources: [.init(kind: .records, identifier: "annotations", file: danglingAnnFile)],
            to: danglingPayload
        )
        try NotebookBackupEnvelope.encrypt(from: danglingPayload, to: danglingBackup, passphrase: "pass")
        #expect(throws: NotebookBackupRestore.Failure.danglingReference) {
            _ = try NotebookBackupRestore.restore(from: danglingBackup, passphrase: "pass", into: restoreDir)
        }

        let sessionID = UUID().uuidString.lowercased()
        let missingAttachmentID = UUID().uuidString.lowercased()
        let sessionJSON = #"{"id":"\#(sessionID)","name":"Run","enabled":true,"status":"draft","createdAtUnixMs":1700000000000,"protocolIds":[],"source":{"protocolServerIds":[]}}"# + "\n"
        let missingAnnJSON = #"{"id":"\#(missingAttachmentID)","sessionId":"\#(sessionID)","annotationType":"image","text":"Missing bytes","order":0,"scratched":false,"createdAtUnixMs":1700000000000,"attachment":{"id":"\#(missingAttachmentID)","origin":"pendingLocal","fileExtension":"jpg"}}"# + "\n"
        let sessFile = root.appendingPathComponent("sess.ndjson")
        let annFile = root.appendingPathComponent("ann-missing.ndjson")
        try Data(sessionJSON.utf8).write(to: sessFile)
        try Data(missingAnnJSON.utf8).write(to: annFile)
        let missingPayload = root.appendingPathComponent("missing-payload.bin")
        let missingBackup = root.appendingPathComponent("missing.cupcakebackup")
        try NotebookBackupPayload.write(
            metadata: .init(platform: .apple, appVersion: "1.0", schemaVersion: "1.0.0", excludedAttachments: []),
            sources: [
                .init(kind: .records, identifier: "sessions", file: sessFile),
                .init(kind: .records, identifier: "annotations", file: annFile),
            ],
            to: missingPayload
        )
        try NotebookBackupEnvelope.encrypt(from: missingPayload, to: missingBackup, passphrase: "pass")
        #expect(throws: NotebookBackupRestore.Failure.missingAttachment) {
            _ = try NotebookBackupRestore.restore(from: missingBackup, passphrase: "pass", into: restoreDir)
        }

        #expect(try FileManager.default.contentsOfDirectory(atPath: restoreDir.path).isEmpty)
    }

    @Test func restoredNotebookRegistryPersistsAndDeletesFilesAndIsolatedAttachments() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-restore-registry-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "cupcake.test.restoredRegistry.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let backupURL = try createMinimalEncryptedBackup(in: root, passphrase: "registry-pass")
        let restoreDir = root.appendingPathComponent("Restored", isDirectory: true)
        let restored = try NotebookBackupRestore.restore(from: backupURL, passphrase: "registry-pass", into: restoreDir, label: "Archive Copy")
        let summary = restored.metadata.summary

        let attachmentFile = try PendingAnnotationFileStorage.persist(
            Data([1, 2, 3]),
            clientID: UUID(),
            fileExtension: "bin",
            contextKey: summary.attachmentContextKey
        )
        let attachmentURL = PendingAnnotationFileStorage.url(
            forFileName: attachmentFile,
            contextKey: summary.attachmentContextKey,
            allowLegacyFallback: false
        )
        #expect(FileManager.default.fileExists(atPath: attachmentURL.path))

        RestoredNotebookRegistry.add(summary, defaults: defaults)
        #expect(RestoredNotebookRegistry.allNotebooks(defaults: defaults) == [summary])

        RestoredNotebookRegistry.removeNotebookFiles(summary: summary, storeDirectory: restoreDir, defaults: defaults)
        #expect(RestoredNotebookRegistry.allNotebooks(defaults: defaults).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: restored.storeURL.path))
        #expect(!FileManager.default.fileExists(atPath: RestoredNotebookMetadata.sidecarURL(forStoreURL: restored.storeURL).path))
        #expect(!FileManager.default.fileExists(atPath: attachmentURL.path))
    }

    @Test func stagedExportVerifiesDecryptionAndReadBackHashAndPersistsRestoredContextSelection() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-export-verify-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sourceStoreURL = root.appendingPathComponent("ExportSource.store")
        let sourceContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: sourceStoreURL.lastPathComponent)
        defer { PendingAnnotationFileStorage.removeContext(sourceContextKey) }

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: sourceStoreURL)])
            let context = ModelContext(container)
            let session = CachedSession(serverID: 70, name: "Export Verified Session", enabled: true, isRunning: nil, status: "draft")
            session.ownerServerID = 3
            context.insert(session)
            context.insert(CachedSessionAnnotation(serverID: 700, sessionClientID: session.clientID, annotationText: "Spun at 4C", annotationType: "text", order: 0, createdAt: "2026-12-01T10:00:00Z"))
            context.insert(CachedSessionAnnotation(serverID: 701, sessionClientID: session.clientID, annotationText: "Unknown author", annotationType: "text", order: 1, createdAt: "2026-12-01T10:01:00Z"))
            context.setRecordAuthor(.session, serverID: 70, authorServerID: 3, authorUsername: "jane.doe")
            context.setRecordAuthor(.sessionAnnotation, serverID: 700, authorServerID: 4, authorUsername: "john.doe")
            context.insert(CachedAnnotationFolder(serverID: 800, folderName: "Gel images"))
            context.insert(CachedFolderAnnotation(serverID: 801, folderServerID: 800, annotationText: "Lane 3 smeared"))
            context.setRecordAuthor(.annotationFolder, serverID: 800, authorServerID: 3, authorUsername: "Jane Doe")
            context.setRecordAuthor(.folderAnnotation, serverID: 801, authorServerID: 4, authorUsername: "john.doe")
            try context.save()
        }

        var stages: [NotebookBackupExportStage] = []
        let transferFile = try await NotebookBackupExport.prepareVerified(
            from: sourceStoreURL,
            attachmentContextKey: sourceContextKey,
            passphrase: "verified-export-passphrase",
            appVersion: "1.0.0",
            onStage: { stages.append($0) }
        )
        defer { transferFile.discard() }

        #expect(stages == [.snapshotting, .encrypting, .verifying])
        #expect(transferFile.summary.byteCount > 0)
        #expect(transferFile.summary.recordEntryCount >= 1)

        let savedCopy = root.appendingPathComponent("SavedCopy.cupcakebackup")
        try FileManager.default.copyItem(at: transferFile.archiveURL, to: savedCopy)
        #expect(
            NotebookBackupExport.verifySavedFile(
                at: savedCopy,
                expectedSHA256: transferFile.summary.sha256,
                expectedByteCount: transferFile.summary.byteCount
            ) == .verified
        )

        var altered = try Data(contentsOf: savedCopy)
        altered[altered.count - 1] ^= 0x01
        try altered.write(to: savedCopy)
        #expect(
            NotebookBackupExport.verifySavedFile(
                at: savedCopy,
                expectedSHA256: transferFile.summary.sha256,
                expectedByteCount: transferFile.summary.byteCount
            ) == .mismatch
        )

        let suiteName = "cupcake.test.initialContext.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let restoreDir = root.appendingPathComponent("Restored", isDirectory: true)
        let restored = try NotebookBackupRestore.restore(
            from: transferFile.archiveURL,
            passphrase: "verified-export-passphrase",
            into: restoreDir,
            label: "Persisted Restored Copy"
        )
        defer { PendingAnnotationFileStorage.removeContext(restored.metadata.summary.attachmentContextKey) }

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restored.storeURL)])
            let context = ModelContext(container)
            #expect(context.recordAuthor(.session, serverID: 70)?.authorUsername == "jane.doe")
            #expect(context.recordAuthor(.session, serverID: 70)?.authorServerID == 3)
            #expect(context.recordAuthor(.sessionAnnotation, serverID: 700)?.authorUsername == "john.doe")
            #expect(context.recordAuthor(.sessionAnnotation, serverID: 700)?.authorServerID == 4)
            #expect(context.recordAuthor(.sessionAnnotation, serverID: 701) == nil)
            #expect(context.recordAuthor(.annotationFolder, serverID: 800)?.authorUsername == "Jane Doe")
            #expect(context.recordAuthor(.folderAnnotation, serverID: 801)?.authorServerID == 4)
        }

        RestoredNotebookRegistry.add(restored.metadata.summary, defaults: defaults)
        defaults.set("restored:\(restored.metadata.id.uuidString)", forKey: "cupcake.activeContextIdentifier")
        #expect(AppSession.resolveInitialContext(defaults: defaults) == .restored(restored.metadata.summary))
    }

    @Test func restoresAndroidExportedCrossPlatformBackupOffline() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-restore-android-xplat-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let protoID = UUID().uuidString.lowercased()
        let secID = UUID().uuidString.lowercased()
        let stepID = UUID().uuidString.lowercased()
        let sessID = UUID().uuidString.lowercased()
        let photoID = UUID().uuidString.lowercased()
        let instID = PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:instrument:300")
        let usageID = UUID().uuidString.lowercased()
        let tableID = PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:metadata-table:table:400")
        let colID = PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:metadata-column-local:table:400:-1")
        let provID = PortableNotebookProvenanceRecordV1.canonicalID
        let photoBytes = Data([0xff, 0xd8, 0x11, 0x22, 0xff, 0xd9])
        let jobID = UUID().uuidString.lowercased()
        let textNoteID = UUID().uuidString.lowercased()
        let audioNoteID = UUID().uuidString.lowercased()
        let audioBytes = Data([0, 0, 0, 0x18, 0x66, 0x74, 0x79, 0x70, 9, 8])

        let provFile = root.appendingPathComponent("prov.ndjson")
        try Data((#"{"id":"\#(provID)","baseUrl":"https://android-lab.example.org","username":"androiduser","isStaff":true}"# + "\n").utf8).write(to: provFile)
        let protoFile = root.appendingPathComponent("proto.ndjson")
        try Data((#"{"id":"\#(protoID)","title":"Android Protocol","enabled":true,"isLocallyAuthored":true,"createdAtUnixMs":1700000000000,"updatedAtUnixMs":1700000000000,"source":{},"sections":[{"id":"\#(secID)","order":0,"steps":[{"id":"\#(stepID)","description":"Centrifuge 5 min","order":0,"durationSeconds":300}]}]}"# + "\n").utf8).write(to: protoFile)
        let sessFile = root.appendingPathComponent("sess.ndjson")
        try Data((#"{"id":"\#(sessID)","name":"Android Session","enabled":true,"isLocallyAuthored":true,"status":"active","createdAtUnixMs":1700000000000,"protocolIds":["\#(protoID)"],"source":{"protocolServerIds":[]}}"# + "\n").utf8).write(to: sessFile)
        let annFile = root.appendingPathComponent("ann.ndjson")
        try Data((#"{"id":"\#(photoID)","sessionId":"\#(sessID)","stepId":"\#(stepID)","annotationType":"image","text":"Android photo","order":0,"scratched":false,"createdAtUnixMs":1700000001000,"attachment":{"id":"\#(photoID)","origin":"pendingLocal","fileExtension":"jpg"}}"# + "\n").utf8).write(to: annFile)
        let instFile = root.appendingPathComponent("inst.ndjson")
        try Data((#"{"id":"\#(instID)","sourceServerId":"300","name":"Bench Centrifuge","enabled":true,"acceptsBookings":true,"allowOverlappingBookings":false,"maintenanceOverdue":false}"# + "\n").utf8).write(to: instFile)
        let usageFile = root.appendingPathComponent("usage.ndjson")
        try Data((#"{"id":"\#(usageID)","instrumentId":"\#(instID)","instrumentServerId":"300","timeStartedUnixMs":1700000000000,"timeEndedUnixMs":1700003600000,"description":"Spin down","approved":true,"maintenance":false,"createdAtUnixMs":1700000000000}"# + "\n").utf8).write(to: usageFile)
        let metaFile = root.appendingPathComponent("meta.ndjson")
        try Data((#"{"id":"\#(tableID)","sourceServerId":"400","cacheKey":"table:400","name":"Run Metadata","sampleCount":2,"canEdit":true,"columns":[{"id":"\#(colID)","localTempColumnId":"-1","name":"comment[note]","type":"comment","columnPosition":0,"value":"Android offline col","notApplicable":false,"notAvailable":false,"mandatory":false,"hidden":false,"readonly":false,"staffOnly":false,"modifiers":[]}]}"# + "\n").utf8).write(to: metaFile)
        let jobFile = root.appendingPathComponent("job.ndjson")
        try Data((#"{"id":"\#(jobID)","sourceServerId":"406","jobName":"Android run","jobType":"analysis","status":"draft","staffServerIds":[],"staffUsernames":["androiduser"],"canEditStaffOnlyColumns":false,"isLocallyAuthored":false,"ownerUsername":"androiduser","createdAtUnixMs":1700000000000,"updatedAtUnixMs":1700000000000}"# + "\n").utf8).write(to: jobFile)
        let jobNoteFile = root.appendingPathComponent("job-notes.ndjson")
        try Data((#"{"id":"\#(textNoteID)","sourceServerId":"81","sourceAnnotationServerId":"901","instrumentJobId":"\#(jobID)","annotationType":"text","text":"Rack B","role":"user","order":0,"scratched":false,"transcribed":false,"canEdit":true,"canDelete":true,"createdAtUnixMs":1700000003000,"createdByUsername":"androiduser"}"# + "\n" + #"{"id":"\#(audioNoteID)","instrumentJobId":"\#(jobID)","annotationType":"audio","text":"","role":"staff","order":1,"scratched":false,"transcribed":true,"transcription":"WEBVTT","language":"fr-FR","canEdit":true,"canDelete":true,"attachment":{"id":"\#(audioNoteID)","origin":"pendingLocal","fileExtension":"m4a"},"createdAtUnixMs":1700000004000,"createdByUsername":"androiduser"}"# + "\n").utf8).write(to: jobNoteFile)
        let audioFile = root.appendingPathComponent("\(audioNoteID).bin")
        try audioBytes.write(to: audioFile)
        let pendingFile = root.appendingPathComponent("pending.ndjson")
        let pendingLines: [String] = [
            #"{"id":"\#(UUID().uuidString.lowercased())","sourcePlatform":"android","operation":"createFileAnnotation","targetKind":"local","relatedId":"\#(photoID)","sourceState":"pending","dispatch":"paused","retryCount":0,"createdAtUnixMs":1700000001000,"sequence":"1"}"#,
            #"{"id":"\#(UUID().uuidString.lowercased())","sourcePlatform":"android","operation":"deleteStoredReagent","targetKind":"server","relatedId":"200","sourceState":"failed","dispatch":"paused","retryCount":1,"createdAtUnixMs":1700000002000,"sequence":"2"}"#,
            #"{"id":"\#(UUID().uuidString.lowercased())","sourcePlatform":"android","operation":"createInstrumentJobFileNote","targetKind":"local","relatedId":"\#(audioNoteID)","sourceState":"pending","dispatch":"paused","retryCount":0,"createdAtUnixMs":1700000004000,"sequence":"3"}"#,
        ]
        try Data(pendingLines.map { $0 + "\n" }.joined().utf8).write(to: pendingFile)
        let photoFile = root.appendingPathComponent("\(photoID).bin")
        try photoBytes.write(to: photoFile)

        let payloadURL = root.appendingPathComponent("android.payload")
        let backupURL = root.appendingPathComponent("android.cupcakebackup")
        try NotebookBackupPayload.write(
            metadata: .init(platform: .android, appVersion: "1.0.0", schemaVersion: "25", excludedAttachments: []),
            sources: [
                .init(kind: .records, identifier: "notebook_provenance", file: provFile),
                .init(kind: .records, identifier: "protocols", file: protoFile),
                .init(kind: .records, identifier: "sessions", file: sessFile),
                .init(kind: .records, identifier: "annotations", file: annFile),
                .init(kind: .records, identifier: "instruments", file: instFile),
                .init(kind: .records, identifier: "instrument_usages", file: usageFile),
                .init(kind: .records, identifier: "metadata_tables", file: metaFile),
                .init(kind: .records, identifier: "instrument_jobs", file: jobFile),
                .init(kind: .records, identifier: "instrument_job_notes", file: jobNoteFile),
                .init(kind: .records, identifier: "pending_operations", file: pendingFile),
                .init(kind: .attachment, identifier: photoID, file: photoFile),
                .init(kind: .attachment, identifier: audioNoteID, file: audioFile),
            ],
            to: payloadURL
        )
        try NotebookBackupEnvelope.encrypt(from: payloadURL, to: backupURL, passphrase: "android-to-apple-pass")

        let restoreDir = root.appendingPathComponent("Restored", isDirectory: true)
        let restored = try NotebookBackupRestore.restore(from: backupURL, passphrase: "android-to-apple-pass", into: restoreDir)
        defer { PendingAnnotationFileStorage.removeContext(restored.metadata.summary.attachmentContextKey) }

        #expect(restored.metadata.sourcePlatform == .android)
        #expect(restored.metadata.sourceSchemaVersion == "25")
        #expect(restored.metadata.label == "Restored android-lab.example.org")
        #expect(restored.metadata.pausedPendingOperations.count == 3)
        #expect(restored.metadata.recordCounts["instrument_job_notes"] == 2)

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restored.storeURL)])
            let context = ModelContext(container)
            #expect(try context.fetchCount(FetchDescriptor<OutboxEntry>()) == 0)
            #expect(try context.fetchCount(FetchDescriptor<CachedSession>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedProtocol>()) == 1)
            let usage = try #require(try context.fetch(FetchDescriptor<CachedInstrumentUsage>()).first)
            #expect(usage.timeStarted != nil)
            let col = try #require(try context.fetch(FetchDescriptor<CachedMetadataColumn>()).first)
            #expect(col.serverID == -1)
            #expect(col.value == "Android offline col")
            let ann = try #require(try context.fetch(FetchDescriptor<CachedStepAnnotation>()).first)
            let fileURL = PendingAnnotationFileStorage.url(
                forFileName: try #require(ann.pendingFileName),
                contextKey: restored.metadata.summary.attachmentContextKey,
                allowLegacyFallback: false
            )
            #expect(try Data(contentsOf: fileURL) == photoBytes)
            let job = try #require(try context.fetch(FetchDescriptor<CachedInstrumentJob>()).first)
            let notes = try context.fetch(FetchDescriptor<CachedInstrumentJobNote>(sortBy: [SortDescriptor(\.order)]))
            #expect(notes.count == 2)
            #expect(notes.allSatisfy { $0.instrumentJobClientID == job.clientID })
            #expect(notes[0].role == "user")
            #expect(notes[0].serverID == 81)
            #expect(notes[0].annotationServerID == 901)
            #expect(notes[0].authorUsername == "androiduser")
            #expect(notes[1].role == "staff")
            #expect(notes[1].serverID == nil)
            #expect(notes[1].transcription == "WEBVTT")
            #expect(notes[1].language == "fr-FR")
            let audioURL = PendingAnnotationFileStorage.url(
                forFileName: try #require(notes[1].pendingFileName),
                contextKey: restored.metadata.summary.attachmentContextKey,
                allowLegacyFallback: false
            )
            #expect(try Data(contentsOf: audioURL) == audioBytes)
        }
    }

    @Test func bundlesPreDownloadedSyncedServerAttachmentsAndFallsBackToExcludedOnFailure() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-pre-download-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sourceStoreURL = root.appendingPathComponent("SyncedSource.store")
        let sourceContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: sourceStoreURL.lastPathComponent)
        defer { PendingAnnotationFileStorage.removeContext(sourceContextKey) }

        let downloadableID = UUID()
        let unavailableID = UUID()
        let serverPhotoBytes = Data([0xff, 0xd8, 0xaa, 0xbb, 0xcc, 0xff, 0xd9])

        let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: sourceStoreURL)])
        let context = ModelContext(container)
        let session = CachedSession(serverID: 10, name: "Synced Run", enabled: true, isRunning: false, status: "active")
        context.insert(session)
        context.insert(CachedSessionAnnotation(
            clientID: downloadableID,
            serverID: 501,
            sessionClientID: session.clientID,
            annotationText: "Downloaded photo",
            annotationType: "image",
            order: 0
        ))
        context.insert(CachedSessionAnnotation(
            clientID: unavailableID,
            serverID: 502,
            sessionClientID: session.clientID,
            annotationText: "Unavailable photo",
            annotationType: "image",
            order: 1
        ))
        try context.save()

        let candidates = NotebookBackupExport.syncedServerAttachments(in: container)
        #expect(candidates.count == 2)

        var sawDownloadStage = false
        let transferFile = try await NotebookBackupExport.prepareVerified(
            from: sourceStoreURL,
            attachmentContextKey: sourceContextKey,
            passphrase: "synced-attachment-passphrase",
            appVersion: "1.0.0",
            serverAttachmentsToDownload: candidates,
            downloadServerAttachment: { candidate, destination in
                if candidate.clientID == downloadableID {
                    try serverPhotoBytes.write(to: destination)
                    return Int64(serverPhotoBytes.count)
                }
                throw URLError(.cannotConnectToHost)
            },
            onStage: { stage in
                if case .downloadingAttachments = stage {
                    sawDownloadStage = true
                }
            }
        )
        defer { transferFile.discard() }

        #expect(sawDownloadStage)
        #expect(transferFile.summary.downloadedServerAttachmentCount == 1)
        #expect(transferFile.summary.failedServerAttachmentCount == 1)
        #expect(transferFile.summary.attachmentEntryCount == 1)
        #expect(transferFile.summary.excludedAttachmentCount == 1)

        let restoreDir = root.appendingPathComponent("Restored", isDirectory: true)
        let restored = try NotebookBackupRestore.restore(
            from: transferFile.archiveURL,
            passphrase: "synced-attachment-passphrase",
            into: restoreDir
        )
        defer { PendingAnnotationFileStorage.removeContext(restored.metadata.summary.attachmentContextKey) }

        #expect(restored.metadata.excludedAttachmentIDs == [unavailableID.uuidString.lowercased()])

        try autoreleasepool {
            let restoredContainer = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restored.storeURL)])
            let restoredContext = ModelContext(restoredContainer)
            let annotations = try restoredContext.fetch(FetchDescriptor<CachedSessionAnnotation>())
            let downloadedAnn = try #require(annotations.first { $0.clientID == downloadableID })
            let unavailableAnn = try #require(annotations.first { $0.clientID == unavailableID })
            let restoredURL = PendingAnnotationFileStorage.url(
                forFileName: try #require(downloadedAnn.pendingFileName),
                contextKey: restored.metadata.summary.attachmentContextKey,
                allowLegacyFallback: false
            )
            #expect(try Data(contentsOf: restoredURL) == serverPhotoBytes)
            #expect(unavailableAnn.pendingFileName == nil)
        }
    }

    @Test func benchValuesTableStaysLinkedToItsSessionNoteThroughBackupAndRestore() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-bench-values-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceStoreURL = root.appendingPathComponent("BenchSource.store")
        var noteID = UUID()
        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: sourceStoreURL)])
            let context = ModelContext(container)
            let session = CachedSession(name: "Offline Bench Run", enabled: true, isRunning: true, status: "running")
            let note = CachedSessionAnnotation(sessionClientID: session.clientID, annotationText: "Bench values")
            noteID = note.clientID
            context.insert(session)
            context.insert(note)
            context.insert(CachedMetadataTable(serverID: -3, name: "Bench values", canEdit: true))
            context.insert(CachedMetadataColumn(serverID: -7, metadataTableServerID: -3, name: "pH", type: "characteristics", columnPosition: 0, value: "7.4"))
            context.insert(CachedSessionAnnotationMetadataLink(sessionAnnotationClientID: note.clientID, metadataTableServerID: -3))
            context.insert(OutboxEntry(
                operationType: OutboxOperationType.setSessionAnnotationMetadataValue.rawValue,
                payloadJSON: try JSONEncoder().encode(SetSessionAnnotationMetadataValuePayload(columnName: "pH", value: "7.4")),
                relatedClientID: note.clientID,
                sequence: 1
            ))
            try context.save()
        }
        let payloadURL = root.appendingPathComponent("bench.payload")
        let backupURL = root.appendingPathComponent("bench.cupcakebackup")
        try NotebookBackupSnapshot.writeSupportedPayload(from: sourceStoreURL, to: payloadURL, appVersion: "1.0")
        try NotebookBackupEnvelope.encrypt(from: payloadURL, to: backupURL, passphrase: "bench values passphrase")
        let restored = try NotebookBackupRestore.restore(
            from: backupURL,
            passphrase: "bench values passphrase",
            into: root.appendingPathComponent("Restored", isDirectory: true)
        )
        defer { PendingAnnotationFileStorage.removeContext(restored.metadata.summary.attachmentContextKey) }

        let paused = try #require(restored.metadata.pausedPendingOperations.first)
        #expect(paused.operation == OutboxOperationType.setSessionAnnotationMetadataValue.rawValue)
        #expect(paused.relatedId == noteID.uuidString.lowercased())
        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restored.storeURL)])
            let context = ModelContext(container)
            let link = try #require(context.fetch(FetchDescriptor<CachedSessionAnnotationMetadataLink>()).first)
            #expect(link.sessionAnnotationClientID == noteID)
            let table = try #require(context.fetch(FetchDescriptor<CachedMetadataTable>()).first)
            #expect(table.serverID == link.metadataTableServerID)
            #expect(table.serverID < 0)
            let column = try #require(context.fetch(FetchDescriptor<CachedMetadataColumn>()).first)
            #expect(column.metadataTableServerID == table.serverID)
            #expect(column.name == "pH" && column.value == "7.4")
            #expect(try context.fetch(FetchDescriptor<CachedSessionAnnotation>()).first?.clientID == noteID)
        }
    }

    @Test func dictationTermsSurviveBackupAndRestoreWithTheirParentsAndQueuedChanges() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-terms-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceStoreURL = root.appendingPathComponent("TermsSource.store")
        var projectID = UUID()
        var protocolID = UUID()
        var localTermID = UUID()
        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: sourceStoreURL)])
            let context = ModelContext(container)
            let project = CachedProject(serverID: 101, projectName: "LRRK2 study")
            let protocolModel = CachedProtocol(protocolTitle: "Rab10 blot", enabled: true)
            projectID = project.clientID
            protocolID = protocolModel.clientID
            context.insert(project)
            context.insert(protocolModel)
            context.insert(CachedTranscriptionTerm(serverID: 701, text: "RAB8A", spokenForm: "rab eight a", scope: .global))
            context.insert(CachedTranscriptionTerm(serverID: 702, text: "LRRK2", spokenForm: "lark two", scope: .project, projectServerID: 101, canEdit: false, pendingUpdate: true))
            let local = CachedTranscriptionTerm(text: "Superdex 75", scope: .protocol, protocolClientID: protocolModel.clientID)
            localTermID = local.clientID
            context.insert(local)
            context.insert(CachedTranscriptionTerm(text: "Orphan", scope: .project, projectClientID: UUID()))
            context.insert(OutboxEntry(
                operationType: OutboxOperationType.createTranscriptionTerm.rawValue,
                payloadJSON: Data(),
                relatedClientID: local.clientID,
                sequence: 1
            ))
            try context.save()
        }
        let payloadURL = root.appendingPathComponent("terms.payload")
        let backupURL = root.appendingPathComponent("terms.cupcakebackup")
        try NotebookBackupSnapshot.writeSupportedPayload(from: sourceStoreURL, to: payloadURL, appVersion: "1.0")
        try NotebookBackupEnvelope.encrypt(from: payloadURL, to: backupURL, passphrase: "dictation terms passphrase")
        let restored = try NotebookBackupRestore.restore(
            from: backupURL,
            passphrase: "dictation terms passphrase",
            into: root.appendingPathComponent("Restored", isDirectory: true)
        )
        defer { PendingAnnotationFileStorage.removeContext(restored.metadata.summary.attachmentContextKey) }

        let paused = try #require(restored.metadata.pausedPendingOperations.first)
        #expect(paused.operation == OutboxOperationType.createTranscriptionTerm.rawValue)
        #expect(paused.relatedId == localTermID.uuidString.lowercased())
        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restored.storeURL)])
            let context = ModelContext(container)
            let terms = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<CachedTranscriptionTerm>()).map { ($0.text, $0) })
            #expect(terms.count == 3)
            #expect(terms["Orphan"] == nil)
            #expect(terms["RAB8A"]?.scope == .global)
            #expect(terms["RAB8A"]?.spokenForm == "rab eight a")
            #expect(terms["RAB8A"]?.serverID == 701)
            #expect(terms["LRRK2"]?.projectClientID == projectID)
            #expect(terms["LRRK2"]?.projectServerID == 101)
            #expect(terms["LRRK2"]?.canEdit == false)
            #expect(terms["LRRK2"]?.pendingUpdate == true)
            #expect(terms["Superdex 75"]?.clientID == localTermID)
            #expect(terms["Superdex 75"]?.protocolClientID == protocolID)
            #expect(terms["Superdex 75"]?.serverID == nil)
        }
    }

    @Test func jobNotesSurviveBackupAndRestoreWithTheirFilesRolesAndQueuedUploads() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-job-notes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceStoreURL = root.appendingPathComponent("JobNotesSource.store")
        let sourceContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: sourceStoreURL.lastPathComponent)
        defer { PendingAnnotationFileStorage.removeContext(sourceContextKey) }
        let audioBytes = Data([0, 0, 0, 0x18, 0x66, 0x74, 0x79, 0x70, 1, 2, 3])
        let audioID = UUID()
        let audioFileName = try PendingAnnotationFileStorage.persist(audioBytes, clientID: audioID, fileExtension: "m4a", contextKey: sourceContextKey)
        var jobID = UUID()
        var syncedImageID = UUID()
        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: sourceStoreURL)])
            let context = ModelContext(container)
            let job = CachedInstrumentJob(serverID: 404, jobName: "HEp-3 follow-up run")
            jobID = job.clientID
            context.insert(job)
            context.insert(CachedInstrumentJobNote(
                serverID: 81,
                annotationServerID: 901,
                instrumentJobClientID: job.clientID,
                annotationText: "Samples are in rack B.",
                role: "user",
                authorUsername: "requester",
                canEdit: false,
                canDelete: false,
                createdAt: "2026-12-25T09:00:00Z"
            ))
            let image = CachedInstrumentJobNote(
                serverID: 82,
                annotationServerID: 902,
                instrumentJobClientID: job.clientID,
                annotationText: "",
                annotationType: "image",
                role: "staff",
                order: 1,
                createdAt: "2026-12-25T09:30:00Z"
            )
            syncedImageID = image.clientID
            context.insert(image)
            context.insert(CachedInstrumentJobNote(
                clientID: audioID,
                instrumentJobClientID: job.clientID,
                annotationText: "",
                annotationType: "audio",
                role: "staff",
                order: 2,
                authorUsername: "testuser",
                transcription: "WEBVTT",
                language: "fr",
                transcribed: true,
                pendingFileName: audioFileName,
                hasFile: true,
                createdAt: "2026-12-25T10:00:00Z"
            ))
            context.insert(CachedInstrumentJobNote(instrumentJobClientID: UUID(), annotationText: "Orphan", createdAt: "2026-12-25T10:00:00Z"))
            context.insert(OutboxEntry(
                operationType: OutboxOperationType.createInstrumentJobFileNote.rawValue,
                payloadJSON: Data(),
                relatedClientID: audioID,
                sequence: 1
            ))
            try context.save()
        }
        let payloadURL = root.appendingPathComponent("job-notes.payload")
        let backupURL = root.appendingPathComponent("job-notes.cupcakebackup")
        try NotebookBackupSnapshot.writeSupportedPayload(from: sourceStoreURL, to: payloadURL, appVersion: "1.0", attachmentContextKey: sourceContextKey)
        try NotebookBackupEnvelope.encrypt(from: payloadURL, to: backupURL, passphrase: "job notes passphrase")
        let restored = try NotebookBackupRestore.restore(
            from: backupURL,
            passphrase: "job notes passphrase",
            into: root.appendingPathComponent("Restored", isDirectory: true)
        )
        defer { PendingAnnotationFileStorage.removeContext(restored.metadata.summary.attachmentContextKey) }

        #expect(restored.metadata.excludedAttachmentIDs == [syncedImageID.uuidString.lowercased()])
        #expect(restored.metadata.recordCounts["instrument_job_notes"] == 3)
        let paused = try #require(restored.metadata.pausedPendingOperations.first)
        #expect(paused.operation == OutboxOperationType.createInstrumentJobFileNote.rawValue)
        #expect(paused.relatedId == audioID.uuidString.lowercased())
        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restored.storeURL)])
            let context = ModelContext(container)
            let notes = try context.fetch(FetchDescriptor<CachedInstrumentJobNote>(sortBy: [SortDescriptor(\.order)]))
            #expect(notes.count == 3)
            #expect(notes.allSatisfy { $0.instrumentJobClientID == jobID })
            #expect(notes[0].annotationText == "Samples are in rack B.")
            #expect(notes[0].role == "user")
            #expect(notes[0].serverID == 81)
            #expect(notes[0].annotationServerID == 901)
            #expect(notes[0].authorUsername == "requester")
            #expect(notes[0].canEdit == false)
            #expect(notes[1].clientID == syncedImageID)
            #expect(notes[1].pendingFileName == nil)
            #expect(notes[2].clientID == audioID)
            #expect(notes[2].role == "staff")
            #expect(notes[2].serverID == nil)
            #expect(notes[2].transcription == "WEBVTT")
            #expect(notes[2].language == "fr")
            #expect(notes[2].canEdit)
            let restoredFileName = try #require(notes[2].pendingFileName)
            let restoredURL = PendingAnnotationFileStorage.url(
                forFileName: restoredFileName,
                contextKey: restored.metadata.summary.attachmentContextKey,
                allowLegacyFallback: false
            )
            #expect(try Data(contentsOf: restoredURL) == audioBytes)
        }
    }

    private func createMinimalEncryptedBackup(in root: URL, passphrase: String) throws -> URL {
        let sourceStoreURL = root.appendingPathComponent("MinimalSource-\(UUID().uuidString).store")
        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: sourceStoreURL)])
            let context = ModelContext(container)
            context.insert(CachedSession(name: "Minimal Session", enabled: true, isRunning: nil, status: "draft"))
            try context.save()
        }
        let payloadURL = root.appendingPathComponent("minimal-\(UUID().uuidString).payload")
        let backupURL = root.appendingPathComponent("minimal-\(UUID().uuidString).cupcakebackup")
        try NotebookBackupSnapshot.writeSupportedPayload(from: sourceStoreURL, to: payloadURL, appVersion: "1.0")
        try NotebookBackupEnvelope.encrypt(from: payloadURL, to: backupURL, passphrase: passphrase)
        return backupURL
    }

    @Test func restoresBundledTutorialSeedV1() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL.deletingLastPathComponent().deletingLastPathComponent()
        let seedURL = repoRoot
            .appendingPathComponent("Cupcake", isDirectory: true)
            .appendingPathComponent("Resources", isDirectory: true)
            .appendingPathComponent("Tutorial", isDirectory: true)
            .appendingPathComponent("tutorial-seed-v1.cupcakebackup")
        #expect(FileManager.default.fileExists(atPath: seedURL.path))

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-tutorial-seed-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let restored = try NotebookBackupRestore.restore(
            from: seedURL,
            passphrase: "cupcake-tutorial-seed-v1",
            into: root,
            label: "Tutorial Seed"
        )
        defer { PendingAnnotationFileStorage.removeContext(restored.metadata.summary.attachmentContextKey) }

        #expect(restored.metadata.pausedPendingOperations.isEmpty)
        #expect(restored.metadata.excludedAttachmentIDs.isEmpty)

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: restored.storeURL)])
            let context = ModelContext(container)

            let protocols = try context.fetch(FetchDescriptor<CachedProtocol>())
            #expect(protocols.count == 1)
            let proto = try #require(protocols.first)
            #expect(proto.clientID == UUID(uuidString: "11111111-0000-4000-8000-000000000001"))
            #expect(proto.serverID == nil)
            #expect(proto.sections.count == 10)
            let totalSteps = proto.sections.reduce(0) { $0 + $1.steps.count }
            #expect(totalSteps == 70)

            let storageObjects = try context.fetch(FetchDescriptor<CachedStorageObject>())
            #expect(storageObjects.count == 3)
            let instruments = try context.fetch(FetchDescriptor<CachedInstrument>())
            #expect(instruments.count == 5)
            let reagents = try context.fetch(FetchDescriptor<CachedReagent>())
            #expect(reagents.count == 29)
            let storedReagents = try context.fetch(FetchDescriptor<CachedStoredReagent>())
            #expect(storedReagents.count == 14)
            #expect(storedReagents.allSatisfy { $0.serverID == nil })
            let reagentActions = try context.fetch(FetchDescriptor<CachedReagentAction>())
            #expect(reagentActions.count == 1)
            let stepReagents = try context.fetch(FetchDescriptor<CachedStepReagent>())
            #expect(stepReagents.count == 24)
            #expect(stepReagents.contains { $0.scalable })
            let sessions = try context.fetch(FetchDescriptor<CachedSession>())
            #expect(sessions.count == 1)
            #expect(sessions.first?.serverID == nil)
            let annotations = try context.fetch(FetchDescriptor<CachedStepAnnotation>())
            #expect(annotations.count == 3)
            let timeKeepers = try context.fetch(FetchDescriptor<CachedTimeKeeper>())
            #expect(timeKeepers.count == 1)
            let projects = try context.fetch(FetchDescriptor<CachedProject>())
            #expect(projects.count == 1)
            #expect(projects.first?.serverID == nil)
            let jobs = try context.fetch(FetchDescriptor<CachedInstrumentJob>())
            #expect(jobs.count == 1)
            #expect(jobs.first?.serverID == nil)
            #expect(jobs.first?.projectClientID == UUID(uuidString: "44444444-0000-4000-8000-000000000001"))

            let imageAnn = try #require(annotations.first { $0.annotationType == "image" })
            let audioAnn = try #require(annotations.first { $0.annotationType == "audio" })
            let imageURL = PendingAnnotationFileStorage.url(
                forFileName: try #require(imageAnn.pendingFileName),
                contextKey: restored.metadata.summary.attachmentContextKey,
                allowLegacyFallback: false
            )
            let audioURL = PendingAnnotationFileStorage.url(
                forFileName: try #require(audioAnn.pendingFileName),
                contextKey: restored.metadata.summary.attachmentContextKey,
                allowLegacyFallback: false
            )
            #expect(try Data(contentsOf: imageURL).count > 0)
            #expect(try Data(contentsOf: audioURL).count > 0)
        }
    }

    @Test func backupExportAndRestoreRoundTripPreservesChecklistProgressAndDropsUnknownIDs() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-checklist-rt-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "cupcake-checklist-rt-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let checklistStore = BenchChecklistStore(defaults: defaults)

        let sourceStoreURL = root.appendingPathComponent("SourceChecklist.store")
        let sourceContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: sourceStoreURL.lastPathComponent)
        let sessionID = UUID()
        let stepID = UUID()
        let stepReagentID = UUID()
        let strayStepID = UUID()

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: sourceStoreURL)])
            let ctx = ModelContext(container)
            let proto = CachedProtocol(protocolTitle: "Prep", enabled: true)
            let section = CachedProtocolSection(sectionDescription: "Step 1", order: 0, protocolModel: proto)
            let step = CachedProtocolStep(clientID: stepID, stepDescription: "Mix", order: 0, section: section)
            proto.sections = [section]
            section.steps = [step]
            let reagent = CachedReagent(name: "Tris", unit: "mL")
            let stepReagent = CachedStepReagent(clientID: stepReagentID, stepClientID: stepID, reagentClientID: reagent.clientID, quantity: 5)
            let session = CachedSession(clientID: sessionID, name: "Run 1", enabled: true, isRunning: nil, status: "active", protocolClientIDs: [proto.clientID])
            ctx.insert(proto)
            ctx.insert(reagent)
            ctx.insert(stepReagent)
            ctx.insert(session)
            try ctx.save()
        }

        checklistStore.setStepCompleted(true, sessionClientID: sessionID, stepClientID: stepID, contextKey: sourceContextKey)
        checklistStore.setStepCompleted(true, sessionClientID: sessionID, stepClientID: strayStepID, contextKey: sourceContextKey)
        checklistStore.setReagentCompleted(true, sessionClientID: sessionID, stepReagentClientID: stepReagentID, contextKey: sourceContextKey)

        let payloadURL = root.appendingPathComponent("payload.bin")
        let backupURL = root.appendingPathComponent("checklist.cupcakebackup")
        try NotebookBackupSnapshot.writeSupportedPayload(
            from: sourceStoreURL,
            to: payloadURL,
            appVersion: "1.3.0",
            attachmentContextKey: sourceContextKey,
            checklistStore: checklistStore
        )
        try NotebookBackupEnvelope.encrypt(from: payloadURL, to: backupURL, passphrase: "test-checklist-passphrase")

        let restoredDir = root.appendingPathComponent("restored", isDirectory: true)
        let restored = try NotebookBackupRestore.restore(
            from: backupURL,
            passphrase: "test-checklist-passphrase",
            into: restoredDir,
            checklistStore: checklistStore
        )
        let restoredKey = restored.metadata.summary.attachmentContextKey
        #expect(checklistStore.isStepCompleted(sessionClientID: sessionID, stepClientID: stepID, contextKey: restoredKey) == true)
        #expect(checklistStore.isStepCompleted(sessionClientID: sessionID, stepClientID: strayStepID, contextKey: restoredKey) == false)
        #expect(checklistStore.isReagentCompleted(sessionClientID: sessionID, stepReagentClientID: stepReagentID, contextKey: restoredKey) == true)
        #expect(checklistStore.hasAnyCheckedItems(sessionClientID: sessionID, contextKey: "other-instance") == false)
    }

    @Test @MainActor
    func backupExportAndRestorePreservesBulkMetadataEditAndPausedOperation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bulk-meta-backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sourceStoreURL = root.appendingPathComponent("SourceBulkMeta.store")
        let sourceContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: sourceStoreURL.lastPathComponent)
        let expectedTimestamp = "2026-12-26T10:00:00.000000Z"

        let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: sourceStoreURL)])
        let ctx = ModelContext(container)
        ctx.insert(CachedMetadataTable(serverID: 400, name: "SDRF Table", sampleCount: 4, version: "1", canEdit: true))
        ctx.insert(CachedMetadataColumn(
            serverID: 401,
            metadataTableServerID: 400,
            name: "characteristics[organism]",
            type: "characteristics",
            columnPosition: 0,
            value: "Homo sapiens",
            updatedAt: expectedTimestamp
        ))
        try ctx.save()

        let token: @Sendable () -> String? = { nil }
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1")!)
        let columnSync = MetadataColumnSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token)
        let outbox = OutboxService(
            modelContainer: container,
            protocolSync: ProtocolSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            sessionSync: SessionSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            stepReagentSync: StepReagentSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            stepAnnotationSync: StepAnnotationSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            sessionAnnotationSync: SessionAnnotationSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            inventorySync: InventorySyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            instrumentSync: InstrumentSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            projectSync: ProjectSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            instrumentJobSync: InstrumentJobSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            metadataColumnSync: columnSync
        )

        let updates = [
            BulkSampleValueUpdate(sampleIndex: 1, value: "Mus musculus"),
            BulkSampleValueUpdate(sampleIndex: 2, value: "Mus musculus"),
            BulkSampleValueUpdate(sampleIndex: 3, value: "Rattus norvegicus"),
        ]
        try await columnSync.applyLocalBulkSampleValueUpdates(columnServerID: 401, updates: updates)
        try await outbox.enqueueBulkUpdateMetadataColumnValues(
            columnServerID: 401,
            tableServerID: 400,
            updates: updates,
            expectedUpdatedAt: expectedTimestamp
        )

        let payloadURL = root.appendingPathComponent("bulk-meta.payload")
        let backupURL = root.appendingPathComponent("bulk-meta.cupcakebackup")
        try NotebookBackupSnapshot.writeSupportedPayload(
            from: sourceStoreURL,
            to: payloadURL,
            appVersion: "1.5.0",
            attachmentContextKey: sourceContextKey
        )
        try NotebookBackupEnvelope.encrypt(from: payloadURL, to: backupURL, passphrase: "bulk-meta-passphrase")

        let restoredDir = root.appendingPathComponent("restored", isDirectory: true)
        let restored = try NotebookBackupRestore.restore(
            from: backupURL,
            passphrase: "bulk-meta-passphrase",
            into: restoredDir
        )

        let pausedBulk = try #require(restored.metadata.pausedPendingOperations.first { $0.operation == "bulkUpdateMetadataColumnValues" })
        let payloadData = try #require(pausedBulk.payloadBase64.flatMap { Data(base64Encoded: $0) })
        let decodedPayload = try JSONDecoder().decode(BulkUpdateMetadataColumnValuesPayload.self, from: payloadData)
        #expect(decodedPayload.columnServerID == 401)
        #expect(decodedPayload.tableServerID == 400)
        #expect(decodedPayload.expectedUpdatedAt == expectedTimestamp)
        #expect(decodedPayload.updates == updates)

        let restoredContainer = try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, url: restored.storeURL)]
        )
        let restoredColumn = try #require(ModelContext(restoredContainer).fetch(FetchDescriptor<CachedMetadataColumn>()).first)
        #expect(restoredColumn.modifiers.contains(MetadataColumnModifier(samples: "1-2", value: "Mus musculus")))
        #expect(restoredColumn.modifiers.contains(MetadataColumnModifier(samples: "3", value: "Rattus norvegicus")))
    }
}
