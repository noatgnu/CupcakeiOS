import Foundation

public struct TranscriptionTermDTO: Decodable, Sendable, Identifiable {
    public let id: Int64
    public let text: String
    public let spokenForm: String?
    public let scope: String
    public let project: Int64?
    public let `protocol`: Int64?
    public let canEdit: Bool?
    public let createdAt: String?

    public init(
        id: Int64,
        text: String,
        spokenForm: String? = nil,
        scope: String,
        project: Int64? = nil,
        protocol protocolID: Int64? = nil,
        canEdit: Bool? = nil,
        createdAt: String? = nil
    ) {
        self.id = id
        self.text = text
        self.spokenForm = spokenForm
        self.scope = scope
        self.project = project
        self.protocol = protocolID
        self.canEdit = canEdit
        self.createdAt = createdAt
    }
}

public struct CreateTranscriptionTermRequest: Encodable, Sendable {
    public var text: String
    public var spokenForm: String
    public var scope: String
    public var project: Int64?
    public var `protocol`: Int64?

    public init(text: String, spokenForm: String, scope: String, project: Int64?, protocol protocolID: Int64?) {
        self.text = text
        self.spokenForm = spokenForm
        self.scope = scope
        self.project = project
        self.protocol = protocolID
    }
}

public struct UpdateTranscriptionTermRequest: Encodable, Sendable {
    public var text: String
    public var spokenForm: String

    public init(text: String, spokenForm: String) {
        self.text = text
        self.spokenForm = spokenForm
    }
}
