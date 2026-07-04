import Foundation
import SwiftData

@Model
public final class CachedReagentAction {
    @Attribute(.unique) public var clientID: UUID
    public var serverID: Int64?
    public var storedReagentClientID: UUID
    public var actionType: String
    public var quantity: Double
    public var notes: String?
    public var sessionServerID: Int64?
    public var stepServerID: Int64?
    public var stepReagentServerID: Int64?
    public var createdAt: Date

    public init(
        clientID: UUID = UUID(),
        serverID: Int64? = nil,
        storedReagentClientID: UUID,
        actionType: String,
        quantity: Double,
        notes: String? = nil,
        sessionServerID: Int64? = nil,
        stepServerID: Int64? = nil,
        stepReagentServerID: Int64? = nil,
        createdAt: Date = Date()
    ) {
        self.clientID = clientID
        self.serverID = serverID
        self.storedReagentClientID = storedReagentClientID
        self.actionType = actionType
        self.quantity = quantity
        self.notes = notes
        self.sessionServerID = sessionServerID
        self.stepServerID = stepServerID
        self.stepReagentServerID = stepReagentServerID
        self.createdAt = createdAt
    }
}
