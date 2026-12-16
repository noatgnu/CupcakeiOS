import CupcakeModels
import Foundation

nonisolated protocol PortableAuthoredRecordV1 {
    var createdByServerId: String? { get set }
    var createdByUsername: String? { get set }
}

nonisolated extension PortableAuthoredRecordV1 {
    func authored(by author: CachedRecordAuthor?) -> Self {
        guard let author else { return self }
        var copy = self
        copy.createdByServerId = author.authorServerID.map(String.init)
        copy.createdByUsername = author.authorUsername
        return copy
    }

    var hasValidAuthor: Bool {
        createdByServerId.map(PortableRecordValuesV1.isServerID) != false
    }
}
