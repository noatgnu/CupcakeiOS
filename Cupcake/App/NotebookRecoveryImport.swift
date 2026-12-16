import Compression
import CupcakeModels
import Foundation
import SwiftData

@MainActor
enum NotebookRecoveryImport {
    enum Failure: Error, Equatable {
        case invalidArchive
        case unsupportedArchive
        case unreadableStore
        case sizeLimitExceeded
    }

    private struct Manifest: Decodable {
        let formatVersion: Int
        let activeStoreDirectory: String?
        let stores: [StoreEntry]
    }

    private struct StoreEntry: Decodable {
        let directory: String
        let databaseName: String
        let missingPendingAttachments: [String]?
    }

    static func recover(
        from zipURL: URL,
        into storeDirectory: URL,
        label: String? = nil,
        maximumExtractedBytes: UInt64 = 2 * 1024 * 1024 * 1024
    ) throws -> NotebookBackupRestore.Result {
        let files = FileManager.default
        let stagingRoot = files.temporaryDirectory.appendingPathComponent(
            "cupcake-recovery-import-\(UUID().uuidString)",
            isDirectory: true
        )
        try files.createDirectory(
            at: stagingRoot,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? files.removeItem(at: stagingRoot) }

        let extractedDir = stagingRoot.appendingPathComponent("extracted", isDirectory: true)
        try files.createDirectory(at: extractedDir, withIntermediateDirectories: false)
        try extractZip(from: zipURL, into: extractedDir, maximumExtractedBytes: maximumExtractedBytes)

        let (rootDir, manifest) = try locateManifest(in: extractedDir)
        guard manifest.formatVersion == 1, !manifest.stores.isEmpty else {
            throw Failure.unsupportedArchive
        }
        let chosenStore = manifest.activeStoreDirectory.flatMap { active in
            manifest.stores.first(where: { $0.directory == active })
        } ?? manifest.stores.last!

        let sourceDir = rootDir.appendingPathComponent(chosenStore.directory, isDirectory: true)
        let sourceDatabase = sourceDir.appendingPathComponent(chosenStore.databaseName)
        guard files.fileExists(atPath: sourceDatabase.path) else {
            throw Failure.invalidArchive
        }

        let notebookID = UUID()
        let storeFileName = RestoredNotebookSummary.storeFileName(for: notebookID)
        let contextKey = PendingAnnotationFileStorage.contextKey(forStoreFileName: storeFileName)
        let finalStoreURL = storeDirectory.appendingPathComponent(storeFileName)
        var published = false
        defer {
            if !published {
                PendingAnnotationFileStorage.removeContext(contextKey)
                NotebookStoreUpdates.removeStoreFiles(at: finalStoreURL)
                try? files.removeItem(at: RestoredNotebookMetadata.sidecarURL(forStoreURL: finalStoreURL))
            }
        }

        let stagedStoreURL = stagingRoot.appendingPathComponent("StagedRecovery.store")
        do {
            try NotebookStoreUpdates.snapshot(source: sourceDatabase, destination: stagedStoreURL)
        } catch {
            throw Failure.unreadableStore
        }

        var pausedOperations: [PortablePendingOperationV1] = []
        var sourceBaseURL: String?
        var sourceUsername: String?
        var recordCounts: [String: Int] = [:]

        try autoreleasepool {
            let schema = Schema(versionedSchema: CupcakeNotebookCurrentSchema.self)
            let container: ModelContainer
            do {
                container = try ModelContainer(
                    for: schema,
                    configurations: [ModelConfiguration(schema: schema, url: stagedStoreURL)]
                )
            } catch {
                throw Failure.unreadableStore
            }
            let context = ModelContext(container)

            if let meta = try context.fetch(FetchDescriptor<InstanceMetadata>()).first {
                sourceBaseURL = meta.baseURLString
                sourceUsername = meta.username
                meta.isForceOffline = true
            }

            let outboxEntries = try context.fetch(FetchDescriptor<OutboxEntry>())
            for entry in outboxEntries {
                if let portable = try? PortablePendingOperationV1(exporting: entry) {
                    pausedOperations.append(portable)
                }
                context.delete(entry)
            }

            let sessionCount = try context.fetchCount(FetchDescriptor<CachedSession>())
            let protocolCount = try context.fetchCount(FetchDescriptor<CachedProtocol>())
            let stepAnnCount = try context.fetchCount(FetchDescriptor<CachedStepAnnotation>())
            let sessionAnnCount = try context.fetchCount(FetchDescriptor<CachedSessionAnnotation>())
            if sessionCount > 0 { recordCounts["sessions"] = sessionCount }
            if protocolCount > 0 { recordCounts["protocols"] = protocolCount }
            if stepAnnCount + sessionAnnCount > 0 { recordCounts["annotations"] = stepAnnCount + sessionAnnCount }
            if !pausedOperations.isEmpty { recordCounts["pending_operations"] = pausedOperations.count }

            try context.save()
        }

        try copyAttachments(from: sourceDir.appendingPathComponent("PendingAnnotationFiles"), contextKey: contextKey)
        try copyAttachments(from: sourceDir.appendingPathComponent("PreviousAttachments"), contextKey: contextKey)

        try files.createDirectory(at: storeDirectory, withIntermediateDirectories: true)
        try NotebookStoreUpdates.snapshot(source: stagedStoreURL, destination: finalStoreURL)

        let host = sourceBaseURL.flatMap(URL.init(string:))?.host
        let defaultLabel = host.map { "Recovered \($0)" } ?? "Recovered Notebook"
        let trimmedLabel = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        let restoredAtMs = Int64((Date().timeIntervalSince1970 * 1_000.0).rounded())
        let appVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"

        let metadata = RestoredNotebookMetadata(
            id: notebookID,
            label: (trimmedLabel?.isEmpty == false) ? trimmedLabel! : defaultLabel,
            storeFileName: storeFileName,
            restoredAt: Date(timeIntervalSince1970: Double(restoredAtMs) / 1_000.0),
            sourcePlatform: .apple,
            sourceAppVersion: appVersion,
            sourceSchemaVersion: CupcakeNotebookCurrentSchema.versionIdentifier.description,
            sourceBaseURL: sourceBaseURL,
            sourceUsername: sourceUsername,
            excludedAttachmentIDs: [],
            pausedPendingOperations: pausedOperations,
            recordCounts: recordCounts
        )
        try metadata.save(forStoreURL: finalStoreURL)
        published = true
        return NotebookBackupRestore.Result(storeURL: finalStoreURL, metadata: metadata)
    }

