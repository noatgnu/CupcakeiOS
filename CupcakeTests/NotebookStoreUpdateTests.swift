import CupcakeModels
import Foundation
import SwiftData
import Testing

@testable import Cupcake

@MainActor
struct NotebookStoreUpdateTests {
    @Test("A staged notebook upgrade publishes the new store and retains the original and pending attachment")
    func publishesValidatedGeneration() throws {
        try withLegacyStore { original, reference, attachmentName, attachmentBytes in
            let expected = try NotebookStoreUpdates.modelHashes(at: reference)
            let originalHashes = try NotebookStoreUpdates.modelHashes(at: original)
            #expect(originalHashes != expected)

            do {
                let upgraded = try open(at: original, matching: expected) { container, destination in
                    let rows = try ModelContext(container).fetch(FetchDescriptor<NotebookFixtureV2.Note>())
                    let note = try #require(rows.first)
                    #expect(note.text == "Unsynced note")
                    #expect(note.pendingFileName == attachmentName)
                    try PendingAnnotationFileStorage.copyForRecovery(fileNames: [attachmentName], to: destination)
                }
                let context = ModelContext(upgraded)
                let note = try #require(try context.fetch(FetchDescriptor<NotebookFixtureV2.Note>()).first)
                #expect(note.title == nil)
                note.title = "Edited after upgrade"
                try context.save()
            }

            #expect(try NotebookStoreUpdates.modelHashes(at: original) == originalHashes)
            let generations = original.appendingPathExtension("generations")
            let selected = try String(contentsOf: generations.appendingPathComponent("active"), encoding: .utf8)
            let recovery = generations.appendingPathComponent(selected)
                .appendingPathComponent("PreviousAttachments")
                .appendingPathComponent(attachmentName)
            PendingAnnotationFileStorage.remove(fileName: attachmentName)
            #expect(try Data(contentsOf: recovery) == attachmentBytes)

            let live = NotebookStoreUpdates.liveStoreURL(for: original)
            #expect(live != original)
            #expect(live.deletingLastPathComponent().lastPathComponent == selected)
            #expect(try NotebookStoreUpdates.modelHashes(at: live) == expected)

            let reopened = try open(at: original, matching: expected) { _, _ in
                Issue.record("An already published notebook entered migration again")
            }
            let reopenedNotes = try ModelContext(reopened).fetch(FetchDescriptor<NotebookFixtureV2.Note>())
            #expect(reopenedNotes.map(\.title) == ["Edited after upgrade"])
        }
    }

