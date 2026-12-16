import CupcakeModels
import Foundation
import SwiftData
import Testing

@testable import Cupcake

@MainActor
struct NotebookRecoveryImportTests {
    @Test func recoversNotebookFromRecoveryZipWithAttachmentsAndPausedOutbox() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-zip-recover-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let sourceStoreURL = root.appendingPathComponent("Original.store")
        let sourceContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: sourceStoreURL.lastPathComponent)
        defer { PendingAnnotationFileStorage.removeContext(sourceContextKey) }

        let photoID = UUID()
        let photoBytes = Data([0xff, 0xd8, 0x01, 0x02, 0x03, 0xff, 0xd9])
        let photoFileName = try PendingAnnotationFileStorage.persist(
            photoBytes,
            clientID: photoID,
            fileExtension: "jpg",
            contextKey: sourceContextKey
        )

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: sourceStoreURL)])
            let context = ModelContext(container)
            context.insert(InstanceMetadata(
                singletonKey: "singleton",
                baseURLString: "https://recover.example.org",
                username: "labuser",
                isForceOffline: false
            ))
            let proto = CachedProtocol(protocolTitle: "Recovery Protocol", enabled: true)
            let section = CachedProtocolSection(order: 0, protocolModel: proto)
            let step = CachedProtocolStep(stepDescription: "Step 1", order: 0, section: section)
            proto.sections = [section]
            section.steps = [step]
            let session = CachedSession(name: "Recovery Session", enabled: true, isRunning: nil, status: "active")
            let ann = CachedStepAnnotation(
                clientID: photoID,
                sessionClientID: session.clientID,
                stepClientID: step.clientID,
                annotationText: "Recovered photo",
                annotationType: "image",
                pendingFileName: photoFileName
            )
            context.insert(proto)
            context.insert(session)
            context.insert(ann)
            context.insert(OutboxEntry(
                operationType: OutboxOperationType.createStepImageAnnotation.rawValue,
                payloadJSON: Data("{}".utf8),
                relatedClientID: photoID,
                sequence: 1
            ))
            try context.save()
        }

        let archive = try NotebookRecoveryArchive.prepare(for: sourceStoreURL)
        defer { archive.discard() }

        let restoreDir = root.appendingPathComponent("RecoveredStores", isDirectory: true)
        let recovered = try NotebookRecoveryImport.recover(from: archive.url, into: restoreDir)
        defer { PendingAnnotationFileStorage.removeContext(recovered.metadata.summary.attachmentContextKey) }

        #expect(recovered.metadata.label == "Recovered recover.example.org")
        #expect(recovered.metadata.sourceBaseURL == "https://recover.example.org")
        #expect(recovered.metadata.sourceUsername == "labuser")
        #expect(recovered.metadata.pausedPendingOperations.count == 1)

        PendingAnnotationFileStorage.removeContext(sourceContextKey)

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: recovered.storeURL)])
            let context = ModelContext(container)
            #expect(try context.fetchCount(FetchDescriptor<OutboxEntry>()) == 0)
            #expect(try context.fetchCount(FetchDescriptor<CachedSession>()) == 1)
            #expect(try context.fetchCount(FetchDescriptor<CachedProtocol>()) == 1)
            let meta = try #require(try context.fetch(FetchDescriptor<InstanceMetadata>()).first)
            #expect(meta.isForceOffline == true)
            let ann = try #require(try context.fetch(FetchDescriptor<CachedStepAnnotation>()).first)
            let restoredURL = PendingAnnotationFileStorage.url(
                forFileName: try #require(ann.pendingFileName),
                contextKey: recovered.metadata.summary.attachmentContextKey,
                allowLegacyFallback: false
            )
            #expect(try Data(contentsOf: restoredURL) == photoBytes)
        }
    }

    @Test func prunesObsoleteGenerationsAfterSecondConfirmedLaunch() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-prune-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let original = root.appendingPathComponent("Notebook.store")
        let generations = NotebookStoreUpdates.generationsDirectory(for: original)
        let oldestID = UUID().uuidString
        let previousID = UUID().uuidString
        let activeID = UUID().uuidString

        let oldestDir = generations.appendingPathComponent(oldestID, isDirectory: true)
        let previousDir = generations.appendingPathComponent(previousID, isDirectory: true)
        let activeDir = generations.appendingPathComponent(activeID, isDirectory: true)
        let stagingDir = generations.appendingPathComponent("staging-\(UUID().uuidString)", isDirectory: true)

        let files = FileManager.default
        for dir in [oldestDir, previousDir, activeDir, stagingDir] {
            try files.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: oldestDir.path)
        try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -600)], ofItemAtPath: previousDir.path)
        try files.setAttributes([.modificationDate: Date()], ofItemAtPath: activeDir.path)

        NotebookStoreUpdates.pruneGenerations(for: original, activeGenerationID: activeID)
        #expect(!files.fileExists(atPath: stagingDir.path))
        #expect(files.fileExists(atPath: oldestDir.path))
        #expect(files.fileExists(atPath: previousDir.path))
        #expect(files.fileExists(atPath: activeDir.path))
        #expect(files.fileExists(atPath: activeDir.appendingPathComponent(".launch-verified").path))

        NotebookStoreUpdates.pruneGenerations(for: original, activeGenerationID: activeID)
        #expect(!files.fileExists(atPath: oldestDir.path))
        #expect(files.fileExists(atPath: previousDir.path))
        #expect(files.fileExists(atPath: activeDir.path))
    }

    @Test func rejectsInvalidRecoveryZipWithoutPublishing() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cupcake-bad-zip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let badZip = root.appendingPathComponent("not-a-zip.zip")
        try Data("not a zip archive".utf8).write(to: badZip)
        let restoreDir = root.appendingPathComponent("Recovered", isDirectory: true)
        try FileManager.default.createDirectory(at: restoreDir, withIntermediateDirectories: true)

        #expect(throws: NotebookRecoveryImport.Failure.invalidArchive) {
            _ = try NotebookRecoveryImport.recover(from: badZip, into: restoreDir)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: restoreDir.path).isEmpty)
    }
}
