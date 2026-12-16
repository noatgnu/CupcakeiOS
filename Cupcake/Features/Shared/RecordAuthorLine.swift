import CupcakeModels
import SwiftData
import SwiftUI

struct RecordAuthorLine: View {
    let kind: RecordAuthorKind
    let serverID: Int64?

    @Environment(AppSession.self) private var appSession
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        if appSession.locksServerRecords,
           let serverID,
           let name = Self.displayName(modelContext.recordAuthor(kind, serverID: serverID)) {
            Label("Added by \(name)", systemImage: "person.crop.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("recordAuthorLine")
        }
    }

    static func displayName(_ author: CachedRecordAuthor?) -> String? {
        guard let author else { return nil }
        if let username = author.authorUsername, !username.isEmpty { return username }
        return author.authorServerID.map { "user #\($0)" }
    }
}
