import CupcakeModels
import Foundation

nonisolated struct PortableMetadataTableRecordV1: Codable, Equatable, Identifiable {
    struct Modifier: Codable, Equatable {
        let samples: String
        let value: String
    }

    struct Column: Codable, Equatable, Identifiable {
        let id: String
        let sourceServerId: String?
        let localTempColumnId: String?
        let name: String
        let displayName: String?
        let type: String
        let columnPosition: Int32
        let value: String?
        let notApplicable: Bool
        let notAvailable: Bool
        let mandatory: Bool
        let hidden: Bool
        let readonly: Bool
        let ontologyType: String?
        let staffOnly: Bool
        let modifiers: [Modifier]
    }

    let id: String
    let sourceServerId: String?
    let cacheKey: String?
    let name: String
    let description: String?
    let sampleCount: Int32
    let version: String?
    let ownerUsername: String?
    let labGroupName: String?
    let isPublished: Bool?
    let canEdit: Bool
    let instrumentJobId: String?
    let sessionAnnotationId: String?
    let columns: [Column]

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidCount
        case duplicateColumn
    }

    static func localID(forCacheKey key: String) -> String {
        PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:metadata-table:\(key)")
    }

    static func columnLocalID(columnID: Int64, cacheKey: String) -> String {
        if columnID > 0 {
            return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:metadata-column:\(columnID)")
        }
        return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:metadata-column-local:\(cacheKey):\(columnID)")
    }

    init(exporting table: CachedMetadataTable, columns rawColumns: [CachedMetadataColumn], sessionAnnotationClientID: UUID? = nil) throws {
        guard let samples = Int32(exactly: table.sampleCount), samples >= 0 else {
            throw ValidationError.invalidCount
        }
        let key = "table:\(table.serverID)"
        id = Self.localID(forCacheKey: key)
        sourceServerId = table.serverID > 0 ? String(table.serverID) : nil
        cacheKey = key
        name = table.name
        description = table.tableDescription
        sampleCount = samples
        version = table.version
        ownerUsername = table.ownerUsername
        labGroupName = table.labGroupName
        isPublished = table.isPublished
        canEdit = table.canEdit
        instrumentJobId = table.instrumentJobClientID?.uuidString.lowercased()
        sessionAnnotationId = sessionAnnotationClientID?.uuidString.lowercased()
        columns = try rawColumns
            .sorted { ($0.columnPosition, $0.serverID) < ($1.columnPosition, $1.serverID) }
            .map { col in
                guard let pos = Int32(exactly: col.columnPosition) else { throw ValidationError.invalidCount }
                return Column(
                    id: Self.columnLocalID(columnID: col.serverID, cacheKey: key),
                    sourceServerId: col.serverID > 0 ? String(col.serverID) : nil,
                    localTempColumnId: col.serverID <= 0 ? String(col.serverID) : nil,
                    name: col.name,
                    displayName: col.displayName,
                    type: col.type,
                    columnPosition: pos,
                    value: col.value,
                    notApplicable: col.notApplicable,
                    notAvailable: col.notAvailable,
                    mandatory: col.mandatory,
                    hidden: col.hidden,
                    readonly: col.readonly,
                    ontologyType: col.ontologyType,
                    staffOnly: col.staffOnly,
                    modifiers: col.modifiers.map { Modifier(samples: $0.samples, value: $0.value) }
                )
            }
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    private func validate() throws {
        guard PortableRecordValuesV1.isLocalID(id),
              instrumentJobId.map(PortableRecordValuesV1.isLocalID) != false,
              sessionAnnotationId.map(PortableRecordValuesV1.isLocalID) != false,
              sourceServerId.map(PortableRecordValuesV1.isServerID) != false else {
            throw ValidationError.invalidIdentifier
        }
        guard sampleCount >= 0 else { throw ValidationError.invalidCount }
        var seenColumns = Set<String>()
        for col in columns {
            guard PortableRecordValuesV1.isLocalID(col.id),
                  col.sourceServerId.map(PortableRecordValuesV1.isServerID) != false else {
                throw ValidationError.invalidIdentifier
            }
            if let temp = col.localTempColumnId {
                guard let parsed = Int64(temp), parsed <= 0, String(parsed) == temp else {
                    throw ValidationError.invalidIdentifier
                }
            }
            guard seenColumns.insert(col.id).inserted else {
                throw ValidationError.duplicateColumn
            }
        }
    }
}

nonisolated struct PortableMetadataTableTemplateRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String
    let name: String
    let description: String?
    let ownerUsername: String?
    let visibility: String
    let isDefault: Bool
    let columnCount: Int32
    let labGroupId: String?
    let labGroupServerId: String?
    let canEdit: Bool
    let canDelete: Bool
    let schemaNames: [String]
    let createdAtUnixMs: Int64?
    let updatedAtUnixMs: Int64?

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidCount
        case invalidTimestamp
    }

    static func localID(forServerID serverID: Int64) throws -> String {
        let text = String(serverID)
        guard PortableRecordValuesV1.isServerID(text) else { throw ValidationError.invalidIdentifier }
        return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:metadata-table-template:\(text)")
    }

    init(exporting template: CachedMetadataTableTemplate, resolvedLabGroupID: String? = nil) throws {
        guard let count = Int32(exactly: template.columnCount), count >= 0 else {
            throw ValidationError.invalidCount
        }
        guard let created = PortableRecordValuesV1.milliseconds(template.createdAt),
              let updated = PortableRecordValuesV1.milliseconds(template.updatedAt) else {
            throw ValidationError.invalidTimestamp
        }
        id = try Self.localID(forServerID: template.serverID)
        sourceServerId = String(template.serverID)
        name = template.name
        description = template.templateDescription
        ownerUsername = template.ownerUsername
        visibility = template.visibility
        isDefault = template.isDefault
        columnCount = count
        labGroupId = resolvedLabGroupID
        labGroupServerId = template.labGroupServerID.map(String.init)
        canEdit = template.canEdit
        canDelete = template.canDelete
        schemaNames = template.schemaNames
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
        guard PortableRecordValuesV1.isLocalID(id),
              labGroupId.map(PortableRecordValuesV1.isLocalID) != false,
              PortableRecordValuesV1.isServerID(sourceServerId),
              labGroupServerId.map(PortableRecordValuesV1.isServerID) != false else {
            throw ValidationError.invalidIdentifier
        }
        guard columnCount >= 0 else { throw ValidationError.invalidCount }
        guard [createdAtUnixMs, updatedAtUnixMs].compactMap({ $0 }).allSatisfy(PortableRecordValuesV1.timestampRange.contains) else {
            throw ValidationError.invalidTimestamp
        }
    }
}

nonisolated struct PortableFavouriteMetadataOptionRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String?
    let name: String
    let type: String
    let value: String?
    let displayValue: String?
    let userServerId: String?
    let userUsername: String?
    let labGroupId: String?
    let labGroupServerId: String?
    let labGroupName: String?
    let isGlobal: Bool
    let pendingDeletion: Bool

    enum ValidationError: Error {
        case invalidIdentifier
    }

    init(exporting option: CachedFavouriteMetadataOption, resolvedLabGroupID: String? = nil) throws {
        id = option.clientID.uuidString.lowercased()
        sourceServerId = option.serverID.map(String.init)
        name = option.name
        type = option.type
        value = option.value
        displayValue = option.displayValue
        userServerId = option.userID.map(String.init)
        userUsername = option.userUsername
        labGroupId = resolvedLabGroupID
        labGroupServerId = option.labGroupID.map(String.init)
        labGroupName = option.labGroupName
        isGlobal = option.isGlobal
        pendingDeletion = option.pendingDeletion
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    private func validate() throws {
        let serverIDs = [sourceServerId, userServerId, labGroupServerId].compactMap { $0 }
        guard PortableRecordValuesV1.isLocalID(id),
              labGroupId.map(PortableRecordValuesV1.isLocalID) != false,
              serverIDs.allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
    }
}

