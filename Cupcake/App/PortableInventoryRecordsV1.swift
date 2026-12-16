import CupcakeModels
import Foundation

nonisolated struct PortableStorageObjectRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String
    let objectType: String
    let name: String
    let description: String?
    let parentStorageObjectId: String?
    let parentStorageObjectServerId: String?
    let parentStorageObjectName: String?
    let accessLabGroupServerIds: [String]
    let canDelete: Bool?
    let ownerUsername: String?
    let pngBase64: String?
    let createdAtUnixMs: Int64?
    let updatedAtUnixMs: Int64?

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidTimestamp
    }

    static func localID(forServerID serverID: Int64) throws -> String {
        let text = String(serverID)
        guard PortableRecordValuesV1.isServerID(text) else { throw ValidationError.invalidIdentifier }
        return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:storage-object:\(text)")
    }

    init(exporting object: CachedStorageObject, resolvedParentID: String? = nil) throws {
        guard let created = PortableRecordValuesV1.milliseconds(object.createdAt),
              let updated = PortableRecordValuesV1.milliseconds(object.updatedAt) else {
            throw ValidationError.invalidTimestamp
        }
        id = try Self.localID(forServerID: object.serverID)
        sourceServerId = String(object.serverID)
        objectType = object.objectType
        name = object.objectName
        description = object.objectDescription
        parentStorageObjectId = resolvedParentID
        parentStorageObjectServerId = object.storedAtServerID.map(String.init)
        parentStorageObjectName = nil
        accessLabGroupServerIds = object.accessLabGroups.map(String.init)
        canDelete = nil
        ownerUsername = nil
        pngBase64 = object.pngBase64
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
              parentStorageObjectId.map(PortableRecordValuesV1.isLocalID) != false,
              PortableRecordValuesV1.isServerID(sourceServerId),
              parentStorageObjectServerId.map(PortableRecordValuesV1.isServerID) != false,
              accessLabGroupServerIds.allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
        guard [createdAtUnixMs, updatedAtUnixMs].compactMap({ $0 }).allSatisfy(PortableRecordValuesV1.timestampRange.contains) else {
            throw ValidationError.invalidTimestamp
        }
    }
}

nonisolated struct PortableStoredReagentRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String?
    let reagentId: String?
    let reagentServerId: String?
    let reagentName: String?
    let reagentUnit: String?
    let storageObjectId: String?
    let storageObjectServerId: String?
    let storageObjectName: String?
    let quantity: Double
    let currentQuantity: Double?
    let barcode: String?
    let expirationDate: String?
    let lowStockThreshold: Double?
    let molecularWeight: Double?
    let notes: String?
    let shareable: Bool
    let accessAll: Bool
    let accessUserServerIds: [String]
    let accessLabGroupServerIds: [String]
    let notifyOnLowStock: Bool
    let pngBase64: String?
    let metadataTableServerId: String?
    let createdAtUnixMs: Int64
    let updatedAtUnixMs: Int64?

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidQuantity
        case invalidTimestamp
    }

    init(exporting reagent: CachedStoredReagent, resolvedStorageObjectID: String? = nil) throws {
        guard let created = PortableRecordValuesV1.milliseconds(reagent.createdAt),
              let updated = PortableRecordValuesV1.milliseconds(reagent.updatedAt) else {
            throw ValidationError.invalidTimestamp
        }
        id = reagent.clientID.uuidString.lowercased()
        sourceServerId = reagent.serverID.map(String.init)
        reagentId = reagent.reagentClientID?.uuidString.lowercased()
        reagentServerId = reagent.reagentServerID.map(String.init)
        reagentName = reagent.reagentName
        reagentUnit = reagent.reagentUnit
        storageObjectId = resolvedStorageObjectID
        storageObjectServerId = reagent.storageObjectServerID.map(String.init)
        storageObjectName = reagent.storageObjectName
        quantity = reagent.quantity
        currentQuantity = reagent.currentQuantity
        barcode = reagent.barcode
        expirationDate = reagent.expirationDate
        lowStockThreshold = reagent.lowStockThreshold
        molecularWeight = reagent.molecularWeight
        notes = reagent.notes
        shareable = reagent.shareable
        accessAll = reagent.accessAll
        accessUserServerIds = reagent.accessUsers.map(String.init)
        accessLabGroupServerIds = reagent.accessLabGroups.map(String.init)
        notifyOnLowStock = reagent.notifyOnLowStock
        pngBase64 = reagent.pngBase64
        metadataTableServerId = reagent.metadataTableServerID.map(String.init)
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
        let localIDs = [id] + [reagentId, storageObjectId].compactMap { $0 }
        let serverIDs = [sourceServerId, reagentServerId, storageObjectServerId, metadataTableServerId].compactMap { $0 }
            + accessUserServerIds + accessLabGroupServerIds
        guard localIDs.allSatisfy(PortableRecordValuesV1.isLocalID),
              serverIDs.allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
        let numbers = [quantity] + [currentQuantity, lowStockThreshold, molecularWeight].compactMap { $0 }
        guard numbers.allSatisfy(\.isFinite) else {
            throw ValidationError.invalidQuantity
        }
        guard [createdAtUnixMs, updatedAtUnixMs].compactMap({ $0 }).allSatisfy(PortableRecordValuesV1.timestampRange.contains) else {
            throw ValidationError.invalidTimestamp
        }
    }
}

