import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import SwiftData
import SwiftUI

struct BindBarcodeToReagentSheet: View {
    let barcode: String
    let onBound: (CachedStoredReagent) -> Void

    @Environment(AppSession.self) private var appSession
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<CachedStoredReagent> { $0.missingSince == nil }) private var storedReagents: [CachedStoredReagent]

    @State private var searchText = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var filteredReagents: [CachedStoredReagent] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return storedReagents
            .filter { appSession.isEditableInContext(serverID: $0.serverID) }
            .filter { reagent in
                guard !query.isEmpty else { return true }
                return (reagent.reagentName?.localizedCaseInsensitiveContains(query) == true)
                    || (reagent.storageObjectName?.localizedCaseInsensitiveContains(query) == true)
                    || (reagent.barcode?.localizedCaseInsensitiveContains(query) == true)
            }
            .sorted { ($0.reagentName ?? "") < ($1.reagentName ?? "") }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Bind Barcode to Existing Reagent")
                        .font(.headline)
                    Label(barcode, systemImage: "barcode")
                        .font(.callout.monospaced())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                    TextField("Search stored reagents", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("bindBarcodeSearchField")
                }
                .padding()

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.horizontal)
                }

                List(filteredReagents) { reagent in
                    Button {
                        Task { await bind(barcode: barcode, to: reagent) }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(reagent.reagentName ?? "Unnamed Reagent")
                                .font(.body)
                            HStack(spacing: 8) {
                                if let location = reagent.storageObjectName, !location.isEmpty {
                                    Text(location)
                                }
                                Text("\(reagent.currentQuantity.formatted()) \(reagent.reagentUnit ?? "")")
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            if let existing = reagent.barcode, !existing.isEmpty {
                                Text("Current barcode: \(existing)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.orange)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .disabled(isSaving)
                    .accessibilityIdentifier("bindBarcodeRow_\(reagent.reagentName ?? "")")
                }
            }
            .navigationTitle("Bind Barcode")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
        #endif
    }

    private func bind(barcode: String, to reagent: CachedStoredReagent) async {
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        reagent.barcode = barcode
        reagent.updatedAt = Date()
        try? modelContext.save()

        if appSession.isAuthenticated {
            let clientID = reagent.clientID
            let services = appSession.makeSyncServices()
            if appSession.isForceOffline || reagent.serverID == nil {
                try? await services.outboxSync.enqueueUpdateStoredReagent(clientID: clientID)
            } else {
                do {
                    try await services.inventorySync.syncLocallyUpdatedStoredReagent(clientID: clientID)
                } catch let error as APIError {
                    if case .transport = error {
                        try? await services.outboxSync.enqueueUpdateStoredReagent(clientID: clientID)
                    } else {
                        errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
                        return
                    }
                } catch {
                    errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
                    return
                }
            }
        }
        onBound(reagent)
        dismiss()
    }
}
