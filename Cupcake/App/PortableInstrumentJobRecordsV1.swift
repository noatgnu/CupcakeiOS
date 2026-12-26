import CupcakeModels
import Foundation

nonisolated struct PortableInstrumentRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String
    let name: String
    let description: String?
    let enabled: Bool
    let acceptsBookings: Bool
    let allowOverlappingBookings: Bool
    let maintenanceOverdue: Bool
    let metadataTableServerId: String?
    let ownerServerId: String?
    let ownerUsername: String?
    let isVaulted: Bool?
    let createdAtUnixMs: Int64?
    let updatedAtUnixMs: Int64?

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidTimestamp
    }

    static func localID(forServerID serverID: Int64) throws -> String {
        let text = String(serverID)
        guard PortableRecordValuesV1.isServerID(text) else { throw ValidationError.invalidIdentifier }
        return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:instrument:\(text)")
    }

    init(exporting instrument: CachedInstrument) throws {
        guard let created = PortableRecordValuesV1.milliseconds(instrument.createdAt),
              let updated = PortableRecordValuesV1.milliseconds(instrument.updatedAt) else {
            throw ValidationError.invalidTimestamp
        }
        id = try Self.localID(forServerID: instrument.serverID)
        sourceServerId = String(instrument.serverID)
        name = instrument.instrumentName
        description = instrument.instrumentDescription
        enabled = instrument.enabled
        acceptsBookings = instrument.acceptsBookings
        allowOverlappingBookings = instrument.allowOverlappingBookings
        maintenanceOverdue = instrument.maintenanceOverdue
        metadataTableServerId = instrument.metadataTableServerID.map(String.init)
        ownerServerId = instrument.ownerServerID.map(String.init)
        ownerUsername = nil
        isVaulted = instrument.isVaulted
        createdAtUnixMs = created
        updatedAtUnixMs = updated
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    private func validate() throws {
        let serverIDs = [sourceServerId] + [metadataTableServerId, ownerServerId].compactMap { $0 }
        guard PortableRecordValuesV1.isLocalID(id),
              serverIDs.allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
        guard [createdAtUnixMs, updatedAtUnixMs].compactMap({ $0 }).allSatisfy(PortableRecordValuesV1.timestampRange.contains) else {
            throw ValidationError.invalidTimestamp
        }
    }
}

nonisolated struct PortableInstrumentUsageRecordV1: Codable, Equatable, Identifiable, PortableAuthoredRecordV1 {
    var createdByServerId: String?
    var createdByUsername: String?

    let id: String
    let sourceServerId: String?
    let instrumentId: String?
    let instrumentServerId: String
    let instrumentName: String?
    let timeStartedIso: String?
    let timeEndedIso: String?
    let timeStartedUnixMs: Int64?
    let timeEndedUnixMs: Int64?
    let description: String
    let approved: Bool
    let maintenance: Bool
    let createdAtUnixMs: Int64?

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidTimestamp
    }

    init(exporting usage: CachedInstrumentUsage, resolvedInstrumentID: String? = nil) throws {
        id = usage.clientID.uuidString.lowercased()
        sourceServerId = usage.serverID.map(String.init)
        instrumentId = resolvedInstrumentID
        instrumentServerId = String(usage.instrumentServerID)
        instrumentName = usage.instrumentName
        timeStartedIso = usage.timeStarted
        timeEndedIso = usage.timeEnded
        timeStartedUnixMs = nil
        timeEndedUnixMs = nil
        description = usage.usageDescription
        approved = usage.approved
        maintenance = usage.maintenance
        createdAtUnixMs = nil
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        guard record.hasValidAuthor else { throw ValidationError.invalidIdentifier }
        return record
    }

    private func validate() throws {
        let localIDs = [id] + [instrumentId].compactMap { $0 }
        let serverIDs = [instrumentServerId] + [sourceServerId].compactMap { $0 }
        guard localIDs.allSatisfy(PortableRecordValuesV1.isLocalID),
              serverIDs.allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
        guard [timeStartedUnixMs, timeEndedUnixMs, createdAtUnixMs].compactMap({ $0 }).allSatisfy(PortableRecordValuesV1.timestampRange.contains) else {
            throw ValidationError.invalidTimestamp
        }
    }
}