    private static func locateManifest(in extractedDir: URL) throws -> (URL, Manifest) {
        let files = FileManager.default
        let directManifest = extractedDir.appendingPathComponent("manifest.json")
        if files.fileExists(atPath: directManifest.path) {
            let data = try Data(contentsOf: directManifest)
            guard let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else {
                throw Failure.invalidArchive
            }
            return (extractedDir, manifest)
        }
        let children = try files.contentsOfDirectory(at: extractedDir, includingPropertiesForKeys: [.isDirectoryKey])
        for child in children {
            let nested = child.appendingPathComponent("manifest.json")
            if files.fileExists(atPath: nested.path) {
                let data = try Data(contentsOf: nested)
                guard let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else {
                    throw Failure.invalidArchive
                }
                return (child, manifest)
            }
        }
        throw Failure.invalidArchive
    }

    private static func copyAttachments(from sourceDir: URL, contextKey: String) throws {
        let files = FileManager.default
        guard files.fileExists(atPath: sourceDir.path) else { return }
        let entries = try files.contentsOfDirectory(at: sourceDir, includingPropertiesForKeys: [.isRegularFileKey])
        let targetDir = PendingAnnotationFileStorage.directory(forContextKey: contextKey)
        for entry in entries {
            let values = try entry.resourceValues(forKeys: [.isRegularFileKey])
            guard values.isRegularFile == true else { continue }
            try files.createDirectory(at: targetDir, withIntermediateDirectories: true)
            let dest = targetDir.appendingPathComponent(entry.lastPathComponent)
            if !files.fileExists(atPath: dest.path) {
                try files.copyItem(at: entry, to: dest)
            }
        }
    }

