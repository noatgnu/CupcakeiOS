import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import SwiftData
import SwiftUI

struct InstrumentDetailView: View {
    let instrumentServerID: Int64
    let ontologyStore: ModelContainer

    @Environment(AppSession.self) private var appSession
    @Environment(\.modelContext) private var modelContext
    @Query private var instruments: [CachedInstrument]
    @Query private var usages: [CachedInstrumentUsage]
    @Query private var maintenanceLogs: [CachedMaintenanceLog]
    @State private var isShowingBookingSheet = false
    @State private var isShowingMaintenanceSheet = false
    @State private var isShowingEditSheet = false
    @State private var isDeleting = false
    @State private var errorMessage: String?
    @State private var isShowingError = false
    @State private var editingMetadataColumn: CachedMetadataColumn?
    @State private var isShowingAddMetadataColumnSheet = false
    @State private var copiedLinkBanner = false
    @State private var isShowingQRLabelSheet = false
    @State private var isShowingBindNFCSheet = false
    @State private var supportInformation: [SupportInformationDTO] = []
    @State private var canManageAccess = false
    @State private var hasBookingPermission: Bool?
    @State private var supportDraft: EditingSupportDraft?
    @State private var contactDraft: EditingContactDraft?
    @State private var isShowingAccess = false
    @State private var isShowingFiles = false
    @State private var filesLog: CachedMaintenanceLog?

    private var canBook: Bool {
        guard let instrument else { return false }
        return InstrumentBookingAccess.canBook(
            instrument,
            isStaff: appSession.isStaff,
            userID: appSession.currentUserID,
            bookableInstrumentIDs: hasBookingPermission.map { $0 ? [instrument.serverID] : [] }
        )
    }

    private var instrument: CachedInstrument? {
        instruments.first(where: { $0.serverID == instrumentServerID })
    }

    private var bookings: [CachedInstrumentUsage] {
        usages
            .filter { $0.instrumentServerID == instrumentServerID }
            .sorted { ($0.timeStarted ?? "") > ($1.timeStarted ?? "") }
    }

    private var logs: [CachedMaintenanceLog] {
        maintenanceLogs
            .filter { $0.instrumentServerID == instrumentServerID }
            .sorted { ($0.maintenanceDate ?? "") > ($1.maintenanceDate ?? "") }
    }

    private func timeRangeText(_ booking: CachedInstrumentUsage) -> String {
        let start = HumanReadableTime.formatAbsolute(booking.timeStarted) ?? "…"
        let end = booking.timeEnded.flatMap(HumanReadableTime.formatAbsolute) ?? "In Progress"
        return "\(start) – \(end)"
    }

