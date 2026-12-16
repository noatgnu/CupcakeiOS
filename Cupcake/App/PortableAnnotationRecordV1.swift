import CupcakeModels
import Foundation

nonisolated struct PortableAnnotationRecordV1: Codable, Equatable, PortableAuthoredRecordV1 {
    var createdByServerId: String?
    var createdByUsername: String?

    struct Attachment: Codable, Equatable {
        enum Origin: String, Codable {
            case pendingLocal, server
        }

        let id: String
        let origin: Origin
        let fileExtension: String?
    }

    let id: String
    let sourceServerId: String?
    let sessionId: String
    let stepId: String?
    let annotationType: String
    let text: String
    let order: Int32
    let scratched: Bool
    let createdAtUnixMs: Int64
    let transcription: String?
    let language: String?
    let translation: String?
    let sourceInstrumentUsageId: String?
    let attachment: Attachment?

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidTimestamp
        case invalidOrder
        case missingAttachment
        case invalidAttachment
    }

    init(exporting annotation: CachedSessionAnnotation) throws {
        try self.init(
            id: annotation.clientID, sourceServerId: annotation.serverID, sessionId: annotation.sessionClientID,
            stepId: nil, annotationType: annotation.annotationType, text: annotation.annotationText,
            order: annotation.order, scratched: annotation.scratched, createdAt: annotation.createdAt,
            transcription: annotation.transcription, language: annotation.language, translation: annotation.translation,
            sourceInstrumentUsageId: nil, pendingFileName: annotation.pendingFileName
        )
    }

    init(exporting annotation: CachedStepAnnotation) throws {
        try self.init(
            id: annotation.clientID, sourceServerId: annotation.serverID, sessionId: annotation.sessionClientID,
            stepId: annotation.stepClientID, annotationType: annotation.annotationType, text: annotation.annotationText,
            order: annotation.order, scratched: annotation.scratched, createdAt: annotation.createdAt,
            transcription: annotation.transcription, language: annotation.language, translation: annotation.translation,
            sourceInstrumentUsageId: annotation.instrumentUsageServerID, pendingFileName: annotation.pendingFileName
        )
    }

    private init(
        id: UUID, sourceServerId: Int64?, sessionId: UUID, stepId: UUID?, annotationType: String, text: String,
        order: Int, scratched: Bool, createdAt: String, transcription: String?, language: String?,
        translation: String?, sourceInstrumentUsageId: Int64?, pendingFileName: String?
    ) throws {
        self.id = id.uuidString.lowercased()
        self.sourceServerId = sourceServerId.map(String.init)
        self.sessionId = sessionId.uuidString.lowercased()
        self.stepId = stepId?.uuidString.lowercased()
        self.annotationType = annotationType
        self.text = text
        guard let portableOrder = Int32(exactly: order) else { throw ValidationError.invalidOrder }
        self.order = portableOrder
        self.scratched = scratched
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fractionalDate = formatter.date(from: createdAt)
        formatter.formatOptions = [.withInternetDateTime]
        guard let date = fractionalDate ?? formatter.date(from: createdAt),
              let milliseconds = PortableRecordValuesV1.milliseconds(date) else { throw ValidationError.invalidTimestamp }
        createdAtUnixMs = milliseconds
        self.transcription = transcription
        self.language = language
        self.translation = translation
        self.sourceInstrumentUsageId = sourceInstrumentUsageId.map(String.init)

        if let pendingFileName {
            let fileExtension = (pendingFileName as NSString).pathExtension.lowercased()
            attachment = Attachment(
                id: self.id, origin: .pendingLocal, fileExtension: Self.isFileExtension(fileExtension) ? fileExtension : nil
            )
        } else if Self.mediaTypes.contains(annotationType) {
            guard sourceServerId != nil else { throw ValidationError.missingAttachment }
            attachment = Attachment(id: self.id, origin: .server, fileExtension: nil)
        } else {
            attachment = nil
        }
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        guard record.hasValidAuthor else { throw ValidationError.invalidIdentifier }
        return record
    }

    func validateAttachmentCoverage(included: Set<String>, excluded: Set<String>) throws {
        guard let attachment else { return }
        let hasBytes = included.contains(attachment.id)
        let reportedMissing = excluded.contains(attachment.id)
        guard !hasBytes || !reportedMissing else { throw ValidationError.invalidAttachment }
        guard hasBytes || (attachment.origin == .server && reportedMissing) else {
            throw ValidationError.missingAttachment
        }
    }

    private func validate() throws {
        guard ([id, sessionId] + [stepId].compactMap { $0 }).allSatisfy(PortableRecordValuesV1.isLocalID),
              [sourceServerId, sourceInstrumentUsageId].compactMap({ $0 }).allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
        guard PortableRecordValuesV1.timestampRange.contains(createdAtUnixMs) else { throw ValidationError.invalidTimestamp }
        if let attachment {
            guard attachment.id == id, attachment.fileExtension.map(Self.isFileExtension) != false,
                  attachment.origin != .server || sourceServerId != nil else { throw ValidationError.invalidAttachment }
        } else if Self.mediaTypes.contains(annotationType) {
            throw ValidationError.missingAttachment
        }
    }

    private static let mediaTypes: Set<String> = ["audio", "video", "image", "sketch", "file"]

    private static func isFileExtension(_ value: String) -> Bool {
        (1...12).contains(value.utf8.count) && value.utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0)
        }
    }
}
