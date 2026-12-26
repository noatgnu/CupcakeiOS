import CryptoKit
import CupcakeModels
import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
#endif

extension UTType {
    nonisolated static let cupcakeBackup = UTType(exportedAs: "info.proteo.cupcake.backup")
}

nonisolated struct SyncedServerAttachmentCandidate: Equatable, Sendable {
    enum Owner: Equatable, Sendable {
        case stepAnnotation
        case sessionAnnotation
        case instrumentJobNote
    }

    let clientID: UUID
    let owner: Owner
    let annotationType: String

    var attachmentID: String {
        clientID.uuidString.lowercased()
    }
}

nonisolated struct NotebookBackupTransferFile: Transferable, Sendable {
    let stagingDirectory: URL
    let archiveURL: URL
    let summary: NotebookBackupExportSummary

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .cupcakeBackup) { item in
            SentTransferredFile(item.archiveURL)
        }
    }

    func discard() {
        try? FileManager.default.removeItem(at: stagingDirectory)
    }
}

nonisolated struct NotebookBackupExportSummary: Equatable, Sendable {
    let byteCount: Int64
    let sha256: String
    let excludedAttachmentCount: Int
    let recordEntryCount: Int
    let attachmentEntryCount: Int
    let downloadedServerAttachmentCount: Int
    let failedServerAttachmentCount: Int
}

nonisolated enum NotebookBackupExportStage: Equatable, Sendable {
    case downloadingAttachments(completed: Int, total: Int, downloadedBytes: Int64)
    case snapshotting
    case encrypting
    case verifying

    var label: String {
        switch self {
        case .downloadingAttachments(let completed, let total, let bytes):
            let formatted = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            return "Downloading server attachments (\(completed)/\(total), \(formatted))…"
        case .snapshotting:
            return "Snapshotting notebook records and attachments…"
        case .encrypting:
            return "Encrypting backup archive…"
        case .verifying:
            return "Verifying encrypted backup integrity…"
        }
    }
}

enum NotebookBackupExport {
    private static let mediaTypes: Set<String> = ["audio", "video", "image", "sketch", "file"]

    enum ReadBackResult: Equatable, Sendable {
        case verified
        case skippedUnavailable
        case mismatch
    }

    @MainActor
    static func syncedServerAttachments(in modelContainer: ModelContainer) -> [SyncedServerAttachmentCandidate] {
        let context = ModelContext(modelContainer)
        var results: [SyncedServerAttachmentCandidate] = []
        if let stepAnns = try? context.fetch(FetchDescriptor<CachedStepAnnotation>()) {
            for ann in stepAnns where ann.pendingFileName == nil && ann.serverID != nil && mediaTypes.contains(ann.annotationType) {
                results.append(SyncedServerAttachmentCandidate(
                    clientID: ann.clientID,
                    owner: .stepAnnotation,
                    annotationType: ann.annotationType
                ))
            }
        }
        if let sessionAnns = try? context.fetch(FetchDescriptor<CachedSessionAnnotation>()) {
            for ann in sessionAnns where ann.pendingFileName == nil && ann.serverID != nil && mediaTypes.contains(ann.annotationType) {
                results.append(SyncedServerAttachmentCandidate(
                    clientID: ann.clientID,
                    owner: .sessionAnnotation,
                    annotationType: ann.annotationType
                ))
            }
        }
        if let jobNotes = try? context.fetch(FetchDescriptor<CachedInstrumentJobNote>()) {
            for note in jobNotes where note.pendingFileName == nil && note.serverID != nil && mediaTypes.contains(note.annotationType) {
                results.append(SyncedServerAttachmentCandidate(
                    clientID: note.clientID,
                    owner: .instrumentJobNote,
                    annotationType: note.annotationType
                ))
            }
        }
        return results.sorted { $0.attachmentID < $1.attachmentID }
    }

