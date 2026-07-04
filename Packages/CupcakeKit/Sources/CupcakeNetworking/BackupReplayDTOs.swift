import Foundation

public enum BackupCrossAccountReplayPolicy: String, Sendable, Equatable {
    case blocked
    case adminApproval = "admin_approval"
}

public struct PublicSiteConfigReplayDTO: Decodable, Sendable, Equatable {
    public let backupCrossAccountReplay: String?

    public var policy: BackupCrossAccountReplayPolicy {
        backupCrossAccountReplay.flatMap(BackupCrossAccountReplayPolicy.init(rawValue:)) ?? .blocked
    }
}

public struct BackupReplayRequestDTO: Decodable, Sendable, Equatable, Identifiable {
    public let id: Int64
    public let status: String
    public let operationIds: [String]
    public let sourceUsername: String
    public let decisionNote: String
    public let decidedByUsername: String?
    public let expiresAt: String?

    public init(
        id: Int64,
        status: String,
        operationIds: [String],
        sourceUsername: String,
        decisionNote: String = "",
        decidedByUsername: String? = nil,
        expiresAt: String? = nil
    ) {
        self.id = id
        self.status = status
        self.operationIds = operationIds
        self.sourceUsername = sourceUsername
        self.decisionNote = decisionNote
        self.decidedByUsername = decidedByUsername
        self.expiresAt = expiresAt
    }

    public var replayStatus: BackupReplayRequestStatus {
        BackupReplayRequestStatus(rawValue: status) ?? .pending
    }
}

public enum BackupReplayRequestStatus: String, Sendable, Equatable {
    case pending
    case approved
    case denied
    case expired
    case used
}

public struct DeletedResourceDTO: Decodable, Sendable, Equatable {
    public let type: String
    public let id: Int64
    public let deletedAt: String
    public let deletedBy: String?

    public var deletedDate: Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: deletedAt) ?? ISO8601DateFormatter().date(from: deletedAt)
    }
}

public struct ResourceAvailabilityDTO: Decodable, Sendable, Equatable {
    public let type: String
    public let id: Int64
    public let status: String
    public let canChange: Bool
    public let deletedAt: String?
    public let deletedBy: String?
    public let ownerId: Int64?

    public init(
        type: String,
        id: Int64,
        status: String,
        canChange: Bool,
        deletedAt: String? = nil,
        deletedBy: String? = nil,
        ownerId: Int64? = nil
    ) {
        self.type = type
        self.id = id
        self.status = status
        self.canChange = canChange
        self.deletedAt = deletedAt
        self.deletedBy = deletedBy
        self.ownerId = ownerId
    }

    public var isAvailable: Bool { status == "available" }
    public var isDeleted: Bool { status == "deleted" }

    public var deletedDate: Date? {
        guard let deletedAt else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: deletedAt) ?? ISO8601DateFormatter().date(from: deletedAt)
    }
}

public struct ResourceAvailabilityResponse: Decodable, Sendable {
    public let results: [ResourceAvailabilityDTO]
}

public struct DeletedResourceLookupResponse: Decodable, Sendable {
    public let results: [DeletedResourceDTO]
}
