import CryptoKit
import CupcakeModels
import Foundation
import SwiftData

@MainActor
enum TutorialNotebook {
    enum Failure: Error, LocalizedError, Equatable {
        case missingSeed
        case invalidSeedDigest
        case newerSeedInstalled

        var errorDescription: String? {
            switch self {
            case .missingSeed:
                "The bundled tutorial notebook seed could not be found."
            case .invalidSeedDigest:
                "The bundled tutorial notebook could not be verified."
            case .newerSeedInstalled:
                "Open this tutorial notebook with a newer version of Cupcake."
            }
        }
    }

    static let storeFileName = "CupcakeStore-tutorial.store"
    static let seedPassphrase = "cupcake-tutorial-seed-v1"
    static let seedResourceName = "tutorial-seed-v1"
    static let seedResourceExtension = "cupcakebackup"
    static let progressDefaultsKey = "cupcake.tutorial.progress"

    static var attachmentContextKey: String {
        PendingAnnotationFileStorage.contextKey(forStoreFileName: storeFileName)
    }

    static func storeURL(in storeDirectory: URL = CupcakeApp.applicationSupportDirectory) -> URL {
        storeDirectory.appendingPathComponent(storeFileName)
    }

    static func bundledSeedURL(in bundle: Bundle = .main) -> URL? {
        bundle.url(forResource: seedResourceName, withExtension: seedResourceExtension, subdirectory: "Resources/Tutorial")
            ?? bundle.url(forResource: seedResourceName, withExtension: seedResourceExtension, subdirectory: "Tutorial")
            ?? bundle.url(forResource: seedResourceName, withExtension: seedResourceExtension)
    }

    static func verifiedBundledSeedURL(in bundle: Bundle) throws -> URL {
        guard let url = bundledSeedURL(in: bundle) else { throw Failure.missingSeed }
        let index = try TutorialCatalog.loadIndex(in: bundle)
        let digest = SHA256.hash(data: try Data(contentsOf: url))
            .map { String(format: "%02x", $0) }.joined()
        guard index.seedSHA256 == digest else { throw Failure.invalidSeedDigest }
        return url
    }

    private struct Selection: Codable {
        let generation: UUID
        let seedVersion: Int

        var fileName: String { "CupcakeStore-tutorial-\(generation.uuidString).store" }
    }

    private static let selectionKey = "cupcake.tutorial.selection"

    private static func selection(defaults: UserDefaults) -> Selection? {
        defaults.data(forKey: selectionKey).flatMap { try? JSONDecoder().decode(Selection.self, from: $0) }
    }

    static func selectedStoreFileName(defaults: UserDefaults) -> String {
        selection(defaults: defaults)?.fileName ?? storeFileName
    }

