import Foundation

public enum SystemNotificationTarget: Equatable, Sendable {
    case instrument(serverID: Int64)
    case storedReagent(serverID: Int64)
}

public struct SystemNotificationDTO: Decodable, Sendable, Identifiable, Equatable {
    public let id: String
    public let title: String
    public let message: String
    public let notificationType: String
    public let priority: String
    public let sender: Int64?
    public let isRead: Bool
    public let createdAt: String?
    public let relatedObjectType: String?
    public let objectId: Int64?

    public init(
        id: String,
        title: String,
        message: String,
        notificationType: String,
        priority: String = "normal",
        sender: Int64? = nil,
        isRead: Bool = false,
        createdAt: String? = nil,
        relatedObjectType: String? = nil,
        objectId: Int64? = nil
    ) {
        self.id = id
        self.title = title
        self.message = message
        self.notificationType = notificationType
        self.priority = priority
        self.sender = sender
        self.isRead = isRead
        self.createdAt = createdAt
        self.relatedObjectType = relatedObjectType
        self.objectId = objectId
    }

    enum CodingKeys: String, CodingKey {
        case id, title, message, notificationType, priority, sender, isRead, createdAt, relatedObjectType, objectId
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
        notificationType = try container.decodeIfPresent(String.self, forKey: .notificationType) ?? "system"
        priority = try container.decodeIfPresent(String.self, forKey: .priority) ?? "normal"
        sender = try container.decodeIfPresent(Int64.self, forKey: .sender)
        isRead = try container.decodeIfPresent(Bool.self, forKey: .isRead) ?? false
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
        relatedObjectType = try container.decodeIfPresent(String.self, forKey: .relatedObjectType)
        objectId = try container.decodeIfPresent(Int64.self, forKey: .objectId)
    }

    public var target: SystemNotificationTarget? {
        guard let objectId else { return nil }
        switch relatedObjectType {
        case "instrument": return .instrument(serverID: objectId)
        case "storedreagent": return .storedReagent(serverID: objectId)
        default: return nil
        }
    }

    public func markedRead() -> SystemNotificationDTO {
        SystemNotificationDTO(
            id: id, title: title, message: message, notificationType: notificationType, priority: priority,
            sender: sender, isRead: true, createdAt: createdAt, relatedObjectType: relatedObjectType, objectId: objectId
        )
    }

    public var createdDate: Date? {
        guard let createdAt else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: createdAt) ?? ISO8601DateFormatter().date(from: createdAt)
    }
}
