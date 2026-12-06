import Foundation
import SwiftData

@Model
public final class CachedFavouriteMetadataOption {
    @Attribute(.unique) public var clientID: UUID
    public var serverID: Int64?
    public var name: String
    public var type: String
    public var value: String?
    public var displayValue: String?
    public var userID: Int64?
    public var userUsername: String?
    public var labGroupID: Int64?
    public var labGroupName: String?
    public var isGlobal: Bool
    public var pendingDeletion: Bool

    public init(
        clientID: UUID = UUID(),
        serverID: Int64? = nil,
        name: String,
        type: String,
        value: String? = nil,
        displayValue: String? = nil,
        userID: Int64? = nil,
        userUsername: String? = nil,
        labGroupID: Int64? = nil,
        labGroupName: String? = nil,
        isGlobal: Bool = false,
        pendingDeletion: Bool = false
    ) {
        self.clientID = clientID
        self.serverID = serverID
        self.name = name
        self.type = type
        self.value = value
        self.displayValue = displayValue
        self.userID = userID
        self.userUsername = userUsername
        self.labGroupID = labGroupID
        self.labGroupName = labGroupName
        self.isGlobal = isGlobal
        self.pendingDeletion = pendingDeletion
    }
}