nonisolated struct PortableMaintenanceLogRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String
    let instrumentId: String?
    let instrumentServerId: String
    let instrumentName: String
    let maintenanceDate: String?
    let maintenanceType: String
    let status: String
    let description: String?
    let notes: String?
    let isTemplate: Bool

    enum ValidationError: Error {
        case invalidIdentifier
    }

    static func localID(forServerID serverID: Int64) throws -> String {
        let text = String(serverID)
        guard PortableRecordValuesV1.isServerID(text) else { throw ValidationError.invalidIdentifier }
        return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:maintenance-log:\(text)")
    }

    init(exporting log: CachedMaintenanceLog, resolvedInstrumentID: String? = nil) throws {
        id = try Self.localID(forServerID: log.serverID)
        sourceServerId = String(log.serverID)
        instrumentId = resolvedInstrumentID
        instrumentServerId = String(log.instrumentServerID)
        instrumentName = log.instrumentName
        maintenanceDate = log.maintenanceDate
        maintenanceType = log.maintenanceType
        status = log.status
        description = log.maintenanceDescription
        notes = log.maintenanceNotes
        isTemplate = log.isTemplate
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    private func validate() throws {
        guard PortableRecordValuesV1.isLocalID(id),
              instrumentId.map(PortableRecordValuesV1.isLocalID) != false,
              [sourceServerId, instrumentServerId].allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
    }
}

nonisolated struct PortableInstrumentJobRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String?
    let jobName: String?
    let jobType: String
    let status: String
    let projectId: String?
    let projectServerId: String?
    let instrumentId: String?
    let instrumentServerId: String?
    let labGroupId: String?
    let labGroupServerId: String?
    let labGroupName: String?
    let submittedAt: String?
    let completedAt: String?
    let metadataTableServerId: String?
    let metadataTableName: String?
    let staffServerIds: [String]
    let staffUsernames: [String]
    let canEditStaffOnlyColumns: Bool
    let funder: String?
    let costCenter: String?
    let ownerServerId: String?
    let ownerUsername: String?
    let isLocallyAuthored: Bool?
    let createdAtUnixMs: Int64
    let updatedAtUnixMs: Int64

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidTimestamp
    }

    init(
        exporting job: CachedInstrumentJob,
        resolvedProjectServerID: Int64? = nil,
        resolvedInstrumentID: String? = nil,
        resolvedLabGroupID: String? = nil
    ) throws {
        guard let created = PortableRecordValuesV1.milliseconds(job.createdAt),
              let updated = PortableRecordValuesV1.milliseconds(job.updatedAt) else {
            throw ValidationError.invalidTimestamp
        }
        id = job.clientID.uuidString.lowercased()
        sourceServerId = job.serverID.map(String.init)
        jobName = job.jobName
        jobType = job.jobType
        status = job.status
        projectId = job.projectClientID?.uuidString.lowercased()
        projectServerId = resolvedProjectServerID.map(String.init)
        instrumentId = resolvedInstrumentID
        instrumentServerId = job.instrumentServerID.map(String.init)
        labGroupId = resolvedLabGroupID
        labGroupServerId = job.labGroupServerID.map(String.init)
        labGroupName = nil
        submittedAt = job.submittedAt
        completedAt = job.completedAt
        metadataTableServerId = job.metadataTableServerID.map(String.init)
        metadataTableName = nil
        staffServerIds = job.staffServerIDs.map(String.init)
        staffUsernames = job.staffUsernames
        canEditStaffOnlyColumns = job.canEditStaffOnlyColumns
        funder = job.funder
        costCenter = job.costCenter
        ownerServerId = job.ownerServerID.map(String.init)
        ownerUsername = job.ownerUsername
        isLocallyAuthored = nil
        createdAtUnixMs = created
        updatedAtUnixMs = updated
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    private func validate() throws {
        let localIDs = [id] + [projectId, instrumentId, labGroupId].compactMap { $0 }
        let serverIDs = [
            sourceServerId, projectServerId, instrumentServerId, labGroupServerId, metadataTableServerId, ownerServerId
        ].compactMap { $0 } + staffServerIds
        guard localIDs.allSatisfy(PortableRecordValuesV1.isLocalID),
              serverIDs.allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
        guard [createdAtUnixMs, updatedAtUnixMs].allSatisfy(PortableRecordValuesV1.timestampRange.contains) else {
            throw ValidationError.invalidTimestamp
        }
    }
}

