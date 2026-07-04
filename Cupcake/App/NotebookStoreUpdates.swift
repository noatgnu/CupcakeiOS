import CoreData
import Foundation
import SQLite3
import SwiftData

enum NotebookStoreUpdates {
    static func modelHashes(at store: URL) throws -> [String: Data] {
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
            ofType: NSSQLiteStoreType,
            at: store,
            options: [NSReadOnlyPersistentStoreOption: true]
        )
        guard let hashes = metadata[NSStoreModelVersionHashesKey] as? [String: Data], !hashes.isEmpty else {
            throw UpdateError.unrecognizedStore
        }
        return hashes
    }

    static func open(
        at original: URL,
        isCurrent: (URL) throws -> Bool,
        makeContainer: (URL) throws -> ModelContainer,
        saveRecoveryAttachments: (ModelContainer, URL) throws -> Void
    ) throws -> ModelContainer {
        let files = FileManager.default
        let generations = generationsDirectory(for: original)
        let selection = generations.appendingPathComponent("active")
        let source: URL
        let activeGenerationID: String?
        if files.fileExists(atPath: selection.path) {
            let name = try String(contentsOf: selection, encoding: .utf8)
            guard let generationID = UUID(uuidString: name) else { throw UpdateError.unrecognizedStore }
            activeGenerationID = generationID.uuidString
            source = generations.appendingPathComponent(generationID.uuidString)
                .appendingPathComponent(original.lastPathComponent)
            guard files.fileExists(atPath: source.path) else { throw UpdateError.unrecognizedStore }
        } else {
            activeGenerationID = nil
            source = original
        }
        if !files.fileExists(atPath: source.path) {
            guard !storeCompanions(for: source).contains(where: { files.fileExists(atPath: $0.path) }) else {
                throw UpdateError.unrecognizedStore
            }
            return try makeContainer(source)
        }
        if try isCurrent(source) {
            let opened = try makeContainer(source)
            if let activeGenerationID {
                pruneGenerations(for: original, activeGenerationID: activeGenerationID)
            } else {
                cleanupStagingDirectories(in: generations)
            }
            return opened
        }

        let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        let volume = try files.attributesOfFileSystem(forPath: source.deletingLastPathComponent().path)
        if let freeBytes = volume[.systemFreeSize] as? NSNumber, freeBytes.int64Value < Int64(size) {
            throw CocoaError(.fileWriteOutOfSpace)
        }

        try files.createDirectory(at: generations, withIntermediateDirectories: true)
        let generationID = UUID().uuidString
        let staging = generations.appendingPathComponent("staging-\(generationID)", isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: staging) }

        let stagedStore = staging.appendingPathComponent(original.lastPathComponent)
        try snapshot(source: source, destination: stagedStore)
        try autoreleasepool {
            let staged = try makeContainer(stagedStore)
            let attachments = staging.appendingPathComponent("PreviousAttachments", isDirectory: true)
            try saveRecoveryAttachments(staged, attachments)
        }
        guard try isCurrent(stagedStore) else { throw UpdateError.unrecognizedStore }

        let generation = generations.appendingPathComponent(generationID, isDirectory: true)
        try files.moveItem(at: staging, to: generation)
        let opened = try makeContainer(generation.appendingPathComponent(original.lastPathComponent))
        try Data(generationID.utf8).write(to: selection, options: .atomic)
        return opened
    }

    static func removeStoreFiles(at original: URL) {
        let files = FileManager.default
        for file in [original, generationsDirectory(for: original)] + storeCompanions(for: original) {
            try? files.removeItem(at: file)
        }
    }

    static func pruneGenerations(for original: URL, activeGenerationID: String) {
        let files = FileManager.default
        let generations = generationsDirectory(for: original)
        guard files.fileExists(atPath: generations.path) else { return }
        cleanupStagingDirectories(in: generations)

        let activeDir = generations.appendingPathComponent(activeGenerationID, isDirectory: true)
        let marker = activeDir.appendingPathComponent(".launch-verified")
        if !files.fileExists(atPath: marker.path) {
            try? Data("ok".utf8).write(to: marker, options: .atomic)
            return
        }

        guard let entries = try? files.contentsOfDirectory(
            at: generations,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey]
        ) else { return }

        let otherGenerations = entries.compactMap { entry -> (URL, Date)? in
            let name = entry.lastPathComponent
            guard name != activeGenerationID, UUID(uuidString: name) != nil else { return nil }
            let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
            guard values?.isDirectory == true else { return nil }
            return (entry, values?.contentModificationDate ?? .distantPast)
        }.sorted { $0.1 > $1.1 }

        for (obsolete, _) in otherGenerations.dropFirst(1) {
            try? files.removeItem(at: obsolete)
        }
    }

    private static func cleanupStagingDirectories(in generations: URL) {
        let files = FileManager.default
        guard let entries = try? files.contentsOfDirectory(at: generations, includingPropertiesForKeys: nil) else { return }
        for entry in entries where entry.lastPathComponent.hasPrefix("staging-") {
            try? files.removeItem(at: entry)
        }
    }

    nonisolated static func liveStoreURL(for original: URL) -> URL {
        let generations = generationsDirectory(for: original)
        let selection = generations.appendingPathComponent("active")
        guard let name = try? String(contentsOf: selection, encoding: .utf8),
              let generationID = UUID(uuidString: name.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return original
        }
        let live = generations.appendingPathComponent(generationID.uuidString)
            .appendingPathComponent(original.lastPathComponent)
        return FileManager.default.fileExists(atPath: live.path) ? live : original
    }

    nonisolated static func generationsDirectory(for original: URL) -> URL {
        original.appendingPathExtension("generations")
    }

    nonisolated static func storeCompanions(for store: URL) -> [URL] {
        ["-wal", "-shm", "-journal"].map { URL(fileURLWithPath: store.path + $0) }
    }

    nonisolated static func snapshot(source: URL, destination: URL) throws {
        var sourceDB: OpaquePointer?
        defer { sqlite3_close(sourceDB) }
        var status = sqlite3_open_v2(source.path, &sourceDB, SQLITE_OPEN_READONLY, nil)
        guard status == SQLITE_OK else { throw UpdateError.sqlite(status) }
        sqlite3_busy_timeout(sourceDB, 5_000)

        var destinationDB: OpaquePointer?
        defer { sqlite3_close(destinationDB) }
        status = sqlite3_open_v2(destination.path, &destinationDB, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard status == SQLITE_OK else { throw UpdateError.sqlite(status) }
        sqlite3_busy_timeout(destinationDB, 5_000)

        guard let backup = sqlite3_backup_init(destinationDB, "main", sourceDB, "main") else {
            throw UpdateError.sqlite(sqlite3_errcode(destinationDB))
        }
        var attempts = 0
        repeat {
            status = sqlite3_backup_step(backup, -1)
            if status == SQLITE_BUSY || status == SQLITE_LOCKED {
                attempts += 1
                if attempts > 100 {
                    break
                }
                sqlite3_sleep(25)
            }
        } while status == SQLITE_BUSY || status == SQLITE_LOCKED
        let finish = sqlite3_backup_finish(backup)
        guard status == SQLITE_DONE else { throw UpdateError.sqlite(status) }
        guard finish == SQLITE_OK else { throw UpdateError.sqlite(finish) }
        status = sqlite3_exec(destinationDB, "PRAGMA journal_mode=DELETE", nil, nil, nil)
        guard status == SQLITE_OK else { throw UpdateError.sqlite(status) }
    }

    enum UpdateError: Error {
        case unrecognizedStore
        case sqlite(Int32)
    }
}
