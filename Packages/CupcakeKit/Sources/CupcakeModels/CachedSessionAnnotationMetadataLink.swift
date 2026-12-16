import Foundation
import SwiftData

@Model
public final class CachedSessionAnnotationMetadataLink {
    @Attribute(.unique) public var sessionAnnotationClientID: UUID
    public var metadataTableServerID: Int64

    public init(sessionAnnotationClientID: UUID, metadataTableServerID: Int64) {
        self.sessionAnnotationClientID = sessionAnnotationClientID
        self.metadataTableServerID = metadataTableServerID
    }
}