    static func clearProgress(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: progressDefaultsKey)
    }

    static func prepare(
        seedURL: URL?,
        storeDirectory: URL,
        bundle: Bundle,
        defaults: UserDefaults,
        forceReset: Bool = false,
        seedVersion: Int? = nil
    ) throws -> (container: ModelContainer, rebuilt: Bool) {
        let resolvedSeedURL = try seedURL ?? verifiedBundledSeedURL(in: bundle)
        let bundledVersion = try seedVersion ?? TutorialCatalog.loadIndex(in: bundle).seedVersion
        let selected = selection(defaults: defaults)
        let currentName = selected?.fileName ?? storeFileName
        let currentURL = storeDirectory.appendingPathComponent(currentName)
        let currentExists = FileManager.default.fileExists(
            atPath: NotebookStoreUpdates.liveStoreURL(for: currentURL).path
        )
        let installedVersion = selected?.seedVersion ?? 1
        if installedVersion > bundledVersion { throw Failure.newerSeedInstalled }
        if !forceReset && currentExists && installedVersion == bundledVersion {
            let container = try CupcakeApp.makeCupcakeStore(storeFileName: currentName, inMemoryOnly: false, storeDirectory: storeDirectory)
            pruneUnselectedGenerations(storeDirectory: storeDirectory, defaults: defaults)
            return (container, false)
        }

        let next = Selection(generation: UUID(), seedVersion: bundledVersion)
        let marker = try JSONEncoder().encode(next)
        let container = try restore(seedURL: resolvedSeedURL, storeDirectory: storeDirectory, fileName: next.fileName)
        defaults.set(marker, forKey: selectionKey)
        if !forceReset {
            pruneUnselectedGenerations(storeDirectory: storeDirectory, defaults: defaults)
        }
        return (container, true)
    }

    static func pruneUnselectedGenerations(storeDirectory: URL, defaults: UserDefaults) {
        let keep = selectedStoreFileName(defaults: defaults)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: storeDirectory.path)) ?? []
        for name in names where name != keep && isTutorialStoreFileName(name) {
            NotebookStoreUpdates.removeStoreFiles(at: storeDirectory.appendingPathComponent(name))
            PendingAnnotationFileStorage.removeContext(PendingAnnotationFileStorage.contextKey(forStoreFileName: name))
        }
    }

    private static func isTutorialStoreFileName(_ name: String) -> Bool {
        if name == storeFileName { return true }
        let prefix = "CupcakeStore-tutorial-"
        guard name.hasPrefix(prefix), name.hasSuffix(".store") else { return false }
        return UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(".store".count))) != nil
    }

    static func removeSelectedForUITesting(defaults: UserDefaults = .standard) {
        let fileName = selectedStoreFileName(defaults: defaults)
        NotebookStoreUpdates.removeStoreFiles(at: CupcakeApp.applicationSupportDirectory.appendingPathComponent(fileName))
        PendingAnnotationFileStorage.removeContext(PendingAnnotationFileStorage.contextKey(forStoreFileName: fileName))
        defaults.removeObject(forKey: selectionKey)
    }

    private static func restore(seedURL: URL, storeDirectory: URL, fileName: String) throws -> ModelContainer {
        let files = FileManager.default
        try files.createDirectory(at: storeDirectory, withIntermediateDirectories: true)

        let stagingDir = files.temporaryDirectory
            .appendingPathComponent("cupcake-tutorial-stage-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: stagingDir) }

        let restored = try NotebookBackupRestore.restore(
            from: seedURL,
            passphrase: seedPassphrase,
            into: stagingDir,
            label: "Tutorial Notebook"
        )
        let stagedContextKey = restored.metadata.summary.attachmentContextKey
        defer { PendingAnnotationFileStorage.removeContext(stagedContextKey) }

        let targetStoreURL = storeDirectory.appendingPathComponent(fileName)
        let targetContextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: fileName)
        var validated = false
        defer {
            if !validated {
                NotebookStoreUpdates.removeStoreFiles(at: targetStoreURL)
                PendingAnnotationFileStorage.removeContext(targetContextKey)
            }
        }

        try files.moveItem(at: restored.storeURL, to: targetStoreURL)
        for suffix in ["-wal", "-shm", "-journal"] {
            let stagedCompanion = URL(fileURLWithPath: restored.storeURL.path + suffix)
            if files.fileExists(atPath: stagedCompanion.path) {
                let targetCompanion = URL(fileURLWithPath: targetStoreURL.path + suffix)
                try files.moveItem(at: stagedCompanion, to: targetCompanion)
            }
        }

        let stagedAttachmentsDir = PendingAnnotationFileStorage.directory(forContextKey: stagedContextKey)
        if files.fileExists(atPath: stagedAttachmentsDir.path) {
            let targetAttachmentsDir = PendingAnnotationFileStorage.directory(forContextKey: targetContextKey)
            try files.createDirectory(at: targetAttachmentsDir.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.moveItem(at: stagedAttachmentsDir, to: targetAttachmentsDir)
        }

        let container = try CupcakeApp.makeCupcakeStore(storeFileName: fileName, inMemoryOnly: false, storeDirectory: storeDirectory)
        validated = true
        return container
    }
}
