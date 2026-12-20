import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import SwiftData
import SwiftUI

struct EditStoredReagentSheet: View {
    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query private var allStorageObjects: [CachedStorageObject]

    let storedReagent: CachedStoredReagent
    var onDeleted: (() -> Void)?

    @State private var selectedStorageServerID: Int64?
    @State private var molecularWeightText: String
    @State private var barcode: String
    @State private var hasExpirationDate: Bool
    @State private var expirationDate: Date
    @State private var lowStockThresholdText: String
    @State private var notes: String
    @State private var notifyOnLowStock: Bool
    @State private var shareable: Bool
    @State private var accessAll: Bool
    @State private var pngBase64: String?

    @State private var isShowingScanner = false
    @State private var isSaving = false
    @State private var isShowingDeleteConfirm = false
    @State private var errorMessage: String?
    @State private var isShowingError = false

    init(storedReagent: CachedStoredReagent, onDeleted: (() -> Void)? = nil) {
        self.storedReagent = storedReagent
        self.onDeleted = onDeleted
        _selectedStorageServerID = State(initialValue: storedReagent.storageObjectServerID)
        _molecularWeightText = State(initialValue: storedReagent.molecularWeight.map { String($0) } ?? "")
        _barcode = State(initialValue: storedReagent.barcode ?? "")
        let parsedDate = storedReagent.expirationDate.flatMap { Self.dateFormatter.date(from: $0) }
        _hasExpirationDate = State(initialValue: parsedDate != nil)
        _expirationDate = State(initialValue: parsedDate ?? Date())
        _lowStockThresholdText = State(initialValue: storedReagent.lowStockThreshold.map { String($0) } ?? "")
        _notes = State(initialValue: storedReagent.notes ?? "")
        _notifyOnLowStock = State(initialValue: storedReagent.notifyOnLowStock)
        _shareable = State(initialValue: storedReagent.shareable)
        _accessAll = State(initialValue: storedReagent.accessAll)
        _pngBase64 = State(initialValue: storedReagent.pngBase64)
    }

    private var sortedStorageLocations: [(id: Int64, label: String)] {
        let byID = Dictionary(uniqueKeysWithValues: allStorageObjects.map { ($0.serverID, $0) })
        return allStorageObjects.map { loc in
            var parts = [loc.objectName]
            var cursor = loc.storedAtServerID
            var visited: Set<Int64> = [loc.serverID]
            while let parentID = cursor, !visited.contains(parentID), let parent = byID[parentID] {
                visited.insert(parentID)
                parts.append(parent.objectName)
                cursor = parent.storedAtServerID
            }
            return (loc.serverID, parts.reversed().joined(separator: " > "))
        }.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Location") {
                    Picker("Storage Location", selection: $selectedStorageServerID) {
                        Text("Unassigned").tag(Int64?.none)
                        ForEach(sortedStorageLocations, id: \.id) { item in
                            Text(item.label).tag(Int64?.some(item.id))
                        }
                    }
                    .accessibilityIdentifier("editStoredReagentLocationPicker")
                }

