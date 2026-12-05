import CupcakeNetworking
import CupcakeSync
import SwiftUI

struct ExportProtocolToProtocolsIOSheet: View {
    let protocolServerID: Int64

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss

    @State private var target = ""
    @State private var scalingFactor = "1"
    @State private var isExporting = false
    @State private var errorMessage: String?
    @State private var queuedMessage: String?
    @State private var pastExports: [ProtocolsIOExportDTO] = []

    var body: some View {
        NavigationStack {
            Form {
                Section("Target") {
                    TextField("Address, URI or GUID", text: $target)
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("protocolsIOExportTargetField")
                    TextField("Scaling factor", text: $scalingFactor)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                        .accessibilityIdentifier("protocolsIOExportScalingFactorField")
                    Text("The existing protocols.io protocol to write this protocol's steps into.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
                if !pastExports.isEmpty {
                    Section("Previous Exports") {
                        ForEach(pastExports) { export in
                            VStack(alignment: .leading) {
                                Text(export.protocolsIoUrl)
                                    .font(.caption)
                                Text(export.exportedAt)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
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
                    .disabled(target.trimmingCharacters(in: .whitespaces).isEmpty || isExporting)
                    .accessibilityIdentifier("queueProtocolsIOExportButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #endif
        .task { await loadPastExports() }
    }

    private func loadPastExports() async {
        pastExports = (try? await appSession.makeSyncServices().protocolsIOExportSync.fetchExports(protocolServerID: protocolServerID)) ?? []
    }

    private func export() async {
        isExporting = true
        errorMessage = nil
        defer { isExporting = false }
        do {
            let taskID = try await appSession.makeSyncServices().protocolsIOExportSync.exportProtocol(
                protocolServerID: protocolServerID,
                target: target,
                scalingFactor: Double(scalingFactor) ?? 1.0
            )
            queuedMessage = "Export queued (task \(taskID.prefix(8))…). Check Async Tasks for progress."
        } catch {
            errorMessage = error.userFacingMessage
        }
    }
}
