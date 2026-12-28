import CupcakeModels
import Foundation
import SwiftData
import Testing

@testable import Cupcake

@MainActor
struct NotebookSchemaVersionTests {
    @Test("The live notebook models still match the frozen 9.0.0 schema")
    func liveModelsMatchFrozenCurrentVersion() throws {
        try withDirectory { directory in
            let live = try storeHashes(for: Schema(CupcakeNotebookSchemaV9.models), in: directory, named: "Live")
            let frozen = try storeHashes(for: Schema(CupcakeNotebookSchemaV9.frozenModels), in: directory, named: "Frozen")
            #expect(Set(live.keys) == Set(frozen.keys))
            let changed = live.keys.filter { live[$0] != frozen[$0] }.sorted()
            #expect(
                changed.isEmpty,
                "These models changed shape without a new schema version: \(changed.joined(separator: ", ")). Add CupcakeNotebookSchemaV10 with the live models, give V9 the frozen copies, and add a migration stage."
            )
        }
    }

    @Test("Each frozen schema version is distinct", arguments: [1, 2, 3, 4, 5, 6, 7, 8])
    func frozenVersionsDiffer(version: Int) throws {
        try withDirectory { directory in
            let schemas: [any VersionedSchema.Type] = CupcakeNotebookMigrationPlan.schemas
            let older = try storeHashes(for: Schema(versionedSchema: schemas[version - 1]), in: directory, named: "V\(version)")
            let newer = try storeHashes(for: Schema(versionedSchema: schemas[version]), in: directory, named: "V\(version + 1)")
            #expect(older != newer)
        }
    }

    @Test("A notebook saved by an older schema version upgrades with its data", arguments: [1, 2, 3, 4, 5, 6, 7, 8])
    func olderVersionUpgrades(version: Int) throws {
        try withDirectory { directory in
            let url = directory.appendingPathComponent("Notebook.store")
            let schemas: [any VersionedSchema.Type] = CupcakeNotebookMigrationPlan.schemas
            let oldSchema = Schema(versionedSchema: schemas[version - 1])
            let clientID = UUID()
            try autoreleasepool {
                let container = try ModelContainer(for: oldSchema, configurations: [ModelConfiguration(schema: oldSchema, url: url)])
                let context = ModelContext(container)
                let saved = CupcakeNotebookFrozenModels.CachedProtocol()
                saved.clientID = clientID
                saved.protocolTitle = "Rab10 starter culture"
                context.insert(saved)
                try context.save()
            }

            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let upgraded = try ModelContainer(
                for: schema,
                migrationPlan: CupcakeNotebookMigrationPlan.self,
                configurations: [ModelConfiguration(schema: schema, url: url)]
            )
            let protocols = try ModelContext(upgraded).fetch(FetchDescriptor<CachedProtocol>())
            #expect(protocols.map(\.clientID) == [clientID])
            #expect(protocols.map(\.protocolTitle) == ["Rab10 starter culture"])
        }
    }

    private func storeHashes(for schema: Schema, in directory: URL, named name: String) throws -> [String: Data] {
        let url = directory.appendingPathComponent("\(name).store")
        try autoreleasepool {
            _ = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
        }
        return try NotebookStoreUpdates.modelHashes(at: url)
    }

    private func withDirectory(_ run: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        try run(directory)
    }
}
