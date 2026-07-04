import CupcakeModels
import Foundation

nonisolated struct PortableProjectRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String?
    let name: String
    let description: String?
    let createdAtUnixMs: Int64
    let updatedAtUnixMs: Int64?

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidTimestamp
    }

    init(exporting project: CachedProject) throws {
        guard let created = PortableRecordValuesV1.milliseconds(project.createdAt),
              let updated = PortableRecordValuesV1.milliseconds(project.updatedAt) else {
            throw ValidationError.invalidTimestamp
        }
        id = project.clientID.uuidString.lowercased()
        sourceServerId = project.serverID.map(String.init)
        name = project.projectName
        description = project.projectDescription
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
              sourceServerId.map(PortableRecordValuesV1.isServerID) != false else {
            throw ValidationError.invalidIdentifier
        }
        guard [createdAtUnixMs, updatedAtUnixMs].compactMap({ $0 }).allSatisfy(PortableRecordValuesV1.timestampRange.contains) else {
            throw ValidationError.invalidTimestamp
        }
    }
}
