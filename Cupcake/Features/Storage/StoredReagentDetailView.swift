import CupcakeModels
import CupcakeSync
import SwiftData
import SwiftUI

struct StoredReagentDetailView: View {
    let storedReagentClientID: UUID
    let ontologyStore: ModelContainer

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss
    @Query private var storedReagents: [CachedStoredReagent]
    @Query private var allStorageObjects: [CachedStorageObject]
    @Query private var actions: [CachedReagentAction]
    @Query private var annotations: [CachedStoredReagentAnnotation]
    @Query private var subscriptions: [CachedReagentSubscription]

    @State private var isShowingRecordActionSheet = false
    @State private var isShowingEditSheet = false
    @State private var isShowingAccessSheet = false
    @State private var isShowingAddDocumentSheet = false
    @State private var documentSearchText = ""
    @State private var editingMetadataColumn: CachedMetadataColumn?
    @State private var isShowingAddMetadataColumnSheet = false
    @State private var copiedLinkBanner = false
    @State private var isShowingQRLabelSheet = false
    @State private var isShowingBindNFCSheet = false

    private var storedReagent: CachedStoredReagent? {
        storedReagents.first(where: { $0.clientID == storedReagentClientID })
    }

    private var locationBreadcrumb: String? {
        guard let storageID = storedReagent?.storageObjectServerID else { return storedReagent?.storageObjectName }
        let byID = Dictionary(uniqueKeysWithValues: allStorageObjects.map { ($0.serverID, $0) })
        guard var current = byID[storageID] else { return storedReagent?.storageObjectName }
        var names = [current.objectName]
        var visited: Set<Int64> = [current.serverID]
        while let parentID = current.storedAtServerID, !visited.contains(parentID), let parent = byID[parentID] {
            visited.insert(parentID)
            names.append(parent.objectName)
            current = parent
        }
        return names.reversed().joined(separator: " > ")
    }

