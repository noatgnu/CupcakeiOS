import CupcakeModels
import Foundation

nonisolated struct PortableProtocolRecordV1: Codable, Equatable {
    struct Source: Codable, Equatable {
        let serverId: String?
        let ownerServerId: String?
        let editorServerIds: [String]?
        let viewerServerIds: [String]?
        var ownerUsername: String?
    }

    struct Section: Codable, Equatable {
        let id: String
        let sourceServerId: String?
        let description: String?
        let order: Int32
        let durationSeconds: Int32?
        let steps: [Step]

        init(exporting section: CachedProtocolSection) throws {
            id = section.clientID.uuidString.lowercased()
            sourceServerId = section.serverID.map(String.init)
            description = section.sectionDescription
            guard let order = Int32(exactly: section.order) else { throw ValidationError.invalidInteger }
            self.order = order
            durationSeconds = try PortableProtocolRecordV1.duration(section.sectionDuration)
            steps = try section.steps.map { try Step(exporting: $0) }
                .sorted { ($0.order, $0.id) < ($1.order, $1.id) }
        }
    }

    struct Step: Codable, Equatable {
        let id: String
        let sourceServerId: String?
        let description: String
        let order: Int32
        let durationSeconds: Int32?

        init(exporting step: CachedProtocolStep) throws {
            id = step.clientID.uuidString.lowercased()
            sourceServerId = step.serverID.map(String.init)
            description = step.stepDescription
            guard let order = Int32(exactly: step.order) else { throw ValidationError.invalidInteger }
            self.order = order
            durationSeconds = try PortableProtocolRecordV1.duration(step.stepDuration)
        }
    }

    let id: String
    let title: String
    let description: String?
    let enabled: Bool
    let isLocallyAuthored: Bool
    let createdAtUnixMs: Int64
    let updatedAtUnixMs: Int64
    var source: Source
    let sections: [Section]

    enum ValidationError: Error {
        case invalidIdentifier
        case duplicateIdentifier
        case invalidTimestamp
        case invalidInteger
    }

    init(exporting model: CachedProtocol) throws {
        id = model.clientID.uuidString.lowercased()
        title = model.protocolTitle
        description = model.protocolDescription
        enabled = model.enabled
        isLocallyAuthored = model.isLocallyAuthored
        guard let created = PortableRecordValuesV1.milliseconds(model.createdAt),
              let updated = PortableRecordValuesV1.milliseconds(model.updatedAt) else {
            throw ValidationError.invalidTimestamp
        }
        createdAtUnixMs = created
        updatedAtUnixMs = updated
        source = Source(
            serverId: model.serverID.map(String.init),
            ownerServerId: model.ownerServerID.map(String.init),
            editorServerIds: model.editorServerIDs.map(String.init),
            viewerServerIds: model.viewerServerIDs.map(String.init)
        )
        sections = try model.sections.map { try Section(exporting: $0) }
            .sorted { ($0.order, $0.id) < ($1.order, $1.id) }
        try validate()
    }

    static func decode(line: Data) throws -> Self {
        let record = try JSONDecoder().decode(Self.self, from: line)
        try record.validate()
        return record
    }

    private func validate() throws {
        guard PortableRecordValuesV1.timestampRange.contains(createdAtUnixMs),
              PortableRecordValuesV1.timestampRange.contains(updatedAtUnixMs) else {
            throw ValidationError.invalidTimestamp
        }
        guard PortableRecordValuesV1.isLocalID(id) else { throw ValidationError.invalidIdentifier }
        let ids = [source.serverId, source.ownerServerId].compactMap { $0 }
        guard ids.allSatisfy(PortableRecordValuesV1.isServerID),
              (source.editorServerIds ?? []).allSatisfy(PortableRecordValuesV1.isServerID),
              (source.viewerServerIds ?? []).allSatisfy(PortableRecordValuesV1.isServerID) else {
            throw ValidationError.invalidIdentifier
        }

        var sectionIDs: Set<String> = []
        var stepIDs: Set<String> = []
        for section in sections {
            try Self.validate(id: section.id, sourceID: section.sourceServerId, seen: &sectionIDs)
            for step in section.steps {
                try Self.validate(id: step.id, sourceID: step.sourceServerId, seen: &stepIDs)
            }
        }
    }

    private static func validate(id: String, sourceID: String?, seen: inout Set<String>) throws {
        guard PortableRecordValuesV1.isLocalID(id), sourceID.map(PortableRecordValuesV1.isServerID) != false else {
            throw ValidationError.invalidIdentifier
        }
        guard seen.insert(id).inserted else { throw ValidationError.duplicateIdentifier }
    }

    private static func duration(_ value: Int?) throws -> Int32? {
        guard let value else { return nil }
        guard let portable = Int32(exactly: value) else { throw ValidationError.invalidInteger }
        return portable
    }
}