    private static func extractZip(from zipURL: URL, into destination: URL, maximumExtractedBytes: UInt64) throws {
        let data = try Data(contentsOf: zipURL)
        guard data.count >= 22 else { throw Failure.invalidArchive }

        var eocdOffset: Int?
        let minOffset = max(0, data.count - 65_557)
        for index in stride(from: data.count - 22, through: minOffset, by: -1) {
            if readUInt32(data, at: index) == 0x06054b50 {
                eocdOffset = index
                break
            }
        }
        guard let eocd = eocdOffset else { throw Failure.invalidArchive }

        let totalEntries = Int(readUInt16(data, at: eocd + 10))
        let centralDirSize = Int(readUInt32(data, at: eocd + 12))
        let centralDirOffset = Int(readUInt32(data, at: eocd + 16))
        guard totalEntries <= 8_192,
              centralDirOffset >= 0,
              centralDirOffset + centralDirSize <= data.count else {
            throw Failure.invalidArchive
        }

        let files = FileManager.default
        let canonicalDest = destination.standardizedFileURL.path
        var cursor = centralDirOffset
        var remainingBytes = maximumExtractedBytes

        for _ in 0..<totalEntries {
            guard cursor + 46 <= centralDirOffset + centralDirSize,
                  readUInt32(data, at: cursor) == 0x02014b50 else {
                throw Failure.invalidArchive
            }
            let compressionMethod = readUInt16(data, at: cursor + 10)
            let compressedSize = Int(readUInt32(data, at: cursor + 20))
            let uncompressedSize = Int(readUInt32(data, at: cursor + 24))
            let nameLength = Int(readUInt16(data, at: cursor + 28))
            let extraLength = Int(readUInt16(data, at: cursor + 30))
            let commentLength = Int(readUInt16(data, at: cursor + 32))
            let externalAttrs = readUInt32(data, at: cursor + 38)
            let localHeaderOffset = Int(readUInt32(data, at: cursor + 42))

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLength
            guard nameEnd <= centralDirOffset + centralDirSize,
                  let name = String(data: data[nameStart..<nameEnd], encoding: .utf8) else {
                throw Failure.invalidArchive
            }
            cursor = nameEnd + extraLength + commentLength

            let unixMode = (externalAttrs >> 16) & 0o170000
            if unixMode == 0o120000 {
                throw Failure.invalidArchive
            }

            if name.hasPrefix("__MACOSX/") || name.hasSuffix("/.DS_Store") || name == ".DS_Store" {
                continue
            }
            guard !name.isEmpty,
                  !name.hasPrefix("/"),
                  !name.contains("\\"),
                  !name.split(separator: "/").contains("..") else {
                throw Failure.invalidArchive
            }

            let targetURL = destination.appendingPathComponent(name).standardizedFileURL
            guard targetURL.path == canonicalDest || targetURL.path.hasPrefix(canonicalDest + "/") else {
                throw Failure.invalidArchive
            }

            if name.hasSuffix("/") {
                try files.createDirectory(at: targetURL, withIntermediateDirectories: true)
                continue
            }

            guard UInt64(uncompressedSize) <= remainingBytes else {
                throw Failure.sizeLimitExceeded
            }
            remainingBytes -= UInt64(uncompressedSize)

            guard localHeaderOffset + 30 <= data.count,
                  readUInt32(data, at: localHeaderOffset) == 0x04034b50 else {
                throw Failure.invalidArchive
            }
            let localNameLen = Int(readUInt16(data, at: localHeaderOffset + 26))
            let localExtraLen = Int(readUInt16(data, at: localHeaderOffset + 28))
            let payloadStart = localHeaderOffset + 30 + localNameLen + localExtraLen
            let payloadEnd = payloadStart + compressedSize
            guard payloadEnd <= data.count else { throw Failure.invalidArchive }

            let payload = data[payloadStart..<payloadEnd]
            let decoded: Data
            switch compressionMethod {
            case 0:
                guard payload.count == uncompressedSize else { throw Failure.invalidArchive }
                decoded = Data(payload)
            case 8:
                decoded = try inflateRawDeflate(Data(payload), expectedSize: uncompressedSize)
            default:
                throw Failure.unsupportedArchive
            }

            try files.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try decoded.write(to: targetURL, options: .atomic)
        }
    }

    private static func inflateRawDeflate(_ compressed: Data, expectedSize: Int) throws -> Data {
        if expectedSize == 0 {
            return Data()
        }
        var output = Data(count: expectedSize)
        let written = output.withUnsafeMutableBytes { dstPtr -> Int in
            compressed.withUnsafeBytes { srcPtr -> Int in
                guard let dstBase = dstPtr.bindMemory(to: UInt8.self).baseAddress,
                      let srcBase = srcPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(
                    dstBase,
                    expectedSize,
                    srcBase,
                    compressed.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard written == expectedSize else { throw Failure.invalidArchive }
        return output
    }

    private static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
