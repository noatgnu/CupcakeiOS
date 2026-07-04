import CupcakeModels
import Foundation

nonisolated struct PortableLabGroupRecordV1: Codable, Equatable, Identifiable {
    let id: String
    let sourceServerId: String
    let name: String
    let description: String?
    let parentGroupId: String?
    let parentGroupServerId: String?
    let parentGroupName: String?
    let fullPathNames: [String]?
    let creatorServerId: String?
    let creatorName: String?
    let isActive: Bool
    let allowMemberInvites: Bool
    let allowProcessJobs: Bool
    let memberCount: Int32
    let subGroupsCount: Int32
    let isCreator: Bool
    let isMember: Bool
    let canInvite: Bool
    let canManage: Bool
    let canProcessJobs: Bool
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
        return PortableRecordValuesV1.version3UUID(for: "cupcake:portable:v1:lab-group:\(text)")
    }

    init(exporting group: CachedLabGroup, resolvedParentID: String? = nil) throws {
        guard let created = PortableRecordValuesV1.milliseconds(group.createdAt),
              let updated = PortableRecordValuesV1.milliseconds(group.updatedAt) else {
            throw ValidationError.invalidTimestamp
        }
        guard let members = Int32(exactly: group.memberCount),
              let subGroups = Int32(exactly: group.subGroupsCount),
              members >= 0, subGroups >= 0 else {
            throw ValidationError.invalidCount
        }
        id = try Self.localID(forServerID: group.serverID)
        sourceServerId = String(group.serverID)
        name = group.name
        description = group.groupDescription
        parentGroupId = resolvedParentID
        parentGroupServerId = group.parentGroupServerID.map(String.init)
        parentGroupName = group.fullPathNames.dropLast().last
        fullPathNames = group.fullPathNames
        creatorServerId = group.creatorServerID.map(String.init)
        creatorName = group.creatorName
        isActive = group.isActive
        allowMemberInvites = group.allowMemberInvites
        allowProcessJobs = group.allowProcessJobs
        memberCount = members
        subGroupsCount = subGroups
        isCreator = group.isCreator
        isMember = group.isMember
        canInvite = group.canInvite
        canManage = group.canManage
        canProcessJobs = group.canProcessJobs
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
              parentGroupId.map(PortableRecordValuesV1.isLocalID) != false,
              PortableRecordValuesV1.isServerID(sourceServerId),
              parentGroupServerId.map(PortableRecordValuesV1.isServerID) != false,
              creatorServerId.map(PortableRecordValuesV1.isServerID) != false else {
            throw ValidationError.invalidIdentifier
        }
        guard memberCount >= 0, subGroupsCount >= 0 else {
            throw ValidationError.invalidCount
        }
        guard [createdAtUnixMs, updatedAtUnixMs].compactMap({ $0 }).allSatisfy(PortableRecordValuesV1.timestampRange.contains) else {
            throw ValidationError.invalidTimestamp
        }
    }
}