    var body: some View {
        List {
            if copiedLinkBanner {
                Section {
                    Label("Share link copied to clipboard", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            if let instrument, instrument.isMissing {
                Section {
                    MissingResourceBadge(
                        kind: "Instrument",
                        name: instrument.instrumentName,
                        lookups: [(type: "instrument", id: instrument.serverID)]
                    )
                    .accessibilityIdentifier("instrumentMissing")
                }
            }
            if let instrument {
                Section("Info") {
                    if let description = instrument.instrumentDescription {
                        Text(description)
                    }
                    if instrument.maintenanceOverdue {
                        Label("Maintenance overdue", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            Section("Bookings") {
                if bookings.isEmpty {
                    Text("No bookings yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(bookings) { booking in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(booking.usageDescription)
                            HStack(spacing: 4) {
                                Text(timeRangeText(booking))
                                if booking.maintenance {
                                    Text("· Maintenance")
                                }
                                Text(booking.approved ? "· Approved" : "· Pending")
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            MetadataFieldsSection(
                metadataTableServerID: instrument?.metadataTableServerID,
                ontologyStore: ontologyStore,
                onColumnsChanged: { await refreshMetadataTable() },
                editingColumn: $editingMetadataColumn,
                isShowingAddColumnSheet: $isShowingAddMetadataColumnSheet
            )
            Section("Maintenance") {
                if logs.isEmpty {
                    Text("No maintenance logged yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(logs) { log in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(log.maintenanceDescription?.isEmpty == false ? log.maintenanceDescription! : log.maintenanceType.capitalized)
                            HStack(spacing: 4) {
                                Text(HumanReadableTime.formatAbsolute(log.maintenanceDate) ?? "No date")
                                Text("· \(log.status.replacingOccurrences(of: "_", with: " ").capitalized)")
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            Button("Notes & Files") { filesLog = log }
                                .buttonStyle(.borderless)
                                .font(.callout)
                                .accessibilityIdentifier("maintenanceLogFiles_\(log.serverID)")
                        }
                        .swipeActions(edge: .trailing) {
                            if log.status != "completed" {
                                Button("Complete") {
                                    Task { await markComplete(log) }
                                }
                                .tint(.green)
                                .accessibilityIdentifier("completeMaintenanceLogButton")
                            }
                        }
                        .contextMenu {
                            if log.status != "completed" {
                                Button("Complete") {
                                    Task { await markComplete(log) }
                                }
                                .accessibilityIdentifier("completeMaintenanceLogMenuButton")
                            }
                        }
                        .accessibilityActions {
                            Button("Notes and Files") { filesLog = log }
                            if log.status != "completed" {
                                Button("Complete") {
                                    Task { await markComplete(log) }
                                }
                            }
                        }
                    }
                }
            }
            InstrumentSupportSection(
                supportInformation: supportInformation,
                canEdit: appSession.isStaff,
                onEdit: { supportDraft = EditingSupportDraft(draft: SupportInformationDraft($0)) },
                onDelete: { info in Task { await deleteSupport(info) } },
                onAddContact: { info, asVendor in contactDraft = EditingContactDraft(draft: ContactDraft(supportID: info.id, asVendor: asVendor)) },
                onRemoveContact: { contact in Task { await removeContact(contact) } },
                onAdd: { supportDraft = EditingSupportDraft(draft: SupportInformationDraft()) }
            )
        }
        .navigationTitle(instrument?.instrumentName ?? "Instrument")
        .tutorialScreen("instrumentDetail:\(instrumentServerID)")
        .toolbar {
            if instrument?.isMissing != true {
                if canBook {
                    ToolbarItem {
                        Button {
                            isShowingBookingSheet = true
                        } label: {
                            Label("Book", systemImage: "calendar.badge.plus")
                        }
                        .accessibilityIdentifier("bookInstrumentButton")
                    }
                }
                ToolbarItem {
                    Button {
                        isShowingMaintenanceSheet = true
                    } label: {
                        Label("Log Maintenance", systemImage: "wrench.and.screwdriver")
                    }
                    .accessibilityIdentifier("logMaintenanceButton")
                }
                ToolbarItem {
                    Menu {
                        Button {
                            isShowingEditSheet = true
                        } label: {
                            Label("Edit Instrument", systemImage: "pencil")
                        }
                        .accessibilityIdentifier("editInstrumentButton")
                        Button {
                            isShowingFiles = true
                        } label: {
                            Label("Files…", systemImage: "folder")
                        }
                        .accessibilityIdentifier("instrumentFilesButton")
                        if canManageAccess {
                            Button {
                                isShowingAccess = true
                            } label: {
                                Label("Manage Access…", systemImage: "person.badge.key")
                            }
                            .accessibilityIdentifier("instrumentAccessButton")
                        }
                        if let instrument {
                            Button {
                                Task { await toggleEnabled(instrument) }
                            } label: {
                                Label(instrument.enabled ? "Disable" : "Enable", systemImage: instrument.enabled ? "xmark.circle" : "checkmark.circle")
                            }
                            .accessibilityIdentifier("toggleInstrumentEnabledButton")
                        }
                        if let url = CupcakeScanPayloadParser.shareURL(
                            serverBaseURLString: appSession.baseURL?.absoluteString,
                            instrumentServerID: instrumentServerID
                        ) {
                            Button {
                                PlatformClipboard.copy(url.absoluteString)
                                copiedLinkBanner = true
                                Task {
                                    try? await Task.sleep(for: .seconds(2.5))
                                    copiedLinkBanner = false
                                }
                            } label: {
                                Label("Copy Share Link", systemImage: "link")
                            }
                            .accessibilityIdentifier("copyInstrumentLinkButton")

                            Button {
                                isShowingQRLabelSheet = true
                            } label: {
                                Label("Print / Export QR Label", systemImage: "qrcode")
                            }
                            .accessibilityIdentifier("exportInstrumentQRButton")

                            if CupcakeNFCAvailability.isSupported {
                                Button {
                                    isShowingBindNFCSheet = true
                                } label: {
                                    Label("Write NFC Tag", systemImage: "wave.3.right")
                                }
                                .accessibilityIdentifier("writeInstrumentNFCButton")
                            }
                        }
                        Button(role: .destructive) {
                            Task { await deleteInstrument() }
                        } label: {
                            Label("Delete Instrument", systemImage: "trash")
                        }
                        .accessibilityIdentifier("deleteInstrumentButton")
                    } label: {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                    .accessibilityIdentifier("instrumentMoreMenu")
                    .disabled(isDeleting)
                }
            }
        }
        .sheet(isPresented: $isShowingBookingSheet) {
            BookInstrumentSheet(instrumentServerID: instrumentServerID, instrumentName: instrument?.instrumentName ?? "Instrument")
        }
        .sheet(isPresented: $isShowingMaintenanceSheet) {
            LogMaintenanceSheet(instrumentServerID: instrumentServerID, instrumentName: instrument?.instrumentName ?? "Instrument")
        }
        .sheet(isPresented: $isShowingEditSheet) {
            if let instrument {
                EditInstrumentSheet(existingInstrument: instrument)
            }
        }
        .sheet(item: $editingMetadataColumn) { column in
            MetadataValueEditSheet(column: column, jobServerID: nil, ontologyStore: ontologyStore)
        }
        .sheet(isPresented: $isShowingAddMetadataColumnSheet) {
            if let tableServerID = instrument?.metadataTableServerID {
                AddMetadataColumnSheet(tableServerID: tableServerID, ontologyStore: ontologyStore) {
                    await refreshMetadataTable()
                }
            }
        }
        .sheet(isPresented: $isShowingQRLabelSheet) {
            let name = instrument?.instrumentName ?? "Instrument"
            QRLabelExportSheet(
                documentTitle: "QR Label: \(name)",
                filenameBase: "instrument_\(instrumentServerID)_\(name)"
            ) { mode in
                [
                    CupcakeQRLabelSpec.forInstrument(
                        name: name,
                        serverID: instrumentServerID,
                        descriptionText: instrument?.instrumentDescription,
                        serverBaseURLString: appSession.baseURL?.absoluteString,
                        mode: mode
                    )
                ]
            }
        }
        .sheet(isPresented: $isShowingBindNFCSheet) {
            let name = instrument?.instrumentName ?? "Instrument"
            BindNFCTagSheet(
                title: "Bind NFC Tag",
                entityDescription: name
            ) { mode in
                CupcakeNDEFCodec.uriString(
                    forInstrumentServerID: instrumentServerID,
                    serverBaseURLString: appSession.baseURL?.absoluteString,
                    mode: mode
                )
            }
        }
        .sheet(item: $supportDraft) { editing in
            SupportInformationEditSheet(draft: editing.draft) { draft in
                await saveSupport(draft)
            }
        }
        .sheet(item: $contactDraft) { editing in
            ContactEditSheet(draft: editing.draft) { draft in
                await saveContact(draft)
            }
        }
        .sheet(isPresented: $isShowingAccess) {
            InstrumentAccessView(instrumentServerID: instrumentServerID)
        }
        .sheet(isPresented: $isShowingFiles) {
            InstrumentFilesView(
                instrumentServerID: instrumentServerID,
                instrumentName: instrument?.instrumentName ?? "Instrument",
                canManage: canManageAccess
            )
        }
        .sheet(item: $filesLog) { log in
            MaintenanceLogFilesView(
                maintenanceLogServerID: log.serverID,
                title: log.maintenanceDescription?.isEmpty == false ? log.maintenanceDescription! : "Maintenance"
            )
        }
        .alert("Couldn't update instrument", isPresented: $isShowingError) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
        .task {
            try? await appSession.makeSyncServices().maintenanceLogSync.refetch(instrumentServerID: instrumentServerID)
            await refreshMetadataTable()
            await loadSupport()
        }
    }

    private var managementSync: InstrumentManagementSyncService { appSession.makeSyncServices().instrumentManagementSync }

    private func loadSupport() async {
        guard let detail = try? await managementSync.supportDetail(instrumentServerID: instrumentServerID) else { return }
        supportInformation = detail.supportInformation
        if appSession.isStaff || (detail.user != nil && detail.user == appSession.currentUserID) {
            canManageAccess = true
            hasBookingPermission = true
        } else if let me = appSession.currentUserID {
            if let mine = try? await managementSync.permissions(instrumentServerID: instrumentServerID, userServerID: me) {
                canManageAccess = mine.contains { $0.user == me && $0.canManage }
                hasBookingPermission = mine.contains { $0.user == me && $0.canBook }
            } else {
                canManageAccess = false
                hasBookingPermission = nil
            }
        }
    }

    private func saveSupport(_ draft: SupportInformationDraft) async -> String? {
        do {
            try await managementSync.saveSupportInformation(
                instrumentServerID: instrumentServerID, draft: draft, linkedIDs: supportInformation.map(\.id)
            )
            await loadSupport()
            return nil
        } catch {
            return error.userFacingMessage
        }
    }

    private func deleteSupport(_ info: SupportInformationDTO) async {
        do {
            try await managementSync.deleteSupportInformation(id: info.id)
            await loadSupport()
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func saveContact(_ draft: ContactDraft) async -> String? {
        guard let support = supportInformation.first(where: { $0.id == draft.supportID }) else { return nil }
        do {
            try await managementSync.addContact(
                support: support, asVendor: draft.asVendor,
                name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines), details: draft.details
            )
            await loadSupport()
            return nil
        } catch {
            return error.userFacingMessage
        }
    }

    private func removeContact(_ contact: ExternalContactDTO) async {
        do {
            try await managementSync.removeContact(id: contact.id)
            await loadSupport()
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func refreshMetadataTable() async {
        guard let tableServerID = instrument?.metadataTableServerID else { return }
        _ = try? await appSession.makeSyncServices().instrumentSync.refreshMetadataTable(instrumentServerID: instrumentServerID, metadataTableServerID: tableServerID)
    }

    private func markComplete(_ log: CachedMaintenanceLog) async {
        _ = try? await appSession.makeSyncServices().maintenanceLogSync.updateStatus(serverID: log.serverID, status: "completed")
    }

    private func toggleEnabled(_ instrument: CachedInstrument) async {
        do {
            try await appSession.makeSyncServices().instrumentSync.updateInstrument(
                serverID: instrument.serverID,
                instrumentName: instrument.instrumentName,
                instrumentDescription: instrument.instrumentDescription,
                enabled: !instrument.enabled,
                acceptsBookings: instrument.acceptsBookings,
                allowOverlappingBookings: instrument.allowOverlappingBookings
            )
            instrument.enabled.toggle()
            try? modelContext.save()
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func deleteInstrument() async {
        guard let instrument else { return }
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await appSession.makeSyncServices().instrumentSync.deleteInstrument(serverID: instrument.serverID)
            modelContext.delete(instrument)
            try? modelContext.save()
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }
}

struct EditingSupportDraft: Identifiable {
    let id = UUID()
    let draft: SupportInformationDraft
}

struct EditingContactDraft: Identifiable {
    let id = UUID()
    let draft: ContactDraft
}
