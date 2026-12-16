import CupcakeModels
import Foundation
import SwiftData
import Testing

@testable import Cupcake

@MainActor
struct NotebookRecoveryArchiveTests {
    @Test("Recovery reads an open SQLite store and includes only its pending attachments")
    func collectsReferencedFilesAndReportsMissingOnes() throws {
        try withDirectory { root in
            let source = root.appendingPathComponent("Notebook.store")
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let configuration = ModelConfiguration(schema: schema, url: source)
            let container = try ModelContainer(for: schema, configurations: [configuration])
            let context = ModelContext(container)

            let photo = Data([1, 2, 3, 4])
            let filename = try PendingAnnotationFileStorage.persist(photo, clientID: UUID(), fileExtension: "jpg")
            let unrelated = try PendingAnnotationFileStorage.persist(Data([8, 9]), clientID: UUID(), fileExtension: "jpg")
            defer {
                PendingAnnotationFileStorage.remove(fileName: filename)
                PendingAnnotationFileStorage.remove(fileName: unrelated)
            }
            let missing = "\(UUID().uuidString).m4a"
            let sessionID = UUID()
            context.insert(CachedSessionAnnotation(sessionClientID: sessionID, annotationText: "", annotationType: "image", pendingFileName: filename))
            context.insert(CachedStepAnnotation(
                sessionClientID: sessionID, stepClientID: UUID(), annotationText: "", annotationType: "audio", pendingFileName: missing
            ))
            try context.save()

            let contents = root.appendingPathComponent("Contents")
            try NotebookRecoveryArchive.collect(from: source, into: contents)
            let exported = contents.appendingPathComponent("Original")
            let attachments = exported.appendingPathComponent("PendingAnnotationFiles")
            #expect(try FileManager.default.contentsOfDirectory(atPath: attachments.path) == [filename])
            #expect(try Data(contentsOf: attachments.appendingPathComponent(filename)) == photo)

            let manifest = try manifest(in: contents)
            #expect(manifest["activeStoreDirectory"] as? String == "Original")
            let rows = try #require(manifest["stores"] as? [[String: Any]])
            #expect(rows.first?["pendingAttachmentsIdentified"] as? Bool == true)
            #expect(rows.first?["missingPendingAttachments"] as? [String] == [missing])

            let exportedConfiguration = ModelConfiguration(schema: schema, url: exported.appendingPathComponent("Notebook.store"))
            let exportedContainer = try ModelContainer(for: schema, configurations: [exportedConfiguration])
            let exportedContext = ModelContext(exportedContainer)
            #expect(try exportedContext.fetchCount(FetchDescriptor<CachedSessionAnnotation>()) == 1)
            #expect(try exportedContext.fetchCount(FetchDescriptor<CachedStepAnnotation>()) == 1)
        }
    }

    @Test("A damaged store can be saved with its companion files and retained attachments")
    func preservesUnreadableBytesAndCreatesAZip() throws {
        try withDirectory { root in
            let original = root.appendingPathComponent("Notebook.store")
            let broken = Data(repeating: 0x5a, count: 4096)
            let wal = Data([9, 8, 7])
            try broken.write(to: original)
            try wal.write(to: URL(fileURLWithPath: original.path + "-wal"))

            let generationID = UUID().uuidString
            let generations = NotebookStoreUpdates.generationsDirectory(for: original)
            let generation = generations.appendingPathComponent(generationID)
            let previous = generation.appendingPathComponent("PreviousAttachments")
            try FileManager.default.createDirectory(at: previous, withIntermediateDirectories: true)
            try Data([255]).write(to: previous.appendingPathComponent("old-photo.jpg"))
            try broken.write(to: generation.appendingPathComponent(original.lastPathComponent))
            try Data(generationID.utf8).write(to: generations.appendingPathComponent("active"))

            let contents = root.appendingPathComponent("Contents")
            try NotebookRecoveryArchive.collect(from: original, into: contents)
            let exported = contents.appendingPathComponent("Original")
            #expect(try Data(contentsOf: exported.appendingPathComponent(original.lastPathComponent)) == broken)
            #expect(try Data(contentsOf: exported.appendingPathComponent(original.lastPathComponent + "-wal")) == wal)
            let exportedPrevious = contents.appendingPathComponent("Generations/\(generationID)/PreviousAttachments/old-photo.jpg")
            #expect(try Data(contentsOf: exportedPrevious) == Data([255]))
            let manifest = try manifest(in: contents)
            #expect(manifest["activeStoreDirectory"] as? String == "Generations/\(generationID)")
            let rows = try #require(manifest["stores"] as? [[String: Any]])
            #expect(rows.first?["storage"] as? String == "originalFiles")
            #expect(rows.first?["pendingAttachmentsIdentified"] as? Bool == false)

            let archive = try NotebookRecoveryArchive.prepare(for: original)
            defer { archive.discard() }
            let handle = try FileHandle(forReadingFrom: archive.url)
            defer { try? handle.close() }
            #expect(try handle.read(upToCount: 4) == Data([0x50, 0x4b, 0x03, 0x04]))
            #if os(macOS)
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            unzip.arguments = ["-tq", archive.url.path]
            try unzip.run()
            unzip.waitUntilExit()
            #expect(unzip.terminationStatus == 0)
            #endif
            #expect(try Data(contentsOf: original) == broken)
        }
    }

    private func manifest(in contents: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: contents.appendingPathComponent("manifest.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func withDirectory(_ action: (URL) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try action(root)
    }
}
