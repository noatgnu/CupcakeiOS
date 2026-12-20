import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct RestoreBackupSheet: View {
    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss

    let initialFileURL: URL?

    @State private var selectedFileURL: URL?
    @State private var selectedFileName: String?
    @State private var passphrase = ""
    @State private var isPassphraseVisible = false
    @State private var customLabel = ""
    @State private var isShowingFileImporter = false
    @State private var isRestoring = false
    @State private var errorMessage: String?
    @State private var restoredMetadata: RestoredNotebookMetadata?

    init(initialFileURL: URL? = nil) {
        self.initialFileURL = initialFileURL
        _selectedFileURL = State(initialValue: initialFileURL)
        _selectedFileName = State(initialValue: initialFileURL?.lastPathComponent)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let restoredMetadata {
                    restoredSuccessSection(restoredMetadata)
                } else {
                    restoreFormSections
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Restore Encrypted Backup")
            #if os(macOS)
            .frame(minWidth: 460, minHeight: 420)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(restoredMetadata == nil ? "Cancel" : "Close") {
                        dismiss()
                    }
                    .disabled(isRestoring)
                }
            }
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: [.cupcakeBackup, .data],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let first = urls.first {
                        selectedFileURL = first
                        selectedFileName = first.lastPathComponent
                        errorMessage = nil
                    }
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    @ViewBuilder
    private var restoreFormSections: some View {
        Section("Backup File") {
            if let selectedFileName {
                LabeledContent("Selected File", value: selectedFileName)
            } else {
                Text("No .cupcakebackup file selected.")
                    .foregroundStyle(.secondary)
            }
            Button(selectedFileURL == nil ? "Choose Backup File…" : "Choose Different File…") {
                isShowingFileImporter = true
            }
            .disabled(isRestoring)
            .accessibilityIdentifier("chooseBackupFileButton")
        }

        Section("Passphrase") {
            HStack {
                Group {
                    if isPassphraseVisible {
                        TextField("Backup passphrase", text: $passphrase)
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                            .autocorrectionDisabled()
                    } else {
                        SecureField("Backup passphrase", text: $passphrase)
                    }
                }
                .accessibilityIdentifier("restorePassphraseField")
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
        }

        Section("Notebook Name (Optional)") {
            TextField("Leave blank to use source name", text: $customLabel)
                .accessibilityIdentifier("restoreLabelField")
        }

        Section {
            Text("Restored notebooks open completely offline as a separate local copy. Your existing notebooks stay untouched, and paused unsynced changes from the backup are never sent to any server automatically.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        if let errorMessage {
            Section {
                Text(errorMessage)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("restoreErrorMessage")
            }
        }

        Section {
            Button {
                startRestore()
            } label: {
                if isRestoring {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Decrypting and validating backup…")
                    }
                } else {
                    Text("Restore Offline Notebook")
                }
            }
            .disabled(isRestoring || selectedFileURL == nil || passphrase.isEmpty)
            .accessibilityIdentifier("confirmRestoreBackupButton")
        }
    }

    @ViewBuilder
    private func restoredSuccessSection(_ metadata: RestoredNotebookMetadata) -> some View {
        Section("Restore Complete") {
            LabeledContent("Notebook", value: metadata.label)
            LabeledContent("Source Platform", value: metadata.sourcePlatform == .apple ? "Apple" : "Android")
            LabeledContent("Source Version", value: "\(metadata.sourceAppVersion) (schema \(metadata.sourceSchemaVersion))")
            if let sourceURL = metadata.sourceBaseURL {
                LabeledContent("Source Server", value: sourceURL)
            }
            if let username = metadata.sourceUsername {
                LabeledContent("Source User", value: username)
            }
            LabeledContent("Sessions", value: "\(metadata.recordCounts["sessions"] ?? 0)")
            LabeledContent("Protocols", value: "\(metadata.recordCounts["protocols"] ?? 0)")
            LabeledContent("Annotations", value: "\(metadata.recordCounts["annotations"] ?? 0)")
            if !metadata.excludedAttachmentIDs.isEmpty {
                LabeledContent("Server-Only Attachments Not Included", value: "\(metadata.excludedAttachmentIDs.count)")
            }
            if !metadata.pausedPendingOperations.isEmpty {
                LabeledContent("Paused Unsynced Changes", value: "\(metadata.pausedPendingOperations.count)")
            }
        }

        Section {
            Text("This restored notebook is isolated and stays offline. No data has been sent to any server.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section {
            Button("Open Restored Notebook") {
                appSession.switchToRestoredNotebook(metadata.summary)
                dismiss()
            }
            .accessibilityIdentifier("openRestoredNotebookButton")
        }
    }

    private func startRestore() {
        guard let sourceURL = selectedFileURL, !passphrase.isEmpty else { return }
        isRestoring = true
        errorMessage = nil
        let chosenPassphrase = passphrase
        let chosenLabel = customLabel.trimmingCharacters(in: .whitespacesAndNewlines)

        Task {
            defer { isRestoring = false }
            do {
                let stagedCopy = try copySecurityScopedFileToTemp(sourceURL)
                defer { try? FileManager.default.removeItem(at: stagedCopy) }

                let result = try NotebookBackupRestore.restore(
                    from: stagedCopy,
                    passphrase: chosenPassphrase,
                    into: CupcakeApp.applicationSupportDirectory,
                    label: chosenLabel.isEmpty ? nil : chosenLabel
                )
                appSession.registerRestoredNotebook(result.metadata.summary, openImmediately: false)
                passphrase = ""
                restoredMetadata = result.metadata
            } catch let failure as NotebookBackupRestore.Failure {
                errorMessage = message(for: failure)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func copySecurityScopedFileToTemp(_ sourceURL: URL) throws -> URL {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }
        let tempCopy = FileManager.default.temporaryDirectory
            .appendingPathComponent("cupcake-import-\(UUID().uuidString).cupcakebackup")
        try FileManager.default.copyItem(at: sourceURL, to: tempCopy)
        return tempCopy
    }

    private func message(for failure: NotebookBackupRestore.Failure) -> String {
        switch failure {
        case .invalidPassphrase:
            "Enter the backup passphrase."
        case .authenticationFailed:
            "Wrong passphrase or the backup file was modified. Check your passphrase and try again."
        case .unsupportedVersion:
            "This backup was created with a newer Cupcake backup format. Update Cupcake before restoring it."
        case .unsupportedRecordType(let type):
            "This backup contains an unsupported record type (\(type)). Update Cupcake before restoring it."
        case .malformedBackup:
            "This file is not a valid or complete Cupcake backup."
        case .duplicateIdentifier:
            "The backup contains duplicate record identifiers and cannot be restored."
        case .danglingReference:
            "The backup has inconsistent cross-record links and cannot be restored."
        case .missingAttachment:
            "The backup is missing one or more required attachment files."
        case .insufficientSpace:
            "Not enough free storage space is available to restore this backup."
        }
    }
}
