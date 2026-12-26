import CupcakeModels
import Foundation

nonisolated struct PortablePendingOperationV1: Codable, Equatable, Identifiable {
    enum TargetKind: String, Codable {
        case local, server
    }

    enum SourceState: String, Codable {
        case pending, failed
    }

    enum Dispatch: String, Codable {
        case paused
    }

    enum ValidationError: Error {
        case invalidOperation
        case missingAttachment
    }

    let id: String
    let sourcePlatform: NotebookBackupPayload.Platform
    let operation: String
    let targetKind: TargetKind
    let relatedId: String
    let payloadBase64: String?
    let sourceState: SourceState
    let dispatch: Dispatch
    let retryCount: Int32
    let createdAtUnixMs: Int64
    let sequence: String

    init(
        id: String,
        sourcePlatform: NotebookBackupPayload.Platform,
        operation: String,
        targetKind: TargetKind,
        relatedId: String,
        payloadBase64: String?,
        sourceState: SourceState,
        dispatch: Dispatch,
        retryCount: Int32,
        createdAtUnixMs: Int64,
        sequence: String
    ) {
        self.id = id
        self.sourcePlatform = sourcePlatform
        self.operation = operation
        self.targetKind = targetKind
        self.relatedId = relatedId
        self.payloadBase64 = payloadBase64
        self.sourceState = sourceState
        self.dispatch = dispatch
        self.retryCount = retryCount
        self.createdAtUnixMs = createdAtUnixMs
        self.sequence = sequence
    }

    init(exporting entry: OutboxEntry) throws {
        let isRejectedOrConflict = entry.status == OutboxEntryStatus.rejected.rawValue
            || entry.status == OutboxEntryStatus.conflict.rawValue
        guard let state = isRejectedOrConflict ? .failed : SourceState(rawValue: entry.status),
              let timestamp = PortableRecordValuesV1.milliseconds(entry.createdAt),
              let retries = Int32(exactly: entry.retryCount) else { throw ValidationError.invalidOperation }
        id = entry.id.uuidString.lowercased()
        sourcePlatform = .apple
        operation = entry.operationType
        targetKind = .local
        relatedId = entry.relatedClientID.uuidString.lowercased()
        guard entry.payloadJSON.count <= Self.maximumPayloadBytes else { throw ValidationError.invalidOperation }
        payloadBase64 = entry.payloadJSON.base64EncodedString()
        sourceState = state
        dispatch = .paused
        retryCount = retries
        createdAtUnixMs = timestamp
        sequence = String(entry.sequence)
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    func requireAttachments(included: Set<String>) throws {
        let requiresBytes = switch sourcePlatform {
        case .apple: Self.appleUploadOperations.contains(operation)
        case .android: operation == "createFileAnnotation" || operation == "createInstrumentJobFileNote"
        }
        if requiresBytes, targetKind != .local || !included.contains(relatedId) {
            throw ValidationError.missingAttachment
        }
    }

    private static let maximumPayloadBytes = 16 * 1024 * 1024

    private static let appleUploadOperations: Set<String> = [
        "createStepAudioAnnotation", "createSessionAudioAnnotation",
        "createStepImageAnnotation", "createSessionImageAnnotation",
        "createStepVideoAnnotation", "createSessionVideoAnnotation",
        "createStepSketchAnnotation", "createSessionSketchAnnotation",
        "createInstrumentJobFileNote"
    ]

    private func validate() throws {
        let validTarget = switch targetKind {
        case .local: PortableRecordValuesV1.isLocalID(relatedId)
        case .server: PortableRecordValuesV1.isServerID(relatedId)
        }
        guard PortableRecordValuesV1.isLocalID(id), validTarget,
              (1...100).contains(operation.utf8.count),
              operation.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }),
              PortableRecordValuesV1.timestampRange.contains(createdAtUnixMs),
              retryCount >= 0,
              let nativeSequence = Int64(sequence), nativeSequence >= 0, String(nativeSequence) == sequence else {
            throw ValidationError.invalidOperation
        }
        if let payloadBase64 {
            guard payloadBase64.utf8.count <= ((Self.maximumPayloadBytes + 2) / 3) * 4,
                  let bytes = Data(base64Encoded: payloadBase64), bytes.count <= Self.maximumPayloadBytes,
                  bytes.base64EncodedString() == payloadBase64 else { throw ValidationError.invalidOperation }
        }
    }

    static func sequenceOrder(_ first: Self, _ second: Self) -> Bool {
        (first.sequence.count, first.sequence, first.id) < (second.sequence.count, second.sequence, second.id)
    }
}
