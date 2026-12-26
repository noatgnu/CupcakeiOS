import CupcakeModels
import CupcakeSync
import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct BackupSettingsView: View {
    @Environment(AppSession.self) private var appSession

    @State private var isShowingExportSheet = false
    @State private var isShowingRestoreSheet = false
    @State private var isShowingReconcileSheet = false
    @State private var isShowingRecoveryZipImporter = false
    @State private var isRecoveringZip = false
    @State private var recoveryZipError: String?
    @State private var notebookPendingRemoval: RestoredNotebookSummary?
    @State private var lastVerifiedDate: Date?
    @State private var isExcludedExpanded = false
    @State private var isPausedExpanded = false

    private var activeNotebookTitle: String {
        if appSession.isTutorialNotebook {
            return "Tutorial Notebook"
        }
        if let instance = appSession.activeInstance {
            return instance.label
        }
        if let restored = appSession.activeRestoredNotebook {
            return restored.label
        }
        return "Offline Notebook"
    }

    var body: some View {
        Form {
            if let metadata = appSession.activeRestoredMetadata {
                restoredNotebookDetailsSection(metadata)
            }

            Section {
                LabeledContent("Active Notebook", value: activeNotebookTitle)
                if let lastVerifiedDate {
                    LabeledContent(
                        "Last Verified Backup",
                        value: lastVerifiedDate.formatted(date: .abbreviated, time: .shortened)
                    )
                } else {
                    LabeledContent("Last Verified Backup", value: "None recorded")
                }
                Button("Export Encrypted Backup…") {
                    isShowingExportSheet = true
                }
                .disabled(!appSession.canExportBackup && !appSession.isTutorialNotebook)
                .tutorialAnchor("backup.export", setAccessibilityIdentifier: false)
                .accessibilityIdentifier("exportBackupButton")
                if appSession.isTutorialNotebook {
                    Text("Export is simulated in the tutorial notebook, so no file is saved. Reconciliation is disabled.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Encrypted Backup Export")
            } footer: {
                Text("Backups are encrypted with a passphrase you choose and never stored by Cupcake. Save the .cupcakebackup file off this device (for example in iCloud Drive, Files, or an external drive) so your notebook survives app deletion or device loss.")
            }

            Section {
                Button("Restore from .cupcakebackup File…") {
                    isShowingRestoreSheet = true
                }
                .accessibilityIdentifier("restoreBackupButton")
                Button("Recover from Recovery ZIP…") {
                    isShowingRecoveryZipImporter = true
                }
                .disabled(isRecoveringZip)
                .accessibilityIdentifier("recoverFromZipButton")
                if isRecoveringZip {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Recovering notebook from ZIP…")
                    }
                }
                if let recoveryZipError {
                    Text(recoveryZipError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Restore & Recovery")
            } footer: {
                Text("Restoring opens the backup or recovery ZIP as an isolated offline notebook on this device without modifying existing notebooks or sending anything to a server.")
            }

            if !appSession.restoredNotebooks.isEmpty {
                Section("Restored Offline Notebooks") {
                    ForEach(appSession.restoredNotebooks) { notebook in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(notebook.label)
                                    if appSession.activeRestoredNotebook?.id == notebook.id {
                                        Text("Active")
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(.tint.opacity(0.15), in: Capsule())
                                    }
                                }
                                Text(restoredSubtitle(for: notebook))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if appSession.activeRestoredNotebook?.id != notebook.id {
                                Button("Open") {
                                    appSession.switchToRestoredNotebook(notebook)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .contextMenu {
                            if appSession.activeRestoredNotebook?.id != notebook.id {
                                Button("Open") {
                                    appSession.switchToRestoredNotebook(notebook)
                                }
                            }
                            Button("Delete Restored Copy", role: .destructive) {
                                notebookPendingRemoval = notebook
                            }
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                notebookPendingRemoval = notebook
                            }
                        }
                        .accessibilityActions {
                            if appSession.activeRestoredNotebook?.id != notebook.id {
                                Button("Open") {
                                    appSession.switchToRestoredNotebook(notebook)
                                }
                            }
                            Button("Delete Restored Copy", role: .destructive) {
                                notebookPendingRemoval = notebook
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .tutorialScreen("backupSettings")
        .navigationTitle("Backup & Restore")
        .onAppear {
            lastVerifiedDate = appSession.lastVerifiedBackupDate()
        }
        .onChange(of: appSession.activeContext) { _, _ in
            lastVerifiedDate = appSession.lastVerifiedBackupDate()
        }
        .sheet(isPresented: $isShowingExportSheet) {
            ExportBackupSheet { verifiedDate in
                appSession.recordVerifiedBackupDate(verifiedDate)
                lastVerifiedDate = verifiedDate
            }
        }
        .sheet(isPresented: $isShowingRestoreSheet) {
            RestoreBackupSheet()
        }
        .sheet(isPresented: $isShowingReconcileSheet) {
            if let metadata = appSession.activeRestoredMetadata {
                ReconcileRestoredNotebookSheet(
                    metadata: metadata,
                    restoredStoreURL: appSession.activeStoreURL
                )
            }
        }
        .fileImporter(
            isPresented: $isShowingRecoveryZipImporter,
            allowedContentTypes: [.zip],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    recoverFromZip(url)
                }
            case .failure(let error):
                recoveryZipError = error.localizedDescription
            }
        }
        .alert(
            "Delete \(notebookPendingRemoval?.label ?? "Restored Notebook")?",
            isPresented: Binding(
                get: { notebookPendingRemoval != nil },
                set: { if !$0 { notebookPendingRemoval = nil } }
            ),
            presenting: notebookPendingRemoval
        ) { notebook in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                appSession.removeRestoredNotebook(notebook)
            }
        } message: { _ in
            Text("This deletes the restored offline copy and its local attachments from this device. Your original .cupcakebackup file is not affected.")
        }
    }

    @ViewBuilder
    private func restoredNotebookDetailsSection(_ metadata: RestoredNotebookMetadata) -> some View {
        Section("Active Restored Offline Notebook") {
            LabeledContent("Name", value: metadata.label)
            LabeledContent("Restored", value: metadata.restoredAt.formatted(date: .abbreviated, time: .shortened))
            LabeledContent("Source Platform", value: metadata.sourcePlatform == .apple ? "Apple" : "Android")
            LabeledContent("Source App", value: "\(metadata.sourceAppVersion) (schema \(metadata.sourceSchemaVersion))")
            if let sourceURL = metadata.sourceBaseURL {
                LabeledContent("Source Server", value: sourceURL)
            }
            if let username = metadata.sourceUsername {
                LabeledContent("Source Account", value: username)
            }

            if !metadata.excludedAttachmentIDs.isEmpty {
                DisclosureGroup(
                    "Excluded Server Attachments (\(metadata.excludedAttachmentIDs.count))",
                    isExpanded: $isExcludedExpanded
                ) {
                    Text("These attachments were stored only on the source server when the backup was created and were not bundled in the backup file.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(metadata.excludedAttachmentIDs, id: \.self) { id in
                        Text(id)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !metadata.pausedPendingOperations.isEmpty {
                DisclosureGroup(
                    "Paused Unsynced Changes (\(metadata.pausedPendingOperations.count))",
                    isExpanded: $isPausedExpanded
                ) {
                    Text("Restored notebooks stay strictly offline. These pending changes from the source device are paused and will never be sent automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(metadata.pausedPendingOperations, id: \.id) { op in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(op.operation)
                                .font(.caption.bold())
                            Text("Target: \(op.targetKind.rawValue) (\(op.relatedId)) | Previous state: \(op.sourceState.rawValue)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if !appSession.knownInstances.isEmpty {
                Button("Reconnect & Reconcile with Server…") {
                    isShowingReconcileSheet = true
                }
                .accessibilityIdentifier("reconcileRestoredNotebookButton")
            }

            Button("Leave Restored Notebook") {
                appSession.leaveActiveInstance()
            }
        }
    }

    private func recoverFromZip(_ sourceURL: URL) {
        isRecoveringZip = true
        recoveryZipError = nil
        Task {
            defer { isRecoveringZip = false }
            do {
                let accessed = sourceURL.startAccessingSecurityScopedResource()
                let tempCopy = FileManager.default.temporaryDirectory
                    .appendingPathComponent("cupcake-recovery-zip-\(UUID().uuidString).zip")
                defer {
                    if accessed { sourceURL.stopAccessingSecurityScopedResource() }
                    try? FileManager.default.removeItem(at: tempCopy)
                }
                try FileManager.default.copyItem(at: sourceURL, to: tempCopy)
                let recovered = try NotebookRecoveryImport.recover(
                    from: tempCopy,
                    into: CupcakeApp.applicationSupportDirectory
                )
                appSession.registerRestoredNotebook(recovered.metadata.summary, openImmediately: true)
            } catch let failure as NotebookRecoveryImport.Failure {
                recoveryZipError = switch failure {
                case .invalidArchive: "This file is not a valid Cupcake recovery ZIP."
                case .unsupportedArchive: "This recovery ZIP format is not supported by this version of Cupcake."
                case .unreadableStore: "The notebook database inside the recovery ZIP could not be opened."
                case .sizeLimitExceeded: "The recovery ZIP exceeds the supported extraction size."
                }
            } catch {
                recoveryZipError = error.localizedDescription
            }
        }
    }

    private func restoredSubtitle(for notebook: RestoredNotebookSummary) -> String {
        var parts: [String] = []
        if let host = notebook.sourceBaseURL.flatMap(URL.init(string:))?.host {
            parts.append(host)
        }
        parts.append(notebook.restoredAt.formatted(date: .abbreviated, time: .omitted))
        if notebook.pausedOperationCount > 0 {
            parts.append("\(notebook.pausedOperationCount) paused")
        }
        return parts.joined(separator: " | ")
    }
}

private struct ExportBackupSheet: View {
    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss

    let onVerifiedExport: (Date) -> Void

    @State private var passphrase = ""
    @State private var confirmPassphrase = ""
    @State private var isPassphraseVisible = false
    @State private var serverAttachmentCandidates: [SyncedServerAttachmentCandidate] = []
    @State private var includeSyncedServerAttachments = true
    @State private var stage: NotebookBackupExportStage?
    @State private var prepareTask: Task<Void, Never>?
    @State private var preparedFile: NotebookBackupTransferFile?
    @State private var isShowingFileExporter = false
    @State private var errorMessage: String?
    @State private var completionMessage: String?

    private var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
    }

    private var canStartExport: Bool {
        prepareTask == nil
            && preparedFile == nil
            && passphrase.count >= 8
            && passphrase == confirmPassphrase
    }

    var body: some View {
        NavigationStack {
            Form {
                if let completionMessage {
                    Section("Export Complete") {
                        Text(completionMessage)
                        Button("Done") { dismiss() }
                            .accessibilityIdentifier("exportBackupDoneButton")
                    }
                    .tutorialScreen("backupExported")
                } else {
                    Section {
                        HStack {
                            Group {
                                if isPassphraseVisible {
                                    TextField("Passphrase (at least 8 characters)", text: $passphrase)
                                        #if os(iOS)
                                        .textInputAutocapitalization(.never)
                                        #endif
                                        .autocorrectionDisabled()
                                } else {
                                    SecureField("Passphrase (at least 8 characters)", text: $passphrase)
                                }
                            }
                            .accessibilityIdentifier("exportPassphraseField")
                            Button {
                                isPassphraseVisible.toggle()
                            } label: {
                                Image(systemName: isPassphraseVisible ? "eye.slash" : "eye")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel(isPassphraseVisible ? "Hide Passphrase" : "Show Passphrase")
                            .help(isPassphraseVisible ? "Hide Passphrase" : "Show Passphrase")
                        }
                        if isPassphraseVisible {
                            TextField("Confirm passphrase", text: $confirmPassphrase)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                #endif
                                .autocorrectionDisabled()
                                .accessibilityIdentifier("exportConfirmPassphraseField")
                        } else {
                            SecureField("Confirm passphrase", text: $confirmPassphrase)
                                .accessibilityIdentifier("exportConfirmPassphraseField")
                        }
                        if !confirmPassphrase.isEmpty && passphrase != confirmPassphrase {
                            Text("Passphrases do not match.")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    } header: {
                        Text("Encryption Passphrase")
                    } footer: {
                        Text("Cupcake never stores this passphrase. If you lose it, the backup cannot be opened or recovered.")
                    }

                    if !serverAttachmentCandidates.isEmpty {
                        Section {
                            if appSession.isAuthenticated && !appSession.isForceOffline {
                                Toggle(
                                    "Download synced server attachments (\(serverAttachmentCandidates.count))",
                                    isOn: $includeSyncedServerAttachments
                                )
                                .disabled(prepareTask != nil)
                                .accessibilityIdentifier("includeSyncedAttachmentsToggle")
                            }
                            Text(
                                appSession.isAuthenticated && !appSession.isForceOffline
                                    ? (includeSyncedServerAttachments
                                        ? "Cupcake will download \(serverAttachmentCandidates.count) synced media file(s) from the server before encrypting so they are available offline if restored."
                                        : "Metadata will still be backed up, and these \(serverAttachmentCandidates.count) server-only file(s) will be listed as excluded.")
                                    : "\(serverAttachmentCandidates.count) synced server attachment(s) are not stored on this device and will be listed as excluded while offline."
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        } header: {
                            Text("Synced Server Attachments")
                        }
                    }

                    Section {
                        Text("Store the exported .cupcakebackup file off this device (iCloud Drive, Files, external drive, or lab backup storage). Before saving, Cupcake verifies the encrypted archive can be decrypted and its hashes match.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let stage {
                        Section {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text(stage.label)
                            }
                        }
                    }

                    if let errorMessage {
                        Section {
                            Text(errorMessage)
                                .foregroundStyle(.red)
                        }
                    }

                    Section {
                        Button("Create & Verify Backup…") {
                            beginPrepare()
                        }
                        .disabled(!canStartExport)
                        .accessibilityIdentifier("beginExportBackupButton")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Export Encrypted Backup")
            #if os(macOS)
            .frame(minWidth: 460, minHeight: 380)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        prepareTask?.cancel()
                        discardPreparedFile()
                        dismiss()
                    }
                }
            }
            .fileExporter(
                isPresented: $isShowingFileExporter,
                item: preparedFile,
                contentTypes: [.cupcakeBackup],
                defaultFilename: NotebookBackupExport.defaultBackupFilename()
            ) { result in
                let summary = preparedFile?.summary
                discardPreparedFile()
                switch result {
                case .success(let destinationURL):
                    handleExportSuccess(destinationURL: destinationURL, summary: summary)
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            } onCancellation: {
                discardPreparedFile()
            }
            .onAppear {
                serverAttachmentCandidates = NotebookBackupExport.syncedServerAttachments(in: appSession.modelContainer)
            }
            .onDisappear {
                prepareTask?.cancel()
                discardPreparedFile()
            }
        }
    }

    private func beginPrepare() {
        guard canStartExport else { return }
        if appSession.isTutorialNotebook {
            beginSimulatedExport()
            return
        }
        guard appSession.canExportBackup else {
            errorMessage = "Backup export is disabled in the tutorial notebook."
            return
        }
        errorMessage = nil
        let storeURL = NotebookStoreUpdates.liveStoreURL(for: appSession.activeStoreURL)
        let contextKey = appSession.activeAttachmentContextKey
        let allowLegacy = !appSession.isRestoredNotebook && !appSession.isTutorialNotebook
        let chosenPassphrase = passphrase
        let version = appVersion
        let shouldDownload = includeSyncedServerAttachments
            && appSession.isAuthenticated
            && !appSession.isForceOffline
            && !serverAttachmentCandidates.isEmpty
        let candidates = shouldDownload ? serverAttachmentCandidates : []
        let services = shouldDownload ? appSession.makeSyncServices() : nil

        prepareTask = Task {
            defer {
                prepareTask = nil
                stage = nil
            }
            do {
                let transferFile = try await NotebookBackupExport.prepareVerified(
                    from: storeURL,
                    attachmentContextKey: contextKey,
                    allowLegacyAttachmentFallback: allowLegacy,
                    passphrase: chosenPassphrase,
                    appVersion: version,
                    serverAttachmentsToDownload: candidates,
                    downloadServerAttachment: services.map { sync in
                        { candidate, destination in
                            switch candidate.owner {
                            case .stepAnnotation:
                                return try await sync.stepAnnotationSync.downloadFile(clientID: candidate.clientID, to: destination)
                            case .sessionAnnotation:
                                return try await sync.sessionAnnotationSync.downloadFile(clientID: candidate.clientID, to: destination)
                            case .instrumentJobNote:
                                return try await sync.instrumentJobNoteSync.downloadFile(clientID: candidate.clientID, to: destination)
                            }
                        }
                    },
                    onStage: { newStage in
                        stage = newStage
                    }
                )
                if Task.isCancelled {
                    transferFile.discard()
                    return
                }
                passphrase = ""
                confirmPassphrase = ""
                preparedFile = transferFile
                isShowingFileExporter = true
            } catch {
                if !Task.isCancelled {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func beginSimulatedExport() {
        errorMessage = nil
        passphrase = ""
        confirmPassphrase = ""
        prepareTask = Task {
            defer { prepareTask = nil }
            try? await Task.sleep(for: .milliseconds(600))
            if Task.isCancelled { return }
            appSession.reportSimulatedTutorialAction("exported an encrypted backup")
            completionMessage = "Simulated in tutorial: the notebook was encrypted with your passphrase and verified. In your own notebook, Cupcake now asks where to save the .cupcakebackup file."
        }
    }

    private func handleExportSuccess(destinationURL: URL, summary: NotebookBackupExportSummary?) {
        let now = Date()
        if let summary {
            let readBack = NotebookBackupExport.verifySavedFile(
                at: destinationURL,
                expectedSHA256: summary.sha256,
                expectedByteCount: summary.byteCount
            )
            let formattedSize = ByteCountFormatter.string(fromByteCount: summary.byteCount, countStyle: .file)
            switch readBack {
            case .verified:
                onVerifiedExport(now)
                completionMessage = exportSuccessText(
                    formattedSize: formattedSize,
                    summary: summary,
                    readBackNote: "Saved copy read back and hash verified."
                )
            case .skippedUnavailable:
                onVerifiedExport(now)
                completionMessage = exportSuccessText(
                    formattedSize: formattedSize,
                    summary: summary,
                    readBackNote: "Encrypted archive verified before saving."
                )
            case .mismatch:
                errorMessage = "The saved file did not match the verified backup checksum. Please export again to a reliable location."
            }
        } else {
            onVerifiedExport(now)
            completionMessage = "Encrypted backup saved."
        }
    }

    private func exportSuccessText(
        formattedSize: String,
        summary: NotebookBackupExportSummary,
        readBackNote: String
    ) -> String {
        var lines = [
            "Encrypted backup saved (\(formattedSize)).",
            readBackNote,
            "Included \(summary.recordEntryCount) record tables and \(summary.attachmentEntryCount) attachments."
        ]
        if summary.downloadedServerAttachmentCount > 0 {
            lines.append("Downloaded \(summary.downloadedServerAttachmentCount) synced server attachment(s) for offline restore.")
        }
        if summary.failedServerAttachmentCount > 0 {
            lines.append("\(summary.failedServerAttachmentCount) server attachment(s) could not be downloaded and were listed as excluded.")
        } else if summary.excludedAttachmentCount > 0 {
            lines.append("\(summary.excludedAttachmentCount) server-only attachments were not stored locally and are listed as excluded.")
        }
        return lines.joined(separator: " ")
    }

    private func discardPreparedFile() {
        preparedFile?.discard()
        preparedFile = nil
    }
}
