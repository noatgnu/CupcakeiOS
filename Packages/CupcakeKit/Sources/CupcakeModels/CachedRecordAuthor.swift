import Foundation
import SwiftData

public enum RecordAuthorKind: String, CaseIterable, Sendable {
    case stepAnnotation = "step_annotation"
    case sessionAnnotation = "session_annotation"
    case storedReagentAnnotation = "stored_reagent_annotation"
    case reagentAction = "reagent_action"
    case timeKeeper = "time_keeper"
    case instrumentUsage = "instrument_usage"
    case session
    case protocolModel = "protocol"
    case annotationFolder = "annotation_folder"
    case folderAnnotation = "folder_annotation"
}

@Model
public final class CachedRecordAuthor {
    @Attribute(.unique) public var key: String
    public var kind: String
    public var recordServerID: Int64
    public var authorServerID: Int64?
    public var authorUsername: String?

    public init(kind: RecordAuthorKind, recordServerID: Int64, authorServerID: Int64?, authorUsername: String?) {
        self.key = Self.key(kind, recordServerID)
        self.kind = kind.rawValue
        self.recordServerID = recordServerID
        self.authorServerID = authorServerID
        self.authorUsername = authorUsername
    }

    public static func key(_ kind: RecordAuthorKind, _ recordServerID: Int64) -> String {
        "\(kind.rawValue):\(recordServerID)"
    }
}

public extension ModelContext {
    func recordAuthor(_ kind: RecordAuthorKind, serverID: Int64) -> CachedRecordAuthor? {
        let key = CachedRecordAuthor.key(kind, serverID)
        return try? fetch(FetchDescriptor<CachedRecordAuthor>(predicate: #Predicate { $0.key == key })).first
    }

    func recordAuthors(_ kind: RecordAuthorKind) -> [Int64: CachedRecordAuthor] {
        let raw = kind.rawValue
        let rows = (try? fetch(FetchDescriptor<CachedRecordAuthor>(predicate: #Predicate { $0.kind == raw }))) ?? []
        return Dictionary(rows.map { ($0.recordServerID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func setRecordAuthor(_ kind: RecordAuthorKind, serverID: Int64, authorServerID: Int64?, authorUsername: String?) {
        guard authorServerID != nil || authorUsername != nil else { return }
        if let existing = recordAuthor(kind, serverID: serverID) {
            existing.authorServerID = authorServerID
            existing.authorUsername = authorUsername
        } else {
            insert(CachedRecordAuthor(kind: kind, recordServerID: serverID, authorServerID: authorServerID, authorUsername: authorUsername))
        }
    }
}
