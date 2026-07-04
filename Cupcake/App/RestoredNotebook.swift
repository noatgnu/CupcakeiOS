import CupcakeModels
import Foundation

nonisolated struct RestoredNotebookSummary: Codable, Equatable, Identifiable, Hashable {
    let id: UUID
    let label: String
    let storeFileName: String
    let restoredAt: Date
    let sourcePlatform: NotebookBackupPayload.Platform
    let sourceAppVersion: String
    let sourceBaseURL: String?
    let sourceUsername: String?
    let excludedAttachmentCount: Int
    let pausedOperationCount: Int

    var attachmentContextKey: String {
        PendingAnnotationFileStorage.contextKey(forStoreFileName: storeFileName)
    }

    static func storeFileName(for id: UUID) -> String {
        "CupcakeStore-restored-\(id.uuidString).store"
    }
}

nonisolated struct RestoredNotebookMetadata: Codable, Equatable {
    let id: UUID
    let label: String
    let storeFileName: String
    let restoredAt: Date
    let sourcePlatform: NotebookBackupPayload.Platform
    let sourceAppVersion: String
    let sourceSchemaVersion: String
    let sourceBaseURL: String?
    let sourceUsername: String?
    let excludedAttachmentIDs: [String]
    let pausedPendingOperations: [PortablePendingOperationV1]
    let recordCounts: [String: Int]

    var summary: RestoredNotebookSummary {
        RestoredNotebookSummary(
            id: id,
            label: label,
            storeFileName: storeFileName,
            restoredAt: restoredAt,
            sourcePlatform: sourcePlatform,
            sourceAppVersion: sourceAppVersion,
            sourceBaseURL: sourceBaseURL,
            sourceUsername: sourceUsername,
            excludedAttachmentCount: excludedAttachmentIDs.count,
            pausedOperationCount: pausedPendingOperations.count
        )
    }

    static func sidecarURL(forStoreURL storeURL: URL) -> URL {
        URL(fileURLWithPath: storeURL.path + ".restored-meta.json")
    }

    static func load(forStoreURL storeURL: URL) -> RestoredNotebookMetadata? {
        let url = sidecarURL(forStoreURL: storeURL)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try? decoder.decode(RestoredNotebookMetadata.self, from: data)
    }

    func save(forStoreURL storeURL: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let data = try encoder.encode(self)
        try data.write(to: Self.sidecarURL(forStoreURL: storeURL), options: .atomic)
    }
}

enum RestoredNotebookRegistry {
    private static let defaultsKey = "cupcake.restoredNotebooks"

    static func allNotebooks(defaults: UserDefaults = .standard) -> [RestoredNotebookSummary] {
        guard let data = defaults.data(forKey: defaultsKey) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return (try? decoder.decode([RestoredNotebookSummary].self, from: data)) ?? []
    }

    static func add(_ summary: RestoredNotebookSummary, defaults: UserDefaults = .standard) {
        var existing = allNotebooks(defaults: defaults).filter { $0.id != summary.id }
        existing.insert(summary, at: 0)
        persist(existing, defaults: defaults)
    }

    static func remove(id: UUID, defaults: UserDefaults = .standard) {
        let remaining = allNotebooks(defaults: defaults).filter { $0.id != id }
        persist(remaining, defaults: defaults)
    }

    static func removeNotebookFiles(
        summary: RestoredNotebookSummary,
        storeDirectory: URL,
        defaults: UserDefaults = .standard
    ) {
        remove(id: summary.id, defaults: defaults)
        let storeURL = storeDirectory.appendingPathComponent(summary.storeFileName)
        NotebookStoreUpdates.removeStoreFiles(at: storeURL)
        try? FileManager.default.removeItem(at: RestoredNotebookMetadata.sidecarURL(forStoreURL: storeURL))
        PendingAnnotationFileStorage.removeContext(summary.attachmentContextKey)
    }

    private static func persist(_ notebooks: [RestoredNotebookSummary], defaults: UserDefaults) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        if let data = try? encoder.encode(notebooks) {
            defaults.set(data, forKey: defaultsKey)
        }
    }
}
