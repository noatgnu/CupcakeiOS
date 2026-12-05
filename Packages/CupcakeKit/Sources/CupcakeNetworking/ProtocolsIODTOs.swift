import Foundation

public struct ProtocolsIOAccountStatusDTO: Decodable, Sendable {
    public let connected: Bool
    public let username: String?
    public let name: String?
    public let connectedAt: String?
    public let lastUsedAt: String?
}

public struct ProtocolsIOConnectRequest: Encodable, Sendable {
    public var accessToken: String

    public init(accessToken: String) {
        self.accessToken = accessToken
    }
}

public struct ProtocolsIOPage<Item: Decodable & Sendable>: Decodable, Sendable {
    public let items: [Item]
    public let page: Int
    public let totalPages: Int
    public let totalResults: Int
    public let hasNext: Bool
}

public struct ProtocolsIOWorkspaceDTO: Decodable, Sendable {
    public let uri: String
    public let title: String
    public let description: String
}

public struct ProtocolsIOWorkspaceRefDTO: Decodable, Sendable {
    public let id: Int?
    public let title: String
}

public struct ProtocolsIOBrowseItemDTO: Decodable, Sendable {
    public let kind: String
    public let title: String
    public let guid: String?
    public let parentGuid: String?
    public let hasSubfolders: Bool?
    public let protocolID: Int64?
    public let uri: String?
    public let protocolType: String?
    public let importable: Bool?
    public let workspace: ProtocolsIOWorkspaceRefDTO?

    public var isFolder: Bool { kind == "folder" }

    public var rowKey: String {
        isFolder ? "folder:\(guid ?? title)" : "protocol:\(uri ?? String(protocolID ?? 0))"
    }

    private enum CodingKeys: String, CodingKey {
        case kind, title, guid, parentGuid, hasSubfolders
        case protocolID = "id"
        case uri, protocolType, importable, workspace
    }
}

public struct ImportProtocolFromAccountRequest: Encodable, Sendable {
    public var protocolReference: String

    private enum CodingKeys: String, CodingKey {
        case protocolReference = "protocol"
    }

    public init(protocolReference: String) {
        self.protocolReference = protocolReference
    }
}

public struct ProtocolsIOExportDTO: Decodable, Sendable, Identifiable {
    public let id: Int
    public let protocolID: Int64
    public let session: Int64?
    public let variationHash: String
    public let exportedBy: Int64?
    public let exportedByUsername: String?
    public let protocolsIoId: Int
    public let protocolsIoGuid: String
    public let protocolsIoUri: String
    public let protocolsIoUrl: String
    public let stepIds: [Int]
    public let exportedAt: String

    private enum CodingKeys: String, CodingKey {
        case id, session, variationHash, exportedBy, exportedByUsername
        case protocolID = "protocol"
        case protocolsIoId, protocolsIoGuid, protocolsIoUri, protocolsIoUrl
        case stepIds, exportedAt
    }
}

public struct ProtocolsIORunDTO: Decodable, Sendable, Identifiable {
    public let id: Int
    public let session: Int64
    public let protocolID: Int64
    public let protocolTitle: String
    public let protocolExport: ProtocolsIOExportDTO?
    public let exportedBy: Int64?
    public let exportedByUsername: String?
    public let recordId: Int
    public let recordGuid: String
    public let recordUrl: String
    public let itemId: Int
    public let title: String
    public let commentCount: Int
    public let createdAt: String
    public let exportedAt: String

    private enum CodingKeys: String, CodingKey {
        case id, session, protocolTitle, protocolExport, exportedBy, exportedByUsername
        case protocolID = "protocol"
        case recordId, recordGuid, recordUrl, itemId, title, commentCount, createdAt, exportedAt
    }
}

public struct ProtocolsIOSessionExportStatusEntryDTO: Decodable, Sendable, Identifiable {
    public let protocolID: Int64
    public let protocolTitle: String
    public let protocolExport: ProtocolsIOExportDTO?
    public let variedSteps: Int
    public let run: ProtocolsIORunDTO?
    public let runIsCurrent: Bool

    public var id: Int64 { protocolID }

    private enum CodingKeys: String, CodingKey {
        case protocolTitle, protocolExport, variedSteps, run, runIsCurrent
        case protocolID = "protocol"
    }
}

public struct ProtocolsIOExportQueuedResponse: Decodable, Sendable {
    public let taskId: String
    public let message: String
}

public struct ProtocolsIOExportProtocolRequest: Encodable, Sendable {
    public var target: String
    public var scalingFactor: Double

    public init(target: String, scalingFactor: Double = 1.0) {
        self.target = target
        self.scalingFactor = scalingFactor
    }
}

public struct ProtocolsIOExportSessionRequest: Encodable, Sendable {
    public var protocols: [Int64]?
    public var newRuns: Bool
    public var folder: String?
    public var sessionUrl: String?

    public init(protocols: [Int64]? = nil, newRuns: Bool = false, folder: String? = nil, sessionUrl: String? = nil) {
        self.protocols = protocols
        self.newRuns = newRuns
        self.folder = folder
        self.sessionUrl = sessionUrl
    }
}
