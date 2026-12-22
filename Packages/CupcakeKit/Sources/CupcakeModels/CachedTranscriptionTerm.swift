import Foundation
import SwiftData

public enum TranscriptionTermScope: String, Codable, Sendable, CaseIterable {
    case global
    case project
    case `protocol`
}

@Model
public final class CachedTranscriptionTerm {
    @Attribute(.unique) public var clientID: UUID
    public var serverID: Int64?
    public var text: String
    public var spokenForm: String
    public var scopeRaw: String
    public var projectClientID: UUID?
    public var projectServerID: Int64?
    public var protocolClientID: UUID?
    public var protocolServerID: Int64?
    public var canEdit: Bool
    public var pendingDeletion: Bool
    public var pendingUpdate: Bool
    public var createdAt: Date

    public var scope: TranscriptionTermScope {
        get { TranscriptionTermScope(rawValue: scopeRaw) ?? .global }
        set { scopeRaw = newValue.rawValue }
    }

    public init(
        clientID: UUID = UUID(),
        serverID: Int64? = nil,
        text: String,
        spokenForm: String = "",
        scope: TranscriptionTermScope,
        projectClientID: UUID? = nil,
        projectServerID: Int64? = nil,
        protocolClientID: UUID? = nil,
        protocolServerID: Int64? = nil,
        canEdit: Bool = true,
        pendingDeletion: Bool = false,
        pendingUpdate: Bool = false,
        createdAt: Date = Date()
    ) {
        self.clientID = clientID
        self.serverID = serverID
        self.text = text
        self.spokenForm = spokenForm
        self.scopeRaw = scope.rawValue
        self.projectClientID = projectClientID
        self.projectServerID = projectServerID
        self.protocolClientID = protocolClientID
        self.protocolServerID = protocolServerID
        self.canEdit = canEdit
        self.pendingDeletion = pendingDeletion
        self.pendingUpdate = pendingUpdate
        self.createdAt = createdAt
    }
}
