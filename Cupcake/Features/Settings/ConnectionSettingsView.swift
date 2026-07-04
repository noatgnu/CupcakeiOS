import CupcakeModels
import CupcakeSync
import SwiftUI

struct ConnectionSettingsView: View {
    @Environment(AppSession.self) private var appSession
    @State private var rejected: [RejectedOutboxEntry] = []
    @State private var pendingDiscard: RejectedOutboxEntry?

    var body: some View {
        Form {
            Section("Connection") {
                Toggle(
                    "Work Offline",
                    isOn: Binding(
                        get: { appSession.isForceOffline },
                        set: { newValue in Task { await appSession.setForceOffline(newValue) } }
                    )
                )
                .accessibilityIdentifier("forceOfflineToggle")
            }
            Section {
                Text(
                    appSession.isForceOffline
                        ? "Cupcake will not attempt any network requests. Content you create or edit queues locally and syncs automatically once you turn this off."
                        : "Turn this on to deliberately work offline, even with a live connection available. Anything you create while offline queues and syncs once you turn it back off."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if !rejected.isEmpty {
                Section {
                    ForEach(rejected) { entry in
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Couldn't sync \(label(for: entry))")
                                .font(.body.weight(.medium))
                            if !entry.reason.isEmpty {
                                Text(entry.reason)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            HStack {
                                Button("Retry") { Task { await retry(entry.id) } }
                                    .accessibilityIdentifier("retryRejectedChange_\(entry.id.uuidString)")
                                Button("Discard", role: .destructive) { pendingDiscard = entry }
                                    .accessibilityIdentifier("discardRejectedChange_\(entry.id.uuidString)")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 2)
                        .accessibilityIdentifier("rejectedChangeRow_\(entry.id.uuidString)")
                    }
                    if rejected.count > 1 {
                        Button("Retry All") { Task { await retryAll() } }
                            .accessibilityIdentifier("retryAllRejectedChanges")
                    }
                } header: {
                    Text("Changes the Server Rejected")
                } footer: {
                    Text("These changes are kept on this device but are no longer sent automatically. Retry after fixing the cause, or discard the upload.")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Connection")
        .task { await reload() }
        .confirmationDialog(
            "Discard this change?",
            isPresented: Binding(get: { pendingDiscard != nil }, set: { if !$0 { pendingDiscard = nil } }),
            presenting: pendingDiscard
        ) { entry in
            Button("Discard Upload", role: .destructive) { Task { await discard(entry.id) } }
        } message: { _ in
            Text("The record stays on this device, but this change will not be sent to the server.")
        }
    }

    private func label(for entry: RejectedOutboxEntry) -> String {
        OutboxOperationType(rawValue: entry.operationType)?.pushDisplayLabel ?? "change"
    }

    private func reload() async {
        rejected = (try? await appSession.makeSyncServices().outboxSync.rejectedEntries()) ?? []
    }

    private func retry(_ id: UUID) async {
        try? await appSession.makeSyncServices().outboxSync.retry(entryID: id)
        await appSession.replayOutbox()
        await reload()
    }

    private func retryAll() async {
        try? await appSession.makeSyncServices().outboxSync.retryAllRejected()
        await appSession.replayOutbox()
        await reload()
    }

    private func discard(_ id: UUID) async {
        try? await appSession.makeSyncServices().outboxSync.discard(entryID: id)
        await reload()
    }
}