nonisolated struct PortableSamplePoolRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String
    let metadataTableId: String?
    let metadataTableServerId: String
    let poolName: String
    let poolDescription: String?
    let pooledOnlySamples: [Int32]
    let pooledAndIndependentSamples: [Int32]
    let isReference: Bool
    let sdrfValue: String?
    let totalSamples: Int32

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidCount
    }

    static func localID(forServerID serverID: Int64) throws -> String {
        let text = String(serverID)
        guard PortableRecordValuesV1.isServerID(text) else { throw ValidationError.invalidIdentifier }
        return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:sample-pool:\(text)")
    }

    init(exporting pool: CachedSamplePool, resolvedTableID: String? = nil) throws {
        guard let total = Int32(exactly: pool.totalSamples), total >= 0 else {
            throw ValidationError.invalidCount
        }
        let only = try pool.pooledOnlySamples.map { value -> Int32 in
            guard let converted = Int32(exactly: value), converted >= 0 else { throw ValidationError.invalidCount }
            return converted
        }
        let both = try pool.pooledAndIndependentSamples.map { value -> Int32 in
            guard let converted = Int32(exactly: value), converted >= 0 else { throw ValidationError.invalidCount }
            return converted
        }
        id = try Self.localID(forServerID: pool.serverID)
        sourceServerId = String(pool.serverID)
        metadataTableId = resolvedTableID
        metadataTableServerId = String(pool.metadataTableServerID)
        poolName = pool.poolName
        poolDescription = pool.poolDescription
        pooledOnlySamples = only
        pooledAndIndependentSamples = both
        isReference = pool.isReference
        sdrfValue = pool.sdrfValue
        totalSamples = total
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    private func validate() throws {
        guard PortableRecordValuesV1.isLocalID(id),
              metadataTableId.map(PortableRecordValuesV1.isLocalID) != false,
              [sourceServerId, metadataTableServerId].allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
        guard totalSamples >= 0,
              pooledOnlySamples.allSatisfy({ $0 >= 0 }),
              pooledAndIndependentSamples.allSatisfy({ $0 >= 0 }) else {
            throw ValidationError.invalidCount
        }
    }
}

nonisolated struct PortableStepVariationRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String
    let stepId: String?
    let stepServerId: String
    let sessionId: String?
    let sessionServerId: String?
    let description: String
    let durationSeconds: Int32

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidDuration
    }

    static func localID(forServerID serverID: Int64) throws -> String {
        let text = String(serverID)
        guard PortableRecordValuesV1.isServerID(text) else { throw ValidationError.invalidIdentifier }
        return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:step-variation:\(text)")
    }

    init(exporting variation: CachedStepVariation, resolvedStepID: String? = nil, resolvedSessionID: String? = nil) throws {
        guard let duration = Int32(exactly: variation.variationDuration), duration >= 0 else {
            throw ValidationError.invalidDuration
        }
        id = try Self.localID(forServerID: variation.serverID)
        sourceServerId = String(variation.serverID)
        stepId = resolvedStepID
        stepServerId = String(variation.stepServerID)
        sessionId = resolvedSessionID
        sessionServerId = variation.sessionServerID.map(String.init)
        description = variation.variationDescription
        durationSeconds = duration
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    private func validate() throws {
        let localIDs = [id] + [stepId, sessionId].compactMap { $0 }
        let serverIDs = [sourceServerId, stepServerId] + [sessionServerId].compactMap { $0 }
        guard localIDs.allSatisfy(PortableRecordValuesV1.isLocalID),
              serverIDs.allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
        guard durationSeconds >= 0 else { throw ValidationError.invalidDuration }
    }
}

