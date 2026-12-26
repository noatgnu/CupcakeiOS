import Foundation
import SwiftData

@Model
public final class CachedInstrumentJobNote {
    @Attribute(.unique) public var clientID: UUID
    public var serverID: Int64?
    public var annotationServerID: Int64?
    public var instrumentJobClientID: UUID
    public var annotationText: String
    public var annotationType: String
    public var role: String
    public var order: Int
    public var authorUsername: String?
    public var transcription: String?
    public var language: String?
    public var translation: String?
    public var transcribed: Bool
    public var pendingFileName: String?
    public var hasFile: Bool
    public var scratched: Bool
    public var canEdit: Bool
    public var canDelete: Bool
    public var createdAt: String

    public init(
        clientID: UUID = UUID(),
        serverID: Int64? = nil,
        annotationServerID: Int64? = nil,
        instrumentJobClientID: UUID,
        annotationText: String,
        annotationType: String = "text",
        role: String = "user",
        order: Int = 0,
        authorUsername: String? = nil,
        transcription: String? = nil,
        language: String? = nil,
        translation: String? = nil,
        transcribed: Bool = false,
        pendingFileName: String? = nil,
        hasFile: Bool = false,
        scratched: Bool = false,
        canEdit: Bool = true,
        canDelete: Bool = true,
        createdAt: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.clientID = clientID
        self.serverID = serverID
        self.annotationServerID = annotationServerID
        self.instrumentJobClientID = instrumentJobClientID
        self.annotationText = annotationText
        self.annotationType = annotationType
        self.role = role
        self.order = order
        self.authorUsername = authorUsername
        self.transcription = transcription
        self.language = language
        self.translation = translation
        self.transcribed = transcribed
        self.pendingFileName = pendingFileName
        self.hasFile = hasFile
        self.scratched = scratched
        self.canEdit = canEdit
        self.canDelete = canDelete
        self.createdAt = createdAt
    }
}
