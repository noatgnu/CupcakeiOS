import CryptoKit
import Foundation

nonisolated enum NotebookBackupPayload {
    private static let recordSchemaVersion = 1
    private static let magic = Data("CUPPAY01".utf8)
    private static let bufferSize = 1_048_576
    private static let maxManifestBytes = 1_048_576
    private static let maxEntries = 8_192
    private static let maxPayloadBytes: UInt64 = 64 * 1024 * 1024 * 1024

    enum Failure: Error, Equatable {
        case invalidManifest
        case unsupportedRecordSchema(Int)
        case sizeLimitExceeded
        case invalidContents
    }

    enum Platform: String, Codable {
        case apple, android
    }

    enum EntryKind: String, Codable {
        case records, attachment
    }

    struct Metadata: Codable, Equatable {
        let platform: Platform
        let appVersion: String
        let schemaVersion: String
        let excludedAttachments: [String]
    }

    struct Source {
        let kind: EntryKind
        let identifier: String
        let file: URL
    }

    struct Entry: Codable, Equatable {
        let kind: EntryKind
        let identifier: String
        let byteCount: UInt64
        let sha256: String

        var path: String {
            switch kind {
            case .records: "records/\(identifier).ndjson"
            case .attachment: "attachments/\(identifier).bin"
            }
        }
    }

    struct Manifest: Codable, Equatable {
        let version: Int
        let recordSchemaVersion: Int
        let metadata: Metadata
        let entries: [Entry]
    }

    static func write(metadata: Metadata, sources: [Source], to destination: URL) throws {
        guard sources.count <= maxEntries else { throw Failure.sizeLimitExceeded }
        var remaining = maxPayloadBytes
        let entries = try sources.map { source in
            let attributes = try source.file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard attributes.isRegularFile == true, attributes.isSymbolicLink != true, let count = attributes.fileSize else {
                throw Failure.invalidContents
            }
            guard UInt64(count) <= remaining else { throw Failure.sizeLimitExceeded }
            remaining -= UInt64(count)
            let file = try FileHandle(forReadingFrom: source.file)
            defer { try? file.close() }
            let hash = try transfer(input: file, output: nil, count: UInt64(count))
            guard try file.read(upToCount: 1)?.isEmpty != false else { throw Failure.invalidContents }
            return Entry(kind: source.kind, identifier: source.identifier, byteCount: UInt64(count), sha256: hash)
        }
        let manifest = Manifest(version: 1, recordSchemaVersion: recordSchemaVersion, metadata: metadata, entries: entries)
        try validate(manifest, maximumEntryBytes: maxPayloadBytes)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let json = try encoder.encode(manifest)
        guard json.count <= maxManifestBytes, UInt64(magic.count + 4 + json.count) <= remaining else {
            throw Failure.sizeLimitExceeded
        }

        let files = FileManager.default
        let staging = temporarySibling(of: destination)
        try createPrivateFile(at: staging)
        defer { try? files.removeItem(at: staging) }
        let output = try FileHandle(forWritingTo: staging)
        defer { try? output.close() }
        try output.write(contentsOf: magic + lengthBytes(UInt32(json.count)) + json)
        for (source, entry) in zip(sources, entries) {
            let input = try FileHandle(forReadingFrom: source.file)
            defer { try? input.close() }
            let hash = try transfer(input: input, output: output, count: entry.byteCount)
            guard hash == entry.sha256, try input.read(upToCount: 1)?.isEmpty != false else {
                throw Failure.invalidContents
            }
        }
        try Task.checkCancellation()
        try output.synchronize()
        try output.close()
        try files.moveItem(at: staging, to: destination)
    }

    @discardableResult
    static func extract(from source: URL, into destination: URL, maximumExtractedBytes: UInt64) throws -> Manifest {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        guard try readExactly(input, count: magic.count) == magic else { throw Failure.invalidManifest }
        let length = try readExactly(input, count: 4).reduce(0) { ($0 << 8) | Int($1) }
        guard (1...maxManifestBytes).contains(length) else { throw Failure.sizeLimitExceeded }
        let json = try readExactly(input, count: length)
        guard String(data: json, encoding: .utf8) != nil else { throw Failure.invalidManifest }
        let manifest: Manifest
        do {
            manifest = try JSONDecoder().decode(Manifest.self, from: json)
        } catch {
            throw Failure.invalidManifest
        }
        let maximumBodyBytes = maxPayloadBytes - UInt64(magic.count + 4 + length)
        try validate(manifest, maximumEntryBytes: min(maximumExtractedBytes, maximumBodyBytes))

        let files = FileManager.default
        let staging = temporarySibling(of: destination)
        try files.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: staging) }
        for entry in manifest.entries {
            let file = staging.appendingPathComponent(entry.path)
            try files.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            try createPrivateFile(at: file)
            let output = try FileHandle(forWritingTo: file)
            defer { try? output.close() }
            let hash = try transfer(input: input, output: output, count: entry.byteCount)
            guard hash == entry.sha256 else { throw Failure.invalidContents }
            try output.close()
        }
        guard try input.read(upToCount: 1)?.isEmpty != false else { throw Failure.invalidContents }
        try Task.checkCancellation()
        try files.moveItem(at: staging, to: destination)
        return manifest
    }

    private static func validate(_ manifest: Manifest, maximumEntryBytes: UInt64) throws {
        let metadata = manifest.metadata
        guard manifest.version == 1,
              (1...128).contains(metadata.appVersion.utf8.count),
              (1...128).contains(metadata.schemaVersion.utf8.count) else { throw Failure.invalidManifest }
        guard manifest.recordSchemaVersion > 0 else { throw Failure.invalidManifest }
        guard manifest.recordSchemaVersion == recordSchemaVersion else {
            throw Failure.unsupportedRecordSchema(manifest.recordSchemaVersion)
        }
        guard manifest.entries.count + metadata.excludedAttachments.count <= maxEntries else {
            throw Failure.sizeLimitExceeded
        }
        let excluded = Set(metadata.excludedAttachments)
        guard excluded.count == metadata.excludedAttachments.count, excluded.allSatisfy(isAttachmentID) else {
            throw Failure.invalidManifest
        }

        var remaining = min(maximumEntryBytes, maxPayloadBytes)
        var paths: Set<String> = []
        for entry in manifest.entries {
            guard entry.sha256.utf8.count == 64, entry.sha256.utf8.allSatisfy(isHex) else { throw Failure.invalidManifest }
            switch entry.kind {
            case .records:
                guard (1...64).contains(entry.identifier.utf8.count),
                      entry.identifier.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 95 })
                else { throw Failure.invalidManifest }
            case .attachment:
                guard isAttachmentID(entry.identifier), !excluded.contains(entry.identifier) else { throw Failure.invalidManifest }
            }
            guard paths.insert(entry.path).inserted else { throw Failure.invalidManifest }
            guard entry.byteCount <= remaining else { throw Failure.sizeLimitExceeded }
            remaining -= entry.byteCount
        }
    }

    private static func isAttachmentID(_ value: String) -> Bool {
        UUID(uuidString: value)?.uuidString.lowercased() == value
    }

    private static func isHex(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (97...102).contains(byte)
    }

    private static func transfer(input: FileHandle, output: FileHandle?, count: UInt64) throws -> String {
        guard count <= maxPayloadBytes else { throw Failure.sizeLimitExceeded }
        var remaining = count
        var hash = SHA256()
        while remaining > 0 {
            try Task.checkCancellation()
            let bytes = try readExactly(input, count: Int(min(remaining, UInt64(bufferSize))))
            hash.update(data: bytes)
            try output?.write(contentsOf: bytes)
            remaining -= UInt64(bytes.count)
        }
        return hash.finalize().map { String(format: "%02x", Int($0)) }.joined()
    }

    private static func readExactly(_ file: FileHandle, count: Int) throws -> Data {
        var bytes = Data()
        while bytes.count < count {
            guard let part = try file.read(upToCount: count - bytes.count), !part.isEmpty else {
                throw Failure.invalidContents
            }
            bytes.append(part)
        }
        return bytes
    }

    private static func lengthBytes(_ value: UInt32) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }

    private static func temporarySibling(of destination: URL) -> URL {
        destination.deletingLastPathComponent().appendingPathComponent(".cupcake-payload-\(UUID().uuidString)")
    }

    private static func createPrivateFile(at url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
