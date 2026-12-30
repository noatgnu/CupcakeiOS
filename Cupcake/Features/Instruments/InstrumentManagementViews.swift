import CupcakeNetworking
import CupcakeSync
import SwiftUI
import UniformTypeIdentifiers

struct InstrumentSupportSection: View {
    let supportInformation: [SupportInformationDTO]
    let canEdit: Bool
    let onEdit: (SupportInformationDTO) -> Void
    let onDelete: (SupportInformationDTO) -> Void
    let onAddContact: (SupportInformationDTO, Bool) -> Void
    let onRemoveContact: (ExternalContactDTO) -> Void
    let onAdd: () -> Void

    private static let today: String = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }()

    var body: some View {
        Section("Support") {
            if supportInformation.isEmpty {
                Text("No support information")
                    .foregroundStyle(.secondary)
            }
            ForEach(supportInformation) { info in
                VStack(alignment: .leading, spacing: 4) {
                    if let vendor = info.vendorName, !vendor.isEmpty { LabeledContent("Vendor", value: vendor) }
                    if let manufacturer = info.manufacturerName, !manufacturer.isEmpty { LabeledContent("Manufacturer", value: manufacturer) }
                    if let serial = info.serialNumber, !serial.isEmpty { LabeledContent("Serial number", value: serial) }
                    if let days = info.maintenanceFrequencyDays { LabeledContent("Maintenance every", value: "\(days) days") }
                    if let location = info.locationName, !location.isEmpty { LabeledContent("Location", value: location) }
                    warrantyRow(info)
                    contactGroup("Vendor contacts", info.vendorContacts ?? [])
                    contactGroup("Manufacturer contacts", info.manufacturerContacts ?? [])
                    if canEdit {
                        HStack {
                            Button("Add Vendor Contact") { onAddContact(info, true) }
                                .accessibilityIdentifier("addVendorContact_\(info.id)")
                            Button("Add Manufacturer Contact") { onAddContact(info, false) }
                                .accessibilityIdentifier("addManufacturerContact_\(info.id)")
                        }
                        .buttonStyle(.borderless)
                        .font(.callout)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("supportInformation_\(info.id)")
                .contextMenu {
                    if canEdit {
                        Button("Edit…") { onEdit(info) }
                        Button("Delete", role: .destructive) { onDelete(info) }
                    }
                }
                .swipeActions(edge: .trailing) {
                    if canEdit {
                        Button("Delete", role: .destructive) { onDelete(info) }
                        Button("Edit") { onEdit(info) }
                    }
                }
                .accessibilityActions {
                    if canEdit {
                        Button("Edit") { onEdit(info) }
                        Button("Delete", role: .destructive) { onDelete(info) }
                    }
                }
            }
            if canEdit {
                Button {
                    onAdd()
                } label: {
                    Label("Add Support Information…", systemImage: "plus")
                }
                .accessibilityIdentifier("addSupportInformationButton")
            }
        }
    }

    @ViewBuilder
    private func warrantyRow(_ info: SupportInformationDTO) -> some View {
        let range = [info.warrantyStartDate, info.warrantyEndDate].compactMap { $0 }.joined(separator: " to ")
        if !range.isEmpty {
            let state = WarrantyState(endDate: info.warrantyEndDate, today: Self.today)
            LabeledContent("Warranty") {
                switch state {
                case .expired: Text("\(range) (expired)").foregroundStyle(.red)
                case .endingSoon: Text("\(range) (ending soon)").foregroundStyle(.orange)
                default: Text(range)
                }
            }
        }
    }

    @ViewBuilder
    private func contactGroup(_ title: String, _ contacts: [ExternalContactDTO]) -> some View {
        if !contacts.isEmpty {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            ForEach(contacts) { contact in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(contact.contactName)
                        Spacer()
                        if canEdit {
                            Button(role: .destructive) {
                                onRemoveContact(contact)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(contact.contactName)")
                        }
                    }
                    ForEach(contact.contactDetails ?? []) { detail in
                        contactDetailRow(detail)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("supportContact_\(contact.contactName)")
            }
        }
    }

    @ViewBuilder
    private func contactDetailRow(_ detail: ExternalContactDetailDTO) -> some View {
        let value = detail.contactValue ?? ""
        let label = "\(detail.contactMethodAltName?.isEmpty == false ? detail.contactMethodAltName! : (detail.contactType ?? "")): \(value)"
        let scheme: String? = switch detail.contactType {
        case "email": "mailto:"
        case "phone": "tel:"
        default: nil
        }
        if let scheme, let url = URL(string: scheme + value.replacingOccurrences(of: " ", with: "")) {
            Link(label, destination: url).font(.callout)
        } else {
            Text(label).font(.callout)
        }
    }
}

struct SupportInformationEditSheet: View {
    @State var draft: SupportInformationDraft
    let onSave: (SupportInformationDraft) async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Vendor", text: $draft.vendorName)
                        .accessibilityIdentifier("supportVendorField")
                    TextField("Manufacturer", text: $draft.manufacturerName)
                        .accessibilityIdentifier("supportManufacturerField")
                    TextField("Serial number", text: $draft.serialNumber)
                        .accessibilityIdentifier("supportSerialField")
                }
                Section {
                    TextField("Maintenance every (days)", text: $draft.maintenanceFrequencyDays)
                        .accessibilityIdentifier("supportFrequencyField")
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                    if let error = draft.frequencyError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }
                Section("Warranty") {
                    TextField("Start (YYYY-MM-DD)", text: $draft.warrantyStartDate)
                        .accessibilityIdentifier("supportWarrantyStartField")
                    TextField("End (YYYY-MM-DD)", text: $draft.warrantyEndDate)
                        .accessibilityIdentifier("supportWarrantyEndField")
                    if let error = draft.dateError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(draft.id == nil ? "Add Support Information" : "Edit Support Information")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            errorMessage = await onSave(draft)
                            isSaving = false
                            if errorMessage == nil { dismiss() }
                        }
                    }
                    .disabled(!draft.canSave || isSaving)
                    .accessibilityIdentifier("saveSupportInformationButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }
}

struct ContactEditSheet: View {
    @State var draft: ContactDraft
    let onSave: (ContactDraft) async -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $draft.name)
                    .accessibilityIdentifier("contactNameField")
                TextField("Email", text: $draft.email)
                    .accessibilityIdentifier("contactEmailField")
                    #if os(iOS)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    #endif
                TextField("Phone", text: $draft.phone)
                    .accessibilityIdentifier("contactPhoneField")
                    #if os(iOS)
                    .keyboardType(.phonePad)
                    #endif
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(draft.asVendor ? "Add Vendor Contact" : "Add Manufacturer Contact")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        Task {
                            isSaving = true
                            errorMessage = await onSave(draft)
                            isSaving = false
                            if errorMessage == nil { dismiss() }
                        }
                    }
                    .disabled(!draft.canSave || isSaving)
                    .accessibilityIdentifier("saveContactButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 260)
        #endif
    }
}