    @MainActor
    static func prepareVerified(
        from storeURL: URL,
        attachmentContextKey: String,
        allowLegacyAttachmentFallback: Bool = true,
        passphrase: String,
        appVersion: String,
        serverAttachmentsToDownload: [SyncedServerAttachmentCandidate] = [],
        downloadServerAttachment: ((SyncedServerAttachmentCandidate, URL) async throws -> Int64)? = nil,
        onStage: @escaping @MainActor (NotebookBackupExportStage) -> Void
    ) async throws -> NotebookBackupTransferFile {
        #if os(iOS)
        var backgroundTaskID = UIBackgroundTaskIdentifier.invalid
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "CupcakeBackupExport") {
            if backgroundTaskID != .invalid {
                UIApplication.shared.endBackgroundTask(backgroundTaskID)
                backgroundTaskID = .invalid
            }
        }
        defer {
            if backgroundTaskID != .invalid {
                UIApplication.shared.endBackgroundTask(backgroundTaskID)
            }
        }
        #endif

        let files = FileManager.default
        let stagingDirectory = files.temporaryDirectory.appendingPathComponent(
            "cupcake-export-\(UUID().uuidString)",
            isDirectory: true
        )
        try files.createDirectory(
            at: stagingDirectory,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )

        var keepStaging = false
        defer {
            if !keepStaging {
                try? files.removeItem(at: stagingDirectory)
            }
        }