nonisolated struct PortableReagentActionRecordV1: Codable, Equatable, Identifiable, PortableAuthoredRecordV1 {
    var createdByServerId: String?
    var createdByUsername: String?

    let id: String
    let sourceServerId: String?
    let storedReagentId: String
    let actionType: String
    let quantity: Double
    let notes: String?
    let sessionServerId: String?
    let stepServerId: String?
    let stepReagentServerId: String?
    let createdAtUnixMs: Int64

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidQuantity
        case invalidTimestamp
    }

    init(exporting action: CachedReagentAction) throws {
        guard let created = PortableRecordValuesV1.milliseconds(action.createdAt) else {
            throw ValidationError.invalidTimestamp
        }
        id = action.clientID.uuidString.lowercased()
        sourceServerId = action.serverID.map(String.init)
        storedReagentId = action.storedReagentClientID.uuidString.lowercased()
        actionType = action.actionType
        quantity = action.quantity
        notes = action.notes
        sessionServerId = action.sessionServerID.map(String.init)
        stepServerId = action.stepServerID.map(String.init)
        stepReagentServerId = action.stepReagentServerID.map(String.init)
        createdAtUnixMs = created
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        guard record.hasValidAuthor else { throw ValidationError.invalidIdentifier }
        return record
    }

    private func validate() throws {
        let serverIDs = [sourceServerId, sessionServerId, stepServerId, stepReagentServerId].compactMap { $0 }
        guard [id, storedReagentId].allSatisfy(PortableRecordValuesV1.isLocalID),
              serverIDs.allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
        guard quantity.isFinite else {
            throw ValidationError.invalidQuantity
        }
        guard PortableRecordValuesV1.timestampRange.contains(createdAtUnixMs) else {
            throw ValidationError.invalidTimestamp
        }
    }
}

nonisolated struct PortableStoredReagentAnnotationRecordV1: Codable, Equatable, Identifiable, PortableAuthoredRecordV1 {
    var createdByServerId: String?
    var createdByUsername: String?

    let id: String
    let sourceServerId: String
    let storedReagentId: String?
    let storedReagentServerId: String
    let folderServerId: String
    let folderName: String
    let text: String
    let type: String
    let scratched: Bool

    enum ValidationError: Error {
        case invalidIdentifier
    }

    static func localID(forServerID serverID: Int64) throws -> String {
        let text = String(serverID)
        guard PortableRecordValuesV1.isServerID(text) else { throw ValidationError.invalidIdentifier }
        return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:stored-reagent-annotation:\(text)")
    }

    init(exporting annotation: CachedStoredReagentAnnotation, resolvedStoredReagentID: String? = nil) throws {
        id = try Self.localID(forServerID: annotation.serverID)
        sourceServerId = String(annotation.serverID)
        storedReagentId = resolvedStoredReagentID
        storedReagentServerId = String(annotation.storedReagentServerID)
        folderServerId = String(annotation.folderServerID)
        folderName = annotation.folderName
        text = annotation.annotationText
        type = annotation.annotationType
        scratched = annotation.scratched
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
              storedReagentId.map(PortableRecordValuesV1.isLocalID) != false,
              [sourceServerId, storedReagentServerId, folderServerId].allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
    }
}

nonisolated struct PortableReagentSubscriptionRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String
    let storedReagentId: String?
    let storedReagentServerId: String
    let notifyOnLowStock: Bool
    let notifyOnExpiry: Bool

    enum ValidationError: Error {
        case invalidIdentifier
    }

    static func localID(forServerID serverID: Int64) throws -> String {
        let text = String(serverID)
        guard PortableRecordValuesV1.isServerID(text) else { throw ValidationError.invalidIdentifier }
        return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:reagent-subscription:\(text)")
    }

    init(exporting subscription: CachedReagentSubscription, resolvedStoredReagentID: String? = nil) throws {
        id = try Self.localID(forServerID: subscription.serverID)
        sourceServerId = String(subscription.serverID)
        storedReagentId = resolvedStoredReagentID
        storedReagentServerId = String(subscription.storedReagentServerID)
        notifyOnLowStock = subscription.notifyOnLowStock
        notifyOnExpiry = subscription.notifyOnExpiry
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    private func validate() throws {
        guard PortableRecordValuesV1.isLocalID(id),
              storedReagentId.map(PortableRecordValuesV1.isLocalID) != false,
              [sourceServerId, storedReagentServerId].allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }
    }
}