struct InstrumentAccessView: View {
    let instrumentServerID: Int64

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss
    @State private var permissions: [InstrumentPermissionDTO] = []
    @State private var query = ""
    @State private var results: [UserDTO] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("instrumentAccessError")
                }
                Section("Add a User") {
                    TextField("Search users…", text: $query)
                        .accessibilityIdentifier("instrumentAccessUserSearch")
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                    ForEach(results) { user in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(user.username)
                                let name = [user.firstName, user.lastName].compactMap { $0 }.joined(separator: " ")
                                if !name.isEmpty {
                                    Text(name).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("Grant") { Task { await grant(user) } }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("grantInstrumentAccess_\(user.username)")
                        }
                    }
                }
                Section("People with Access") {
                    if isLoading {
                        ProgressView()
                    } else if permissions.isEmpty {
                        Text("Only the owner and staff can use this instrument.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(permissions) { permission in
                        permissionRow(permission)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Instrument Access")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("closeInstrumentAccessButton")
                }
            }
            .task { await load() }
            .task(id: query) { await search() }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 460)
        #endif
    }

    private func permissionRow(_ permission: InstrumentPermissionDTO) -> some View {
        let name = permission.userUsername ?? "User \(permission.user)"
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading) {
                    Text(name)
                    if let display = permission.userDisplayName, !display.isEmpty, display != name {
                        Text(display).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Remove", role: .destructive) { Task { await revoke(permission) } }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("revokeInstrumentAccess_\(name)")
            }
            #if os(macOS)
            HStack(spacing: 16) {
                permissionToggles(permission, name: name)
            }
            .toggleStyle(.checkbox)
            #else
            VStack(spacing: 12) {
                permissionToggles(permission, name: name)
            }
            #endif
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("instrumentPermission_\(name)")
    }

    @ViewBuilder
    private func permissionToggles(_ permission: InstrumentPermissionDTO, name: String) -> some View {
        Toggle("View", isOn: binding(permission, \.canView))
            .disabled(permission.canBook || permission.canManage)
            .accessibilityIdentifier("permissionView_\(name)")
        Toggle("Book", isOn: binding(permission, \.canBook))
            .accessibilityIdentifier("permissionBook_\(name)")
        Toggle("Manage", isOn: binding(permission, \.canManage))
            .accessibilityIdentifier("permissionManage_\(name)")
    }

    private func binding(_ permission: InstrumentPermissionDTO, _ keyPath: KeyPath<InstrumentPermissionDTO, Bool>) -> Binding<Bool> {
        Binding(
            get: { permission[keyPath: keyPath] },
            set: { value in
                Task {
                    let request = UpdateInstrumentPermissionRequest(
                        canView: keyPath == \.canView ? value : permission.canView,
                        canBook: keyPath == \.canBook ? value : permission.canBook,
                        canManage: keyPath == \.canManage ? value : permission.canManage
                    )
                    await update(permission, request)
                }
            }
        )
    }

    private var service: InstrumentManagementSyncService { appSession.makeSyncServices().instrumentManagementSync }

    private func load() async {
        defer { isLoading = false }
        do {
            permissions = try await service.permissions(instrumentServerID: instrumentServerID)
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func search() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = []
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let granted = Set(permissions.map(\.user))
        let found = (try? await appSession.makeSyncServices().userProfileSync.searchUsers(query: trimmed)) ?? []
        results = found.filter { !granted.contains($0.id) }
    }

    private func grant(_ user: UserDTO) async {
        do {
            let created = try await service.grantPermission(instrumentServerID: instrumentServerID, userServerID: user.id)
            permissions.append(created)
            query = ""
            results = []
            errorMessage = nil
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func update(_ permission: InstrumentPermissionDTO, _ request: UpdateInstrumentPermissionRequest) async {
        do {
            let updated = try await service.updatePermission(id: permission.id, request: request)
            permissions = permissions.map { $0.id == updated.id ? updated : $0 }
            errorMessage = nil
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func revoke(_ permission: InstrumentPermissionDTO) async {
        do {
            try await service.revokePermission(id: permission.id)
            permissions.removeAll { $0.id == permission.id }
            errorMessage = nil
        } catch {
            errorMessage = error.userFacingMessage
        }
    }
}

struct MaintenanceLogFilesView: View {
    let maintenanceLogServerID: Int64
    let title: String

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var attachments: [MaintenanceLogAnnotationDTO] = []
    @State private var noteText = ""
    @State private var isBusy = true
    @State private var isShowingPicker = false
    @State private var errorMessage: String?
    @FocusState private var isNoteFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("maintenanceAttachmentsError")
                }
                Section("Notes & Files") {
                    if attachments.isEmpty && !isBusy {
                        Text("No notes or files yet.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(attachments) { attachment in
                        attachmentRow(attachment)
                    }
                    if isBusy {
                        ProgressView()
                    }
                }
                Section("Add a Note") {
                    TextField("Note", text: $noteText, axis: .vertical)
                        .lineLimit(2...6)
                        .focused($isNoteFocused)
                        .accessibilityIdentifier("maintenanceNoteField")
                    Button("Add Note") { Task { await addNote() } }
                        .disabled(noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isBusy)
                        .accessibilityIdentifier("addMaintenanceNoteButton")
                    Button {
                        isNoteFocused = false
                        if let fixture = UITestPickedFile.url() {
                            Task { await upload(url: fixture) }
                        } else {
                            isShowingPicker = true
                        }
                    } label: {
                        Label("Attach File…", systemImage: "paperclip")
                    }
                    .disabled(isBusy)
                    .accessibilityIdentifier("attachMaintenanceFileButton")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("closeMaintenanceAttachmentsButton")
                }
            }
            .task { await reload() }
            .fileImporter(isPresented: $isShowingPicker, allowedContentTypes: [.item]) { outcome in
                switch outcome {
                case .success(let url): Task { await upload(url: url) }
                case .failure(let error): errorMessage = error.localizedDescription
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 440)
        #endif
    }

    private func attachmentRow(_ attachment: MaintenanceLogAnnotationDTO) -> some View {
        HStack(alignment: .top) {
            Image(systemName: attachment.isText ? "text.alignleft" : "doc")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.isText ? (attachment.annotationText ?? "") : (attachment.annotationName ?? attachment.annotationText ?? "File"))
                if let created = attachment.createdAt {
                    Text(String(created.prefix(10))).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let fileURL = attachment.fileUrl, let url = URL(string: fileURL) {
                Button("Open") { openURL(url) }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("openMaintenanceAttachment_\(attachment.id)")
            }
            Button(role: .destructive) {
                Task { await delete(attachment) }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Delete attachment")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("maintenanceAttachment_\(attachment.id)")
    }

    private var service: InstrumentManagementSyncService { appSession.makeSyncServices().instrumentManagementSync }

    private func reload() async {
        isBusy = true
        defer { isBusy = false }
        do {
            attachments = try await service.maintenanceAttachments(maintenanceLogServerID: maintenanceLogServerID)
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func addNote() async {
        let text = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isNoteFocused = false
        do {
            try await service.addMaintenanceNote(maintenanceLogServerID: maintenanceLogServerID, text: text)
            noteText = ""
            errorMessage = nil
            await reload()
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func upload(url: URL) async {
        isBusy = true
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let mimeType = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            try await service.uploadMaintenanceAttachment(
                maintenanceLogServerID: maintenanceLogServerID, fileName: url.lastPathComponent, mimeType: mimeType, data: data
            )
            errorMessage = nil
            await reload()
        } catch {
            isBusy = false
            errorMessage = error.userFacingMessage
        }
    }

    private func delete(_ attachment: MaintenanceLogAnnotationDTO) async {
        do {
            try await service.deleteMaintenanceAttachment(id: attachment.id)
            attachments.removeAll { $0.id == attachment.id }
        } catch {
            errorMessage = error.userFacingMessage
        }
    }
}

struct InstrumentFilesView: View {
    let instrumentServerID: Int64
    let instrumentName: String
    let canManage: Bool

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var folders: [AnnotationFolderDTO] = []
    @State private var files: [InstrumentFileDTO] = []
    @State private var selectedFolderID: Int64?
    @State private var fileDescription = ""
    @State private var isBusy = true
    @State private var isShowingPicker = false
    @State private var errorMessage: String?
    @State private var pendingDelete: InstrumentFileDTO?
    @FocusState private var isDescriptionFocused: Bool

    private var selectedFolder: AnnotationFolderDTO? {
        folders.first { $0.id == selectedFolderID }
    }

    private var folderFiles: [InstrumentFileDTO] {
        files.filter { $0.folder == selectedFolderID }
    }

    private var canUploadHere: Bool {
        guard canManage, let folder = selectedFolder else { return false }
        return folder.folderName != "Maintenance" || appSession.isStaff
    }

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("instrumentFilesError")
                }
                if folders.isEmpty && !isBusy {
                    Text("This instrument has no document folders. Ask an administrator to set up Manuals, Certificates and Maintenance folders.")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("instrumentFilesNoFolders")
                } else if !folders.isEmpty {
                    Picker("Folder", selection: $selectedFolderID) {
                        ForEach(folders) { folder in
                            Text(folder.folderName).tag(Optional(folder.id))
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("instrumentFilesFolderPicker")
                    Section(selectedFolder?.folderName ?? "Files") {
                        if folderFiles.isEmpty && !isBusy {
                            Text("No documents in this folder.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(folderFiles) { file in
                            fileRow(file)
                        }
                        if isBusy {
                            ProgressView()
                        }
                    }
                    if canUploadHere {
                        Section("Upload a Document") {
                            TextField("Description (optional)", text: $fileDescription)
                                .focused($isDescriptionFocused)
                                .accessibilityIdentifier("instrumentFileDescriptionField")
                            Button {
                                isDescriptionFocused = false
                                if let fixture = UITestPickedFile.url() {
                                    Task { await upload(url: fixture) }
                                } else {
                                    isShowingPicker = true
                                }
                            } label: {
                                Label("Upload to \(selectedFolder?.folderName ?? "Folder")…", systemImage: "square.and.arrow.up")
                            }
                            .disabled(isBusy)
                            .accessibilityIdentifier("uploadInstrumentFileButton")
                        }
                    } else if canManage, selectedFolder?.folderName == "Maintenance" {
                        Text("Only staff can upload to the Maintenance folder.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("\(instrumentName) Files")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("closeInstrumentFilesButton")
                }
            }
            .task { await reload() }
            .fileImporter(isPresented: $isShowingPicker, allowedContentTypes: [.item]) { outcome in
                switch outcome {
                case .success(let url): Task { await upload(url: url) }
                case .failure(let error): errorMessage = error.localizedDescription
                }
            }
            .confirmationDialog(
                "Delete \(pendingDelete?.displayName ?? "document")?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    if let file = pendingDelete { Task { await delete(file) } }
                }
                .accessibilityIdentifier("confirmDeleteInstrumentFileButton")
                Button("Cancel", role: .cancel) {}
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 440)
        #endif
    }

    private func fileRow(_ file: InstrumentFileDTO) -> some View {
        HStack(alignment: .top) {
            Image(systemName: file.annotationType == "image" ? "photo" : "doc")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.displayName)
                if let text = file.annotationText, !text.isEmpty, text != file.displayName {
                    Text(text).font(.caption).foregroundStyle(.secondary)
                }
                if let created = file.createdAt {
                    Text(String(created.prefix(10))).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let fileURL = file.fileUrl, let url = URL(string: fileURL) {
                Button("Open") { openURL(url) }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("openInstrumentFile_\(file.id)")
            }
            if canManage {
                Button(role: .destructive) {
                    pendingDelete = file
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Delete document")
                .accessibilityIdentifier("deleteInstrumentFile_\(file.id)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("instrumentFile_\(file.id)")
    }

    private var service: InstrumentManagementSyncService { appSession.makeSyncServices().instrumentManagementSync }

    private func reload() async {
        isBusy = true
        defer { isBusy = false }
        do {
            if folders.isEmpty {
                folders = try await service.instrumentFolders(instrumentServerID: instrumentServerID)
                if selectedFolderID == nil { selectedFolderID = folders.first?.id }
            }
            files = try await service.instrumentFiles(instrumentServerID: instrumentServerID)
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func upload(url: URL) async {
        guard let folderID = selectedFolderID else { return }
        isBusy = true
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let mimeType = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            try await service.uploadInstrumentFile(
                instrumentServerID: instrumentServerID,
                folderServerID: folderID,
                description: fileDescription.trimmingCharacters(in: .whitespacesAndNewlines),
                fileName: url.lastPathComponent,
                mimeType: mimeType,
                data: data
            )
            fileDescription = ""
            errorMessage = nil
            await reload()
        } catch {
            isBusy = false
            errorMessage = error.userFacingMessage
        }
    }

    private func delete(_ file: InstrumentFileDTO) async {
        pendingDelete = nil
        do {
            try await service.deleteInstrumentFile(id: file.id)
            files.removeAll { $0.id == file.id }
        } catch {
            errorMessage = error.userFacingMessage
        }
    }
}
