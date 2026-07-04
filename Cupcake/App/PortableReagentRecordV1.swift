import CupcakeModels
import Foundation

nonisolated struct PortableReagentRecordV1: Codable, Equatable {
    let id: String
    let sourceServerId: String?
    let name: String
    let unit: String
    let createdAtUnixMs: Int64?
    let updatedAtUnixMs: Int64?

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidTimestamp
    }

    init(exporting reagent: CachedReagent) throws {
        id = reagent.clientID.uuidString.lowercased()
        sourceServerId = reagent.serverID.map(String.init)
        name = reagent.name
        unit = reagent.unit
        guard let created = PortableRecordValuesV1.milliseconds(reagent.createdAt),
              let updated = PortableRecordValuesV1.milliseconds(reagent.updatedAt) else {
            throw ValidationError.invalidTimestamp
        }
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
        guard PortableRecordValuesV1.isLocalID(id), sourceServerId.map(PortableRecordValuesV1.isServerID) != false else {
            throw ValidationError.invalidIdentifier
        }
        guard [createdAtUnixMs, updatedAtUnixMs].compactMap({ $0 }).allSatisfy(PortableRecordValuesV1.timestampRange.contains) else {
            throw ValidationError.invalidTimestamp
        }
    }
}

nonisolated struct PortableStepReagentRecordV1: Codable, Equatable {
    let id: String
    let sourceServerId: String?
    let stepId: String
    let reagentId: String
    let quantity: Double
    let scalable: Bool
    let scalableFactor: Double

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidQuantity
    }

    init(exporting link: CachedStepReagent) throws {
        id = link.clientID.uuidString.lowercased()
        sourceServerId = link.serverID.map(String.init)
        stepId = link.stepClientID.uuidString.lowercased()
        reagentId = link.reagentClientID.uuidString.lowercased()
        quantity = link.quantity
        scalable = link.scalable
        scalableFactor = link.scalableFactor
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    private func validate() throws {
        guard [id, stepId, reagentId].allSatisfy(PortableRecordValuesV1.isLocalID),
              sourceServerId.map(PortableRecordValuesV1.isServerID) != false else {
            throw ValidationError.invalidIdentifier
        }
        guard quantity.isFinite, scalableFactor.isFinite else { throw ValidationError.invalidQuantity }
    }
}
