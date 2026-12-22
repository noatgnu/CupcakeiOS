import CupcakeModels
import Foundation

nonisolated struct PortableSessionRecordV1: Codable, Equatable {
    struct Source: Codable, Equatable {
        let serverId: String?
        let uniqueId: String?
        let protocolServerIds: [String]
        let projectServerIds: [String]?
        let ownerServerId: String?
        let editorServerIds: [String]?
        let viewerServerIds: [String]?
        var ownerUsername: String?
    }

    let id: String
    let name: String?
    let enabled: Bool
    let isRunning: Bool?
    let isLocallyAuthored: Bool?
    let status: String
    let createdAtUnixMs: Int64
    let protocolIds: [String]
    let completedStepIds: [String]?
    let completedStepReagentIds: [String]?
    var source: Source

    enum ValidationError: Error {
        case invalidIdentifier
        case invalidTimestamp
    }

    init(
        exporting session: CachedSession,
        resolvedProtocols: [UUID] = [],
        completedStepIDs: [String] = [],
        completedStepReagentIDs: [String] = []
    ) throws {
        guard let milliseconds = PortableRecordValuesV1.milliseconds(session.createdAt) else {
            throw ValidationError.invalidTimestamp
        }
        let protocols = session.protocolClientIDs.isEmpty
            ? session.primaryProtocolClientID.map { [$0] } ?? []
            : session.protocolClientIDs

        id = session.clientID.uuidString.lowercased()
        name = session.name
        enabled = session.enabled
        isRunning = session.isRunning
        isLocallyAuthored = nil
        status = session.status
        createdAtUnixMs = milliseconds
        var seen = Set(protocols)
        protocolIds = (protocols + resolvedProtocols.filter { seen.insert($0).inserted })
            .map { $0.uuidString.lowercased() }
        let normalizedSteps = Array(Set(completedStepIDs.map { $0.lowercased() })).sorted()
        let normalizedReagents = Array(Set(completedStepReagentIDs.map { $0.lowercased() })).sorted()
        completedStepIds = normalizedSteps.isEmpty ? nil : normalizedSteps
        completedStepReagentIds = normalizedReagents.isEmpty ? nil : normalizedReagents
        source = Source(
            serverId: session.serverID.map(String.init),
            uniqueId: session.uniqueID,
            protocolServerIds: session.protocolServerIDs.map(String.init),
            projectServerIds: session.projectServerIDs?.map(String.init),
            ownerServerId: session.ownerServerID.map(String.init),
            editorServerIds: session.editorServerIDs.map(String.init),
            viewerServerIds: session.viewerServerIDs.map(String.init)
        )
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    private func validate() throws {
        guard PortableRecordValuesV1.timestampRange.contains(createdAtUnixMs) else {
            throw ValidationError.invalidTimestamp
        }
        guard ([id] + protocolIds + (completedStepIds ?? []) + (completedStepReagentIds ?? []))
            .allSatisfy(PortableRecordValuesV1.isLocalID) else {
            throw ValidationError.invalidIdentifier
        }

        let sourceIDs = [source.serverId, source.ownerServerId].compactMap { $0 }
            + source.protocolServerIds + (source.projectServerIds ?? [])
            + (source.editorServerIds ?? []) + (source.viewerServerIds ?? [])
        guard sourceIDs.allSatisfy(PortableRecordValuesV1.isServerID) else { throw ValidationError.invalidIdentifier }
    }
}