    @Test("A failed update keeps the original notebook selected and can be retried")
    func validationFailureLeavesSourceAvailable() throws {
        try withLegacyStore { original, reference, _, _ in
            let expected = try NotebookStoreUpdates.modelHashes(at: reference)
            let originalHashes = try NotebookStoreUpdates.modelHashes(at: original)
            #expect(throws: CocoaError.self) {
                try open(at: original, matching: expected) { _, _ in
                    throw CocoaError(.fileWriteOutOfSpace)
                }
            }

            let selected = original.appendingPathExtension("generations").appendingPathComponent("active")
            #expect(!FileManager.default.fileExists(atPath: selected.path))
            #expect(NotebookStoreUpdates.liveStoreURL(for: original) == original)
            #expect(try NotebookStoreUpdates.modelHashes(at: original) == originalHashes)

            let retried = try open(at: original, matching: expected) { _, _ in }
            let notes = try ModelContext(retried).fetch(FetchDescriptor<NotebookFixtureV2.Note>())
            #expect(notes.map(\.text) == ["Unsynced note"])
        }
    }

    @Test("A notebook written by a model version the migration plan does not know still opens with its data")
    func unplannedModelVersionOpensByInference() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = directory.appendingPathComponent("Notebook.store")
        let unplannedSchema = Schema(versionedSchema: NotebookFixtureUnplanned.self)
        try autoreleasepool {
            let unplanned = try ModelContainer(
                for: unplannedSchema,
                configurations: [ModelConfiguration(schema: unplannedSchema, url: store)]
            )
            let context = ModelContext(unplanned)
            context.insert(NotebookFixtureUnplanned.Note(text: "Written before the plan knew this model", pendingFileName: "", archived: true))
            try context.save()
        }

        let schema = Schema(versionedSchema: NotebookFixtureV2.self)
        let configuration = ModelConfiguration(schema: schema, url: store)
        #expect(throws: (any Error).self) {
            _ = try ModelContainer(for: schema, migrationPlan: NotebookFixturePlan.self, configurations: [configuration])
        }

        let opened = try CupcakeApp.openNotebookContainer(
            schema: schema,
            migrationPlan: NotebookFixturePlan.self,
            configuration: configuration
        )
        let notes = try ModelContext(opened).fetch(FetchDescriptor<NotebookFixtureV2.Note>())
        #expect(notes.map(\.text) == ["Written before the plan knew this model"])
    }

    private func withLegacyStore(_ run: (URL, URL, String, Data) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }

        let bytes = Data([1, 3, 5, 7])
        let fileName = try PendingAnnotationFileStorage.persist(bytes, clientID: UUID(), fileExtension: "jpg")
        defer { PendingAnnotationFileStorage.remove(fileName: fileName) }
        let original = directory.appendingPathComponent("Notebook.store")
        let reference = directory.appendingPathComponent("Reference.store")
        let legacySchema = Schema(versionedSchema: NotebookFixtureV1.self)
        let legacy = try ModelContainer(
            for: legacySchema,
            configurations: [ModelConfiguration(schema: legacySchema, url: original)]
        )
        let context = ModelContext(legacy)
        context.insert(NotebookFixtureV1.Note(text: "Unsynced note", pendingFileName: fileName))
        try context.save()
        try autoreleasepool { _ = try makeCurrentStore(at: reference) }
        try run(original, reference, fileName, bytes)
        #expect(try context.fetchCount(FetchDescriptor<NotebookFixtureV1.Note>()) == 1)
    }

    private func open(
        at original: URL,
        matching expected: [String: Data],
        saveRecoveryAttachments: (ModelContainer, URL) throws -> Void
    ) throws -> ModelContainer {
        try NotebookStoreUpdates.open(at: original) { url in
            try NotebookStoreUpdates.modelHashes(at: url) == expected
        } makeContainer: { url in
            try makeCurrentStore(at: url)
        } saveRecoveryAttachments: { container, destination in
            try saveRecoveryAttachments(container, destination)
        }
    }

    private func makeCurrentStore(at url: URL) throws -> ModelContainer {
        let schema = Schema(versionedSchema: NotebookFixtureV2.self)
        return try ModelContainer(
            for: schema,
            migrationPlan: NotebookFixturePlan.self,
            configurations: [ModelConfiguration(schema: schema, url: url)]
        )
    }
}

private enum NotebookFixtureV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [Note.self] }

    @Model final class Note {
        var text: String
        var pendingFileName: String

        init(text: String, pendingFileName: String) {
            self.text = text
            self.pendingFileName = pendingFileName
        }
    }
}

private enum NotebookFixtureV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] { [Note.self] }

    @Model final class Note {
        var text: String
        var pendingFileName: String
        var title: String?

        init(text: String, pendingFileName: String) {
            self.text = text
            self.pendingFileName = pendingFileName
        }
    }
}

private enum NotebookFixtureUnplanned: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 5, 0)
    static var models: [any PersistentModel.Type] { [Note.self] }

    @Model final class Note {
        var text: String
        var pendingFileName: String
        var archived: Bool

        init(text: String, pendingFileName: String, archived: Bool) {
            self.text = text
            self.pendingFileName = pendingFileName
            self.archived = archived
        }
    }
}

private enum NotebookFixturePlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [NotebookFixtureV1.self, NotebookFixtureV2.self] }
    static var stages: [MigrationStage] { [.lightweight(fromVersion: NotebookFixtureV1.self, toVersion: NotebookFixtureV2.self)] }
}