    private var actionsHere: [CachedReagentAction] {
        actions
            .filter { $0.storedReagentClientID == storedReagentClientID }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private var documentsHere: [CachedStoredReagentAnnotation] {
        guard let serverID = storedReagent?.serverID else { return [] }
        return annotations
            .filter { $0.storedReagentServerID == serverID }
            .sorted { $0.folderName < $1.folderName }
    }

    private var searchedDocuments: [CachedStoredReagentAnnotation] {
        guard !documentSearchText.isEmpty else { return documentsHere }
        return documentsHere.filter {
            $0.annotationText.localizedCaseInsensitiveContains(documentSearchText) || $0.folderName.localizedCaseInsensitiveContains(documentSearchText)
        }
    }

    private var subscription: CachedReagentSubscription? {
        guard let serverID = storedReagent?.serverID else { return nil }
        return subscriptions.first(where: { $0.storedReagentServerID == serverID })
    }

    private var accessSummary: String {
        guard let storedReagent else { return "" }
        if !storedReagent.shareable {
            return "Private"
        }
        if storedReagent.accessAll {
            return "Everyone"
        }
        var parts: [String] = []
        if !storedReagent.accessLabGroups.isEmpty {
            parts.append("\(storedReagent.accessLabGroups.count) lab group(s)")
        }
        if !storedReagent.accessUsers.isEmpty {
            parts.append("\(storedReagent.accessUsers.count) user(s)")
        }
        return parts.isEmpty ? "Shareable (Owner only)" : parts.joined(separator: ", ")
    }

    var body: some View {
        List {
            if copiedLinkBanner {
                Section {
                    Label("Share link copied to clipboard", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            if let storedReagent {
                if storedReagent.serverID != nil, appSession.locksServerRecords {
                    RestoredReadOnlyNotice(kind: "stored reagent")
                }
                if storedReagent.isMissing {
                    Section {
                        MissingResourceBadge(
                            kind: "Stored reagent",
                            name: storedReagent.reagentName,
                            lookups: storedReagent.serverID.map { [(type: "stored_reagent", id: $0)] } ?? []
                        )
                        .accessibilityIdentifier("storedReagentMissing")
                    }
                }
                if let pngBase64 = storedReagent.pngBase64,
                   let data = EditStoredReagentSheet.decodeImageData(pngBase64),
                   let image = PlatformImage(data: data) {
                    Section {
                        Image(platformImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                Section("Stock") {
                    let unit = storedReagent.reagentUnit ?? ""
                    if let locationBreadcrumb, !locationBreadcrumb.isEmpty {
                        LabeledContent("Location", value: locationBreadcrumb)
                    }
                    LabeledContent("Quantity", value: "\(storedReagent.quantity.formatted()) \(unit)")
                    LabeledContent("Current Quantity", value: "\(storedReagent.currentQuantity.formatted()) \(unit)")
                    if let molecularWeight = storedReagent.molecularWeight {
                        LabeledContent("Molecular Weight", value: "\(molecularWeight.formatted()) g/mol")
                    }
                    if let barcode = storedReagent.barcode, !barcode.isEmpty {
                        LabeledContent("Barcode") {
                            Text(barcode)
                                .font(.body.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                    if let expirationDate = storedReagent.expirationDate, !expirationDate.isEmpty {
                        LabeledContent("Expires", value: expirationDate)
                    }
                    if let threshold = storedReagent.lowStockThreshold {
                        LabeledContent("Low Stock Threshold", value: "\(threshold.formatted()) \(unit)")
                    }
                    LabeledContent("Access", value: accessSummary)
                    if let notes = storedReagent.notes, !notes.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Notes")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(notes)
                        }
                    }
                }
            }
            Section("History") {
                if actionsHere.isEmpty {
                    Text("No actions recorded yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(actionsHere) { action in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(action.actionType == "add" ? "Add" : "Reserve") \(action.quantity.formatted()) \(storedReagent?.reagentUnit ?? "")")
                            if let notes = action.notes {
                                Text(notes)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            if storedReagent?.serverID != nil {
                MetadataFieldsSection(
                    metadataTableServerID: storedReagent?.metadataTableServerID,
                    ontologyStore: ontologyStore,
                    onColumnsChanged: { await refreshMetadataTable() },
                    editingColumn: $editingMetadataColumn,
                    isShowingAddColumnSheet: $isShowingAddMetadataColumnSheet
                )
                Section("Documents") {
                    if documentsHere.isEmpty {
                        Text("No documents yet")
                            .foregroundStyle(.secondary)
                    } else {
                        if documentsHere.count > 5 {
                            TextField("Search documents", text: $documentSearchText)
                                .accessibilityIdentifier("storedReagentDocumentSearchField")
                        }
                        if searchedDocuments.isEmpty {
                            Text("No documents match \"\(documentSearchText)\".")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(searchedDocuments) { annotation in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(annotation.annotationText)
                                    Text(annotation.folderName)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    RecordAuthorLine(kind: .storedReagentAnnotation, serverID: annotation.serverID as Int64?)
                                }
                                .deleteDisabled(!appSession.isEditableInContext(serverID: annotation.serverID))
                            }
                            .onDelete(perform: deleteDocuments)
                        }
                    }
                    if !appSession.locksServerRecords {
                        Button {
                            isShowingAddDocumentSheet = true
                        } label: {
                            Label("Add Document", systemImage: "doc.badge.plus")
                        }
                        .accessibilityIdentifier("addStoredReagentDocumentButton")
                    }
                }
                Section("Notifications") {
                    Toggle(
                        "Low Stock",
                        isOn: Binding(
                            get: { subscription?.notifyOnLowStock ?? false },
                            set: { updateSubscription(notifyOnLowStock: $0, notifyOnExpiry: subscription?.notifyOnExpiry ?? false) }
                        )
                    )
                    .accessibilityIdentifier("notifyOnLowStockToggle")
                    Toggle(
                        "Expiry",
                        isOn: Binding(
                            get: { subscription?.notifyOnExpiry ?? false },
                            set: { updateSubscription(notifyOnLowStock: subscription?.notifyOnLowStock ?? false, notifyOnExpiry: $0) }
                        )
                    )
                    .accessibilityIdentifier("notifyOnExpiryToggle")
                }
                .disabled(appSession.locksServerRecords || storedReagent?.isMissing == true)
            }
        }
        .navigationTitle(storedReagent?.reagentName ?? "Reagent")
        .tutorialScreen("storedReagentDetail:\(storedReagentClientID.uuidString.lowercased())")
        .toolbar {
            if storedReagent?.isMissing != true {
                ToolbarItem {
                    Button {
                        isShowingRecordActionSheet = true
                    } label: {
                        Label("Record Action", systemImage: "plus")
                    }
                    .accessibilityIdentifier("recordActionButton")
                    .tutorialAnchor("reagent.recordAction", setAccessibilityIdentifier: false)
                }
                if storedReagent != nil {
                    ToolbarItem {
                        Menu {
                            if appSession.isEditableInContext(serverID: storedReagent?.serverID) {
                                Button {
                                    isShowingEditSheet = true
                                } label: {
                                    Label("Edit Reagent", systemImage: "pencil")
                                }
                                .accessibilityIdentifier("editStoredReagentButton")

                                Button {
                                    isShowingAccessSheet = true
                                } label: {
                                    Label("Manage Access", systemImage: "lock.shield")
                                }
                                .accessibilityIdentifier("manageStoredReagentAccessButton")
                            }

                            if let serverID = storedReagent?.serverID {
                                if let url = CupcakeScanPayloadParser.shareURL(
                                    serverBaseURLString: appSession.baseURL?.absoluteString,
                                    storedReagentServerID: serverID,
                                    storageObjectServerID: storedReagent?.storageObjectServerID
                                ) {
                                    Button {
                                        copyShareLink(url)
                                    } label: {
                                        Label("Copy Share Link", systemImage: "link")
                                    }
                                    .accessibilityIdentifier("copyStoredReagentLinkButton")
                                }

                                Button {
                                    isShowingQRLabelSheet = true
                                } label: {
                                    Label("Print / Export QR Label", systemImage: "qrcode")
                                }
                                .accessibilityIdentifier("exportStoredReagentQRButton")

                                if CupcakeNFCAvailability.isSupported {
                                    Button {
                                        isShowingBindNFCSheet = true
                                    } label: {
                                        Label("Write NFC Tag", systemImage: "wave.3.right")
                                    }
                                    .accessibilityIdentifier("writeStoredReagentNFCButton")
                                }
                            }
                        } label: {
                            Label("More", systemImage: "ellipsis.circle")
                        }
                        .accessibilityIdentifier("storedReagentMoreMenu")
                    }
                }
            }
        }
        .sheet(isPresented: $isShowingRecordActionSheet) {
            if let storedReagent {
                RecordReagentActionSheet(storedReagent: storedReagent)
            }
        }
        .sheet(isPresented: $isShowingEditSheet) {
            if let storedReagent {
                EditStoredReagentSheet(storedReagent: storedReagent) {
                    dismiss()
                }
            }
        }
        .sheet(isPresented: $isShowingAccessSheet) {
            if let storedReagent {
                StoredReagentAccessSheet(storedReagent: storedReagent)
            }
        }
        .sheet(isPresented: $isShowingAddDocumentSheet) {
            if let serverID = storedReagent?.serverID {
                AddStoredReagentAnnotationSheet(storedReagentServerID: serverID, reagentName: storedReagent?.reagentName ?? "Reagent")
            }
        }
        .sheet(item: $editingMetadataColumn) { column in
            MetadataValueEditSheet(column: column, jobServerID: nil, ontologyStore: ontologyStore)
        }
        .sheet(isPresented: $isShowingAddMetadataColumnSheet) {
            if let tableServerID = storedReagent?.metadataTableServerID {
                AddMetadataColumnSheet(tableServerID: tableServerID, ontologyStore: ontologyStore) {
                    await refreshMetadataTable()
                }
            }
        }
        .sheet(isPresented: $isShowingQRLabelSheet) {
            if let storedReagent, let serverID = storedReagent.serverID {
                let name = storedReagent.reagentName ?? "Reagent"
                let unit = storedReagent.reagentUnit ?? ""
                let qtySummary = "\(storedReagent.currentQuantity.formatted()) \(unit)".trimmingCharacters(in: .whitespaces)
                QRLabelExportSheet(
                    documentTitle: "QR Label: \(name)",
                    filenameBase: "reagent_\(serverID)_\(name)"
                ) { mode in
                    [
                        CupcakeQRLabelSpec.forStoredReagent(
                            name: name,
                            serverID: serverID,
                            storageObjectServerID: storedReagent.storageObjectServerID,
                            storageLocationName: locationBreadcrumb ?? storedReagent.storageObjectName,
                            barcode: storedReagent.barcode,
                            quantitySummary: qtySummary,
                            serverBaseURLString: appSession.baseURL?.absoluteString,
                            mode: mode
                        )
                    ]
                }
            }
        }
        .sheet(isPresented: $isShowingBindNFCSheet) {
            if let storedReagent, let serverID = storedReagent.serverID {
                let name = storedReagent.reagentName ?? "Reagent"
                BindNFCTagSheet(
                    title: "Bind NFC Tag",
                    entityDescription: name
                ) { mode in
                    CupcakeNDEFCodec.uriString(
                        forStoredReagentServerID: serverID,
                        storageObjectServerID: storedReagent.storageObjectServerID,
                        serverBaseURLString: appSession.baseURL?.absoluteString,
                        mode: mode
                    )
                }
            }
        }
        .task(id: storedReagent?.serverID) {
            guard let serverID = storedReagent?.serverID, let userID = appSession.currentUserID else { return }
            let services = appSession.makeSyncServices()
            try? await services.storedReagentAnnotationSync.refetch(storedReagentServerID: serverID)
            try? await services.reagentSubscriptionSync.refetchMySubscription(storedReagentServerID: serverID, userID: userID)
            await refreshMetadataTable()
        }
    }

    private func copyShareLink(_ url: URL) {
        PlatformClipboard.copy(url.absoluteString)
        copiedLinkBanner = true
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            copiedLinkBanner = false
        }
    }

    private func refreshMetadataTable() async {
        guard let tableServerID = storedReagent?.metadataTableServerID else { return }
        _ = try? await appSession.makeSyncServices().inventorySync.refreshMetadataTable(metadataTableServerID: tableServerID)
    }

    private func deleteDocuments(at offsets: IndexSet) {
        let toDelete = offsets.map { searchedDocuments[$0] }
        Task {
            for annotation in toDelete {
                try? await appSession.makeSyncServices().storedReagentAnnotationSync.delete(serverID: annotation.serverID)
            }
        }
    }

    private func updateSubscription(notifyOnLowStock: Bool, notifyOnExpiry: Bool) {
        guard let serverID = storedReagent?.serverID, let userID = appSession.currentUserID else { return }
        Task {
            try? await appSession.makeSyncServices().reagentSubscriptionSync.subscribe(
                storedReagentServerID: serverID,
                userID: userID,
                notifyOnLowStock: notifyOnLowStock,
                notifyOnExpiry: notifyOnExpiry
            )
        }
    }
}
