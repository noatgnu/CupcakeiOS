import SwiftUI

struct RestoredReadOnlyNotice: View {
    let kind: String

    @Environment(AppSession.self) private var appSession

    var body: some View {
        if appSession.locksServerRecords {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("From backup")
                        .font(.subheadline.weight(.semibold))
                    Text("This \(kind) came from the server, so it is read-only in this restored copy. Anything you add here stays editable and can be sent to the server from Backups.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "lock.doc")
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("restoredReadOnlyNotice")
        }
    }
}