                Section("Details") {
                    TextField("Molecular weight (g/mol, optional)", text: $molecularWeightText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                        .accessibilityIdentifier("editStoredReagentMolecularWeightField")

                    HStack {
                        TextField("Barcode", text: $barcode)
                            .accessibilityIdentifier("editStoredReagentBarcodeField")
                        if !barcode.isEmpty {
                            Button {
                                barcode = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear Barcode")
                        }
                        if BarcodeScannerAvailability.isSupported {
                            Button {
                                isShowingScanner = true
                            } label: {
                                Image(systemName: "barcode.viewfinder")
                            }
                            .accessibilityLabel("Scan Barcode")
                            .accessibilityIdentifier("editScanBarcodeButton")
                            .help("Scan Barcode")
                        }
                    }

                    Toggle("Has expiration date", isOn: $hasExpirationDate)
                        .accessibilityIdentifier("editStoredReagentHasExpirationToggle")
                    if hasExpirationDate {
                        DatePicker("Expiration date", selection: $expirationDate, displayedComponents: .date)
                    }

                    TextField("Low stock threshold (optional)", text: $lowStockThresholdText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                        .accessibilityIdentifier("editStoredReagentLowStockField")
                }

                Section("Notes") {
                    TextField("Notes (optional)", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                        .accessibilityIdentifier("editStoredReagentNotesField")
                }

                Section("Sharing & Alerts") {
                    Toggle("Notify on low stock", isOn: $notifyOnLowStock)
                        .accessibilityIdentifier("editStoredReagentNotifyToggle")
                    Toggle("Shareable", isOn: $shareable)
                        .accessibilityIdentifier("editStoredReagentShareableToggle")
                    Toggle("Allow everyone to access", isOn: $accessAll)
                        .accessibilityIdentifier("editStoredReagentAccessAllToggle")
                        .disabled(!shareable)
                }

                Section("Image") {
                    if let pngBase64, let data = Self.decodeImageData(pngBase64), let image = PlatformImage(data: data) {
                        Image(platformImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 160)
                        Button("Remove Photo", role: .destructive) {
                            self.pngBase64 = nil
                        }
                        .accessibilityIdentifier("editRemoveStoredReagentImageButton")
                    } else {
                        StoredReagentPhotoLibraryButton(label: "Choose Photo…") { base64 in
                            pngBase64 = base64
                        }
                        .accessibilityIdentifier("editChooseStoredReagentPhotoButton")
                        #if os(iOS)
                        StoredReagentCameraButton(label: "Take Photo…") { base64 in
                            pngBase64 = base64
                        }
                        .accessibilityIdentifier("editTakeStoredReagentPhotoButton")
                        #endif
                    }
                }

                Section {
                    Button(role: .destructive) {
                        isShowingDeleteConfirm = true
                    } label: {
                        Label("Delete Stored Reagent", systemImage: "trash")
                    }
                    .accessibilityIdentifier("deleteStoredReagentButton")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Edit Reagent")
            .sheet(isPresented: $isShowingScanner) {
                BarcodeScannerSheet(title: "Scan Reagent Barcode") { payload in
                    barcode = payload
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(isSaving)
                    .accessibilityIdentifier("saveEditedStoredReagentButton")
                }
            }
            .confirmationDialog(
                "Delete \(storedReagent.reagentName ?? "Reagent")?",
                isPresented: $isShowingDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    Task { await deleteReagent() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently removes this stored reagent and its action history.")
            }
            .alert("Couldn't save reagent", isPresented: $isShowingError) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
            .onChange(of: shareable) { _, newValue in
                if !newValue {
                    accessAll = false
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 540)
        #endif
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }

        let trimmedBarcode = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMW = molecularWeightText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedThreshold = lowStockThresholdText.trimmingCharacters(in: .whitespacesAndNewlines)

        storedReagent.storageObjectServerID = selectedStorageServerID
        if let selectedStorageServerID,
           let matchedStorage = allStorageObjects.first(where: { $0.serverID == selectedStorageServerID }) {
            storedReagent.storageObjectName = matchedStorage.objectName
        }
        storedReagent.molecularWeight = trimmedMW.isEmpty ? nil : Double(trimmedMW)
        storedReagent.barcode = trimmedBarcode.isEmpty ? nil : trimmedBarcode
        storedReagent.expirationDate = hasExpirationDate ? Self.dateFormatter.string(from: expirationDate) : nil
        storedReagent.lowStockThreshold = trimmedThreshold.isEmpty ? nil : Double(trimmedThreshold)
        storedReagent.notes = trimmedNotes.isEmpty ? nil : trimmedNotes
        storedReagent.notifyOnLowStock = notifyOnLowStock
        storedReagent.shareable = shareable
        storedReagent.accessAll = shareable ? accessAll : false
        if !shareable {
            storedReagent.accessUsers = []
            storedReagent.accessLabGroups = []
        }
        storedReagent.pngBase64 = pngBase64
        storedReagent.updatedAt = Date()
        try? modelContext.save()

        guard appSession.isAuthenticated else {
            dismiss()
            return
        }

        let clientID = storedReagent.clientID
        let services = appSession.makeSyncServices()

        if appSession.isForceOffline || storedReagent.serverID == nil {
            try? await services.outboxSync.enqueueUpdateStoredReagent(clientID: clientID)
            dismiss()
            return
        }

        do {
            try await services.inventorySync.syncLocallyUpdatedStoredReagent(clientID: clientID)
            dismiss()
        } catch let error as APIError {
            if case .transport = error {
                try? await services.outboxSync.enqueueUpdateStoredReagent(clientID: clientID)
                dismiss()
            } else {
                errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
                isShowingError = true
            }
        } catch {
            errorMessage = "Saved locally, but couldn't sync: \(error.userFacingMessage)"
            isShowingError = true
        }
    }

    private func deleteReagent() async {
        isSaving = true
        defer { isSaving = false }

        let clientID = storedReagent.clientID
        let serverID = storedReagent.serverID
        modelContext.delete(storedReagent)
        try? modelContext.save()

        if appSession.isAuthenticated, let serverID {
            let services = appSession.makeSyncServices()
            if appSession.isForceOffline {
                try? await services.outboxSync.enqueueDeleteStoredReagent(clientID: clientID, serverID: serverID)
            } else {
                do {
                    try await services.inventorySync.deleteStoredReagent(serverID: serverID)
                } catch let error as APIError {
                    if case .transport = error {
                        try? await services.outboxSync.enqueueDeleteStoredReagent(clientID: clientID, serverID: serverID)
                    } else {
                        errorMessage = error.userFacingMessage
                        isShowingError = true
                        return
                    }
                } catch {
                    errorMessage = error.userFacingMessage
                    isShowingError = true
                    return
                }
            }
        }

        dismiss()
        onDeleted?()
    }

    static func decodeImageData(_ raw: String) -> Data? {
        if let commaIndex = raw.firstIndex(of: ","), raw.hasPrefix("data:") {
            return Data(base64Encoded: String(raw[raw.index(after: commaIndex)...]))
        }
        return Data(base64Encoded: raw)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter
    }()
}