        var downloadedMap: [String: URL] = [:]
        var downloadedCount = 0
        var failedDownloadCount = 0
        if !serverAttachmentsToDownload.isEmpty, let downloadServerAttachment {
            let downloadDir = stagingDirectory.appendingPathComponent("downloaded", isDirectory: true)
            try files.createDirectory(
                at: downloadDir,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
            var totalDownloadedBytes: Int64 = 0
            let totalCount = serverAttachmentsToDownload.count
            onStage(.downloadingAttachments(completed: 0, total: totalCount, downloadedBytes: 0))
            for (index, candidate) in serverAttachmentsToDownload.enumerated() {
                try Task.checkCancellation()
                let targetURL = downloadDir.appendingPathComponent("\(candidate.attachmentID).bin")
                do {
                    try ensureAvailableSpace(at: stagingDirectory, requiredBytes: minimumFreeBytes)
                    let byteCount = try await downloadServerAttachment(candidate, targetURL)
                    guard byteCount > 0 else {
                        try? files.removeItem(at: targetURL)
                        failedDownloadCount += 1
                        continue
                    }
                    downloadedMap[candidate.attachmentID] = targetURL
                    downloadedCount += 1
                    totalDownloadedBytes += byteCount
                } catch let failure as Failure {
                    throw failure
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    failedDownloadCount += 1
                }
                onStage(.downloadingAttachments(
                    completed: index + 1,
                    total: totalCount,
                    downloadedBytes: totalDownloadedBytes
                ))
            }
        }

        let payloadURL = stagingDirectory.appendingPathComponent("payload.bin")
        let archiveURL = stagingDirectory.appendingPathComponent("notebook.cupcakebackup")

        onStage(.snapshotting)
        try NotebookBackupSnapshot.writeSupportedPayload(
            from: storeURL,
            to: payloadURL,
            appVersion: appVersion,
            attachmentContextKey: attachmentContextKey,
            allowLegacyAttachmentFallback: allowLegacyAttachmentFallback,
            downloadedServerAttachments: downloadedMap
        )
        try? files.removeItem(at: stagingDirectory.appendingPathComponent("downloaded", isDirectory: true))
        try Task.checkCancellation()

        let payloadBytes = try fileSize(at: payloadURL)
        guard UInt64(payloadBytes) <= NotebookBackupEnvelope.maximumPayloadBytes else {
            throw Failure.notebookTooLarge
        }
        try ensureAvailableSpace(at: stagingDirectory, requiredBytes: payloadBytes * 2 + minimumFreeBytes)

        onStage(.encrypting)
        try await Task.detached(priority: .userInitiated) {
            try NotebookBackupEnvelope.encrypt(from: payloadURL, to: archiveURL, passphrase: passphrase)
        }.value
        try? files.removeItem(at: payloadURL)
        try Task.checkCancellation()

        onStage(.verifying)
        let capturedDownloaded = downloadedCount
        let capturedFailed = failedDownloadCount
        let summary: NotebookBackupExportSummary = try await Task.detached(priority: .userInitiated) {
            let verificationDir = stagingDirectory.appendingPathComponent("verify", isDirectory: true)
            try files.createDirectory(
                at: verificationDir,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
            defer { try? files.removeItem(at: verificationDir) }

            let decryptedURL = verificationDir.appendingPathComponent("decrypted.bin")
            let extractedDir = verificationDir.appendingPathComponent("extracted", isDirectory: true)
            try NotebookBackupEnvelope.decrypt(
                from: archiveURL,
                to: decryptedURL,
                passphrase: passphrase,
                maximumPlaintextBytes: NotebookBackupEnvelope.maximumPayloadBytes
            )
            let manifest = try NotebookBackupPayload.extract(
                from: decryptedURL,
                into: extractedDir,
                maximumExtractedBytes: NotebookBackupEnvelope.maximumPayloadBytes
            )
            let (byteCount, sha256) = try Self.hashFile(at: archiveURL)
            let recordCount = manifest.entries.filter { $0.kind == .records }.count
            let attachmentCount = manifest.entries.filter { $0.kind == .attachment }.count
            return NotebookBackupExportSummary(
                byteCount: byteCount,
                sha256: sha256,
                excludedAttachmentCount: manifest.metadata.excludedAttachments.count,
                recordEntryCount: recordCount,
                attachmentEntryCount: attachmentCount,
                downloadedServerAttachmentCount: capturedDownloaded,
                failedServerAttachmentCount: capturedFailed
            )
        }.value

        keepStaging = true
        return NotebookBackupTransferFile(
            stagingDirectory: stagingDirectory,
            archiveURL: archiveURL,
            summary: summary
        )
    }

    nonisolated static func verifySavedFile(
        at destinationURL: URL,
        expectedSHA256: String,
        expectedByteCount: Int64
    ) -> ReadBackResult {
        let accessed = destinationURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                destinationURL.stopAccessingSecurityScopedResource()
            }
        }
        guard let (actualBytes, actualSHA256) = try? hashFile(at: destinationURL) else {
            return .skippedUnavailable
        }
        return (actualBytes == expectedByteCount && actualSHA256 == expectedSHA256) ? .verified : .mismatch
    }

    enum Failure: LocalizedError, Equatable {
        case insufficientSpace
        case notebookTooLarge

        var errorDescription: String? {
            switch self {
            case .insufficientSpace:
                return "There is not enough free storage to prepare this backup. It needs about twice the notebook's size while encrypting and verifying. Free up space and try again."
            case .notebookTooLarge:
                return "This notebook is larger than the 64 GB a single backup file can hold."
            }
        }
    }

    nonisolated private static let minimumFreeBytes: Int64 = 64 * 1024 * 1024

    nonisolated private static func fileSize(at url: URL) throws -> Int64 {
        let size = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber
        return size?.int64Value ?? 0
    }

    nonisolated private static func ensureAvailableSpace(at directory: URL, requiredBytes: Int64) throws {
        let values = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let available = values?.volumeAvailableCapacityForImportantUsage, available < requiredBytes {
            throw Failure.insufficientSpace
        }
    }

    nonisolated static func defaultBackupFilename(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return "Cupcake-Backup-\(formatter.string(from: date)).cupcakebackup"
    }

    nonisolated private static func hashFile(at url: URL) throws -> (Int64, String) {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        var total: Int64 = 0
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: chunk)
            total += Int64(chunk.count)
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return (total, digest)
    }
}
