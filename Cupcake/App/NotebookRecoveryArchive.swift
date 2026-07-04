import CoreTransferable
import CupcakeModels
import Foundation
import SQLite3
import UniformTypeIdentifiers

nonisolated struct NotebookRecoveryArchive: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .zip) { archive in
            SentTransferredFile(archive.url)
        }
    }

    static func prepare(for original: URL) throws -> Self {
        let files = FileManager.default
        let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        do {
            let contents = directory.appendingPathComponent("Cupcake Notebook Recovery", isDirectory: true)
            try collect(from: original, into: contents)
            defer { try? files.removeItem(at: contents) }
            let archive = directory.appendingPathComponent("Cupcake Notebook Recovery.zip")
            var coordinationError: NSError?
            var copyResult: Result<Void, Error>?
            NSFileCoordinator().coordinate(readingItemAt: contents, options: .forUploading, error: &coordinationError) { snapshot in
                copyResult = Result { try files.copyItem(at: snapshot, to: archive) }
            }
            if let coordinationError { throw coordinationError }
            guard let copyResult else { throw CocoaError(.fileWriteUnknown) }
            try copyResult.get()
            return Self(url: archive)
        } catch {
            try? files.removeItem(at: directory)
            throw error
        }
    }

    func discard() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    static func collect(from original: URL, into contents: URL) throws {
        let files = FileManager.default
        let generations = NotebookStoreUpdates.generationsDirectory(for: original)
        let pointer = generations.appendingPathComponent("active")
        let selectedPath: String?
        if files.fileExists(atPath: pointer.path) {
            let value = try? String(contentsOf: pointer, encoding: .utf8)
            selectedPath = value.flatMap(UUID.init(uuidString:)).map { "Generations/\($0.uuidString)" }
        } else {
            selectedPath = "Original"
        }

        var stores = [(source: original, path: "Original")]
        if files.fileExists(atPath: generations.path) {
            let entries = try files.contentsOfDirectory(at: generations, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                guard let id = UUID(uuidString: entry.lastPathComponent) else { continue }
                let values = try entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values.isDirectory == true, values.isSymbolicLink != true else { continue }
                stores.append((entry.appendingPathComponent(original.lastPathComponent), "Generations/\(id.uuidString)"))
            }
        }

        var entries: [StoreEntry] = []
        for (source, path) in stores {
            let companions = NotebookStoreUpdates.storeCompanions(for: source)
            let recoverableFiles = try ([source] + companions).filter { try isRegularFile($0) }
            guard !recoverableFiles.isEmpty else { continue }

            let destination = contents.appendingPathComponent(path, isDirectory: true)
            try files.createDirectory(at: destination, withIntermediateDirectories: true)
            let database = destination.appendingPathComponent(source.lastPathComponent)
            let isSnapshot = recoverableFiles.contains(source) ? try snapshot(source, to: database) : false
            if !isSnapshot {
                for file in recoverableFiles {
                    try files.copyItem(at: file, to: destination.appendingPathComponent(file.lastPathComponent))
                }
            }

            let pending = isSnapshot ? pendingNames(in: database) : (names: [], identifiedAll: false)
            let contextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: original.lastPathComponent)
            let missing = try PendingAnnotationFileStorage.copyForRecovery(
                fileNames: pending.names,
                to: destination.appendingPathComponent("PendingAnnotationFiles"),
                contextKey: contextKey,
                allowMissing: true
            )
            if path != "Original" {
                let archived = source.deletingLastPathComponent().appendingPathComponent("PreviousAttachments", isDirectory: true)
                if files.fileExists(atPath: archived.path) {
                    try copyRetainedAttachments(from: archived, to: destination.appendingPathComponent("PreviousAttachments", isDirectory: true))
                }
            }
            entries.append(StoreEntry(
                directory: path,
                databaseName: source.lastPathComponent,
                storage: isSnapshot ? "sqliteSnapshot" : "originalFiles",
                pendingAttachmentsIdentified: pending.identifiedAll,
                missingPendingAttachments: missing.sorted()
            ))
        }

        guard !entries.isEmpty else { throw CocoaError(.fileNoSuchFile) }
        let selected = selectedPath.flatMap { path in entries.contains(where: { $0.directory == path }) ? path : nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(Manifest(formatVersion: 1, activeStoreDirectory: selected, stores: entries))
            .write(to: contents.appendingPathComponent("manifest.json"))
    }

    private static func snapshot(_ source: URL, to destination: URL) throws -> Bool {
        do {
            try NotebookStoreUpdates.snapshot(source: source, destination: destination)
            return true
        } catch NotebookStoreUpdates.UpdateError.sqlite(let status)
            where [SQLITE_CORRUPT, SQLITE_NOTADB, SQLITE_CANTOPEN].contains(status & 0xff) {
            let files = FileManager.default
            for file in [destination] + NotebookStoreUpdates.storeCompanions(for: destination)
                where files.fileExists(atPath: file.path) {
                try files.removeItem(at: file)
            }
            return false
        }
    }

    private static func pendingNames(in database: URL) -> (names: Set<String>, identifiedAll: Bool) {
        guard let connection = try? ReadOnlyDatabase(database) else { return ([], false) }
        var foundTables = 0
        var names: Set<String> = []
        for table in ["ZCACHEDSESSIONANNOTATION", "ZCACHEDSTEPANNOTATION"] {
            guard (try? connection.hasPendingColumn(in: table)) == true,
                  let values = try? connection.pendingNames(in: table) else { continue }
            foundTables += 1
            names.formUnion(values)
        }
        return (names, foundTables == 2)
    }

    private static func copyRetainedAttachments(from source: URL, to destination: URL) throws {
        let files = FileManager.default
        let values = try source.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true else { return }
        let attachments = try files.contentsOfDirectory(at: source, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        for file in attachments where try isRegularFile(file) {
            try files.createDirectory(at: destination, withIntermediateDirectories: true)
            try files.copyItem(at: file, to: destination.appendingPathComponent(file.lastPathComponent))
        }
    }

    private static func isRegularFile(_ url: URL) throws -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        return values.isRegularFile == true && values.isSymbolicLink != true
    }

    private struct StoreEntry: Encodable {
        let directory: String
        let databaseName: String
        let storage: String
        let pendingAttachmentsIdentified: Bool
        let missingPendingAttachments: [String]
    }

    private struct Manifest: Encodable {
        let formatVersion: Int
        let activeStoreDirectory: String?
        let stores: [StoreEntry]
    }

    private final class ReadOnlyDatabase {
        private let database: OpaquePointer?

        init(_ url: URL) throws {
            var connection: OpaquePointer?
            let status = sqlite3_open_v2(url.path, &connection, SQLITE_OPEN_READONLY, nil)
            guard status == SQLITE_OK else {
                sqlite3_close(connection)
                throw NotebookStoreUpdates.UpdateError.sqlite(status)
            }
            database = connection
        }

        deinit { sqlite3_close(database) }

        func hasPendingColumn(in table: String) throws -> Bool {
            try query("PRAGMA table_info(\(table))", column: 1).contains("ZPENDINGFILENAME")
        }

        func pendingNames(in table: String) throws -> Set<String> {
            try query("SELECT DISTINCT ZPENDINGFILENAME FROM \(table) WHERE ZPENDINGFILENAME IS NOT NULL", column: 0)
        }

        private func query(_ sql: String, column: Int32) throws -> Set<String> {
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            var status = sqlite3_prepare_v2(database, sql, -1, &statement, nil)
            guard status == SQLITE_OK else { throw NotebookStoreUpdates.UpdateError.sqlite(status) }
            var rows: Set<String> = []
            status = sqlite3_step(statement)
            while status == SQLITE_ROW {
                if let text = sqlite3_column_text(statement, column) {
                    rows.insert(String(cString: text))
                }
                status = sqlite3_step(statement)
            }
            guard status == SQLITE_DONE else { throw NotebookStoreUpdates.UpdateError.sqlite(status) }
            return rows
        }
    }
}
