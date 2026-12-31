public struct SessionAnnotationDTO: Decodable, Sendable {
    public let id: Int64
    public let session: Int64
    public let annotation: Int64?
    public let annotationText: String
    public let annotationType: String
    public let order: Int
    public let scratched: Bool
    public let fileUrl: String?
    public let transcription: String?
    public let language: String?
    public let translation: String?
    public let createdAt: String
    public let annotationOwner: Int64?
    public let annotationOwnerUsername: String?
    public let metadataTableId: Int64?
    public let metadataTableName: String?

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int64.self, forKey: .id)
        session = try container.decode(Int64.self, forKey: .session)
        annotation = try container.decodeIfPresent(Int64.self, forKey: .annotation)
        annotationText = try container.decode(String.self, forKey: .annotationText)
        annotationType = try container.decode(String.self, forKey: .annotationType)
        order = try container.decode(Int.self, forKey: .order)
        scratched = try container.decodeIfPresent(Bool.self, forKey: .scratched) ?? false
        fileUrl = try container.decodeIfPresent(String.self, forKey: .fileUrl)
        transcription = try container.decodeIfPresent(String.self, forKey: .transcription)
        language = try container.decodeIfPresent(String.self, forKey: .language)
        translation = try container.decodeIfPresent(String.self, forKey: .translation)
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt) ?? ""
        annotationOwner = try container.decodeIfPresent(Int64.self, forKey: .annotationOwner)
        annotationOwnerUsername = try container.decodeIfPresent(String.self, forKey: .annotationOwnerUsername)
        metadataTableId = try container.decodeIfPresent(Int64.self, forKey: .metadataTableId)
        metadataTableName = try container.decodeIfPresent(String.self, forKey: .metadataTableName)
    }

    private enum CodingKeys: String, CodingKey {
        case id, session, annotation, annotationText, annotationType, order, scratched, fileUrl
        case transcription, language, translation, createdAt, annotationOwner, annotationOwnerUsername
        case metadataTableId, metadataTableName
    }
}

public struct UpdateSessionAnnotationTranscriptionRequest: Encodable, Sendable {
    public var transcription: String?
    public var language: String?
    public var translation: String?

    public init(transcription: String?, language: String?, translation: String?) {
        self.transcription = transcription
        self.language = language
        self.translation = translation
    }
}

public struct UpdateAnnotationScratchedRequest: Encodable, Sendable {
    public var scratched: Bool

    public init(scratched: Bool) {
        self.scratched = scratched
    }
}

public struct CreateSessionTextAnnotationRequest: Encodable, Sendable {
    public struct AnnotationData: Encodable, Sendable {
        public let annotation: String
        public let annotationType: String
        public let autoTranscribe: Bool
    }

    public let session: Int64
    public let order: Int
    public let annotationData: AnnotationData

    public init(session: Int64, text: String, order: Int) {
        self.session = session
        self.order = order
        self.annotationData = AnnotationData(annotation: text, annotationType: "text", autoTranscribe: false)
    }
}

public struct AddSessionAnnotationColumnRequest: Encodable, Sendable {
    public let name: String
    public let type: String
    public let value: String

    public init(name: String, type: String = "characteristics", value: String) {
        self.name = name
        self.type = type
        self.value = value
    }
}

public struct SessionAnnotationColumnAddedResponse: Decodable, Sendable {
    public let column: MetadataColumnDTO
}

public struct SessionAnnotationColumnValueRequest: Encodable, Sendable {
    public let value: String

    public init(value: String) {
        self.value = value
    }
}

public struct SessionAnnotationMessageResponse: Decodable, Sendable {
    public let message: String?
}
