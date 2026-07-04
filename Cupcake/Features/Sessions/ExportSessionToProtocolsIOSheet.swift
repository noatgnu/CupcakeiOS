import CupcakeNetworking
import CupcakeSync
import SwiftUI

struct ExportSessionToProtocolsIOSheet: View {
    let sessionServerID: Int64

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss

    @State private var entries: [ProtocolsIOSessionExportStatusEntryDTO] = []
    @State private var selectedProtocolIDs: Set<Int64> = []
    @State private var newRuns = false
    @State private var isLoading = true
    @State private var isExporting = false
    @State private var errorMessage: String?
    @State private var queuedMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if isLoading {
                    ProgressView()
                } else if entries.isEmpty {
                    Text("This session has no protocols to export.")
                        .foregroundStyle(.secondary)
                } else {
                    Section("Protocols") {
                        ForEach(entries) { entry in
                            statusRow(entry)
                        }
                    }
                    Section {
                        Toggle("Create new runs", isOn: $newRuns)
                            .accessibilityIdentifier("protocolsIOSessionExportNewRunsToggle")
                    } footer: {
                        Text("Off updates the run you already exported, when you exported one before.")
                    }
                }
                if let queuedMessage {
                    Section {
                        Text(queuedMessage)
                            .foregroundStyle(.secondary)
                    }
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Export to protocols.io")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await export() }
                    } label: {
                        if isExporting {
                            ProgressView()
                        } else {
                            Text("Export")
                        }
                    }
                    .disabled(selectedProtocolIDs.isEmpty || isExporting)
                    .accessibilityIdentifier("queueSessionProtocolsIOExportButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
        #endif
        .task { await loadStatus() }
    }

    @ViewBuilder
    private func statusRow(_ entry: ProtocolsIOSessionExportStatusEntryDTO) -> some View {
        Button {
            if selectedProtocolIDs.contains(entry.protocolID) {
                selectedProtocolIDs.remove(entry.protocolID)
            } else {
                selectedProtocolIDs.insert(entry.protocolID)
            }
        } label: {
            HStack {
                Image(systemName: selectedProtocolIDs.contains(entry.protocolID) ? "checkmark.circle.fill" : "circle")
                VStack(alignment: .leading) {
                    Text(entry.protocolTitle)
                    Text(statusDescription(entry))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("protocolsIOSessionExportRow_\(entry.protocolTitle)")
    }

    private func statusDescription(_ entry: ProtocolsIOSessionExportStatusEntryDTO) -> String {
        if entry.run != nil {
            return entry.runIsCurrent
                ? "Already exported, up to date (\(entry.variedSteps) step(s) varied)"
                : "Already exported, out of date (\(entry.variedSteps) step(s) varied since)"
        }
        if entry.protocolExport != nil {
            return "Protocol exported, no run yet (\(entry.variedSteps) step(s) varied)"
        }
        return "Not exported to protocols.io yet — export the protocol first"
    }

    private func loadStatus() async {
        isLoading = true
        defer { isLoading = false }
        do {
            entries = try await appSession.makeSyncServices().protocolsIOExportSync.fetchSessionStatus(sessionServerID: sessionServerID)
            selectedProtocolIDs = Set(entries.filter { $0.protocolExport != nil || $0.run != nil }.map(\.protocolID))
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func export() async {
        isExporting = true
        errorMessage = nil
        defer { isExporting = false }
        do {
            let taskID = try await appSession.makeSyncServices().protocolsIOExportSync.exportSession(
                sessionServerID: sessionServerID,
                protocolIDs: Array(selectedProtocolIDs),
                newRuns: newRuns
            )
            queuedMessage = "Export queued (task \(taskID.prefix(8))…). Check Async Tasks for progress."
        } catch {
            errorMessage = error.userFacingMessage
        }
    }
}