nonisolated struct PortableProtocolRatingRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String
    let protocolId: String?
    let protocolServerId: String
    let complexityRating: Int32
    let durationRating: Int32

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidRating
    }

    static func localID(forServerID serverID: Int64) throws -> String {
        let text = String(serverID)
        guard PortableRecordValuesV1.isServerID(text) else { throw ValidationError.invalidIdentifier }
        return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:protocol-rating:\(text)")
    }

    init(exporting rating: CachedProtocolRating, resolvedProtocolID: String? = nil) throws {
        guard let complexity = Int32(exactly: rating.complexityRating),
              let duration = Int32(exactly: rating.durationRating),
              complexity >= 0, duration >= 0 else {
            throw ValidationError.invalidRating
        }
        id = try Self.localID(forServerID: rating.serverID)
        sourceServerId = String(rating.serverID)
        protocolId = resolvedProtocolID
        protocolServerId = String(rating.protocolServerID)
        complexityRating = complexity
        durationRating = duration
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    private func validate() throws {
        guard PortableRecordValuesV1.isLocalID(id),
              protocolId.map(PortableRecordValuesV1.isLocalID) != false,
              [sourceServerId, protocolServerId].allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
        guard complexityRating >= 0, durationRating >= 0 else { throw ValidationError.invalidRating }
    }
}

nonisolated struct PortableAnnotationFolderRecordV1: Codable, Equatable, Identifiable, PortableAuthoredRecordV1 {
    var createdByServerId: String?
    var createdByUsername: String?

    let id: String
    let sourceServerId: String
    let folderName: String
    let parentFolderId: String?
    let parentFolderServerId: String?
    let sessionId: String?
    let sessionServerId: String?
    let childFoldersCount: Int32
    let annotationsCount: Int32
    let canEdit: Bool
    let canDelete: Bool

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidCount
    }

    static func localID(forServerID serverID: Int64) throws -> String {
        let text = String(serverID)
        guard PortableRecordValuesV1.isServerID(text) else { throw ValidationError.invalidIdentifier }
        return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:annotation-folder:\(text)")
    }

    init(exporting folder: CachedAnnotationFolder, resolvedParentID: String? = nil, resolvedSessionID: String? = nil) throws {
        guard let children = Int32(exactly: folder.childFoldersCount),
              let annotations = Int32(exactly: folder.annotationsCount),
              children >= 0, annotations >= 0 else {
            throw ValidationError.invalidCount
        }
        id = try Self.localID(forServerID: folder.serverID)
        sourceServerId = String(folder.serverID)
        folderName = folder.folderName
        parentFolderId = resolvedParentID
        parentFolderServerId = folder.parentFolderServerID.map(String.init)
        sessionId = resolvedSessionID
        sessionServerId = folder.sessionServerID.map(String.init)
        childFoldersCount = children
        annotationsCount = annotations
        canEdit = folder.canEdit
        canDelete = folder.canDelete
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        guard record.hasValidAuthor else { throw ValidationError.invalidIdentifier }
        return record
    }

    private func validate() throws {
        let localIDs = [id] + [parentFolderId, sessionId].compactMap { $0 }
        let serverIDs = [sourceServerId] + [parentFolderServerId, sessionServerId].compactMap { $0 }
        guard localIDs.allSatisfy(PortableRecordValuesV1.isLocalID),
              serverIDs.allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
        guard childFoldersCount >= 0, annotationsCount >= 0 else { throw ValidationError.invalidCount }
    }
}

nonisolated struct PortableFolderAnnotationRecordV1: Codable, Equatable, Identifiable, PortableAuthoredRecordV1 {
    var createdByServerId: String?
    var createdByUsername: String?

    let id: String
    let sourceServerId: String
    let folderId: String?
    let folderServerId: String
    let text: String
    let type: String
    let transcribed: Bool
    let transcription: String?
    let language: String?
    let translation: String?

    enum ValidationError: Error {
        case invalidIdentifier
    }

    static func localID(forServerID serverID: Int64) throws -> String {
        let text = String(serverID)
        guard PortableRecordValuesV1.isServerID(text) else { throw ValidationError.invalidIdentifier }
        return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:folder-annotation:\(text)")
    }

    init(exporting annotation: CachedFolderAnnotation, resolvedFolderID: String? = nil) throws {
        id = try Self.localID(forServerID: annotation.serverID)
        sourceServerId = String(annotation.serverID)
        folderId = resolvedFolderID
        folderServerId = String(annotation.folderServerID)
        text = annotation.annotationText
        type = annotation.annotationType
        transcribed = annotation.transcribed
        transcription = annotation.transcription
        language = annotation.language
        translation = annotation.translation
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        guard record.hasValidAuthor else { throw ValidationError.invalidIdentifier }
        return record
    }

    private func validate() throws {
        guard PortableRecordValuesV1.isLocalID(id),
              folderId.map(PortableRecordValuesV1.isLocalID) != false,
              [sourceServerId, folderServerId].allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
    }
}

nonisolated struct PortableNotebookProvenanceRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let baseUrl: String?
    let currentUserServerId: String?
    let username: String?
    let email: String?
    let firstName: String?
    let lastName: String?
    let isStaff: Bool
    let defaultSdrfSchema: String?

    enum ValidationError: Error {
        case invalidIdentifier
    }

    static let canonicalID = PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:notebook-provenance")

    init(exporting metadata: InstanceMetadata) throws {
        id = Self.canonicalID
        baseUrl = metadata.baseURLString
        currentUserServerId = metadata.currentUserID.map(String.init)
        username = metadata.username
        email = metadata.email
        firstName = metadata.firstName
        lastName = metadata.lastName
        isStaff = metadata.isStaff
        defaultSdrfSchema = metadata.defaultSDRFSchemaOverride
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    private func validate() throws {
        guard PortableRecordValuesV1.isLocalID(id),
              currentUserServerId.map(PortableRecordValuesV1.isServerID) != false else {
            throw ValidationError.invalidIdentifier
        }
    }
}

nonisolated struct PortableTranscriptionTermRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String?
    let text: String
    let spokenForm: String
    let scope: String
    let projectId: String?
    let projectServerId: String?
    let protocolId: String?
    let protocolServerId: String?
    let canEdit: Bool
    let pendingDeletion: Bool
    let pendingUpdate: Bool
    let createdAtUnixMs: Int64

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidScope
    }

    init(exporting term: CachedTranscriptionTerm, resolvedProjectID: String?, resolvedProtocolID: String?) throws {
        guard let created = PortableRecordValuesV1.milliseconds(term.createdAt) else { throw ValidationError.invalidIdentifier }
        id = term.clientID.uuidString.lowercased()
        sourceServerId = term.serverID.map(String.init)
        text = term.text
        spokenForm = term.spokenForm
        scope = term.scope.rawValue
        projectId = term.scope == .project ? resolvedProjectID : nil
        projectServerId = term.scope == .project ? term.projectServerID.map(String.init) : nil
        protocolId = term.scope == .protocol ? resolvedProtocolID : nil
        protocolServerId = term.scope == .protocol ? term.protocolServerID.map(String.init) : nil
        canEdit = term.canEdit
        pendingDeletion = term.pendingDeletion
        pendingUpdate = term.pendingUpdate
        createdAtUnixMs = created
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    var termScope: TranscriptionTermScope? { TranscriptionTermScope(rawValue: scope) }

    private func validate() throws {
        let serverIDs = [sourceServerId, projectServerId, protocolServerId].compactMap { $0 }
        guard PortableRecordValuesV1.isLocalID(id),
              projectId.map(PortableRecordValuesV1.isLocalID) != false,
              protocolId.map(PortableRecordValuesV1.isLocalID) != false,
              serverIDs.allSatisfy(PortableRecordValuesV1.isServerID),
              PortableRecordValuesV1.timestampRange.contains(createdAtUnixMs) else {
            throw ValidationError.invalidIdentifier
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasProject = projectId != nil || projectServerId != nil
        let hasProtocol = protocolId != nil || protocolServerId != nil
        guard !trimmed.isEmpty, text.count <= 255, spokenForm.count <= 255, let termScope else {
            throw ValidationError.invalidScope
        }
        switch termScope {
        case .global:
            guard !hasProject, !hasProtocol else { throw ValidationError.invalidScope }
        case .project:
            guard hasProject, !hasProtocol else { throw ValidationError.invalidScope }
        case .protocol:
            guard hasProtocol, !hasProject else { throw ValidationError.invalidScope }
        }
    }
}