nonisolated struct PortableInstrumentJobAnnotationRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String
    let instrumentJobId: String
    let text: String?
    let type: String?
    let role: String
    let order: Int32
    let instrumentUsageId: String?
    let instrumentUsageServerId: String?

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidOrder
    }

    static func localID(forServerID serverID: Int64) throws -> String {
        let text = String(serverID)
        guard PortableRecordValuesV1.isServerID(text) else { throw ValidationError.invalidIdentifier }
        return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:instrument-job-annotation:\(text)")
    }

    init(exporting annotation: CachedInstrumentJobAnnotation, resolvedUsageID: String? = nil) throws {
        guard let orderValue = Int32(exactly: annotation.order) else { throw ValidationError.invalidOrder }
        id = try Self.localID(forServerID: annotation.serverID)
        sourceServerId = String(annotation.serverID)
        instrumentJobId = annotation.instrumentJobClientID.uuidString.lowercased()
        text = annotation.annotationText
        type = annotation.annotationType
        role = annotation.role
        order = orderValue
        instrumentUsageId = resolvedUsageID
        instrumentUsageServerId = annotation.instrumentUsageServerID.map(String.init)
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    private func validate() throws {
        let localIDs = [id, instrumentJobId] + [instrumentUsageId].compactMap { $0 }
        let serverIDs = [sourceServerId] + [instrumentUsageServerId].compactMap { $0 }
        guard localIDs.allSatisfy(PortableRecordValuesV1.isLocalID),
              serverIDs.allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
    }
}

nonisolated struct PortableInstrumentJobNoteRecordV1: Codable, Equatable, Identifiable, PortableAuthoredRecordV1 {
    var createdByServerId: String?
    var createdByUsername: String?

    let id: String
    let sourceServerId: String?
    let sourceAnnotationServerId: String?
    let instrumentJobId: String
    let annotationType: String
    let text: String
    let role: String
    let order: Int32
    let scratched: Bool
    let transcribed: Bool?
    let transcription: String?
    let language: String?
    let translation: String?
    let canEdit: Bool?
    let canDelete: Bool?
    let attachment: PortableAnnotationRecordV1.Attachment?
    let createdAtUnixMs: Int64

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidTimestamp
        case invalidOrder
        case invalidRole
        case missingAttachment
        case invalidAttachment
    }

    static let roles: Set<String> = ["user", "staff", ""]
    private static let mediaTypes: Set<String> = ["audio", "video", "image", "sketch", "file"]

    init(exporting note: CachedInstrumentJobNote) throws {
        guard let portableOrder = Int32(exactly: note.order) else { throw ValidationError.invalidOrder }
        id = note.clientID.uuidString.lowercased()
        sourceServerId = note.serverID.map(String.init)
        sourceAnnotationServerId = note.annotationServerID.map(String.init)
        instrumentJobId = note.instrumentJobClientID.uuidString.lowercased()
        annotationType = note.annotationType
        text = note.annotationText
        role = note.role
        order = portableOrder
        scratched = note.scratched
        transcribed = note.transcribed
        transcription = note.transcription
        language = note.language
        translation = note.translation
        canEdit = note.canEdit
        canDelete = note.canDelete
        createdByServerId = nil
        createdByUsername = note.authorUsername
        guard let milliseconds = Self.milliseconds(from: note.createdAt) else { throw ValidationError.invalidTimestamp }
        createdAtUnixMs = milliseconds
        if let pendingFileName = note.pendingFileName {
            let fileExtension = (pendingFileName as NSString).pathExtension.lowercased()
            attachment = .init(id: id, origin: .pendingLocal, fileExtension: Self.isFileExtension(fileExtension) ? fileExtension : nil)
        } else if Self.mediaTypes.contains(note.annotationType), note.serverID != nil {
            attachment = .init(id: id, origin: .server, fileExtension: nil)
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

    var createdAtISO: String {
        let date = Date(timeIntervalSince1970: TimeInterval(createdAtUnixMs) / 1000)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private func validate() throws {
        guard [id, instrumentJobId].allSatisfy(PortableRecordValuesV1.isLocalID),
              [sourceServerId, sourceAnnotationServerId].compactMap({ $0 }).allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
        guard Self.roles.contains(role) else { throw ValidationError.invalidRole }
        guard PortableRecordValuesV1.timestampRange.contains(createdAtUnixMs) else { throw ValidationError.invalidTimestamp }
        if let attachment {
            guard attachment.id == id, attachment.fileExtension.map(Self.isFileExtension) != false,
                  attachment.origin != .server || sourceServerId != nil else { throw ValidationError.invalidAttachment }
        }
    }

    private static func milliseconds(from text: String) -> Int64? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fractional = formatter.date(from: text)
        formatter.formatOptions = [.withInternetDateTime]
        guard let date = fractional ?? formatter.date(from: text) else { return nil }
        return PortableRecordValuesV1.milliseconds(date)
    }

    private static func isFileExtension(_ value: String) -> Bool {
        (1...12).contains(value.utf8.count) && value.utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0)
        }
    }
}
