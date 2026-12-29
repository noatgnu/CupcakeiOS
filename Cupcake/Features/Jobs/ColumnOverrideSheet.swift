import CupcakeNetworking
import CupcakeSync
import SwiftUI
import UniformTypeIdentifiers

struct ColumnOverrideSheet: View {
    let tableServerID: Int64
    let onApplied: () async -> Void

    @Environment(AppSession.self) private var appSession
    @Environment(\.dismiss) private var dismiss

    private enum Step {
        case pickFile
        case mapping
        case preview
        case done
    }

    @State private var step: Step = .pickFile
    @State private var algorithm: ColumnOverrideAlgorithm = .name
    @State private var options = ColumnOverrideOptions()
    @State private var fileName = ""
    @State private var fileData = Data()
    @State private var mapping: ColumnOverrideMapping?
    @State private var fileRowCount: Int?
    @State private var tableSampleCount: Int?
    @State private var preview: ColumnOverridePreview?
    @State private var result: ColumnOverrideCommitResult?
    @State private var isBusy = false
    @State private var isShowingPicker = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("columnOverrideError")
                }
                switch step {
                case .pickFile: pickFileSections
                case .mapping: mappingSections
                case .preview: previewSections
                case .done: doneSections
                }
            }
            .formStyle(.grouped)
            .disabled(isBusy)
            .navigationTitle("Override Columns")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(step == .done ? "Done" : "Cancel") { dismiss() }
                        .accessibilityIdentifier(step == .done ? "doneColumnOverrideButton" : "cancelColumnOverrideButton")
                }
                if step == .mapping || step == .preview {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            Task { step == .mapping ? await runPreview() : await commit() }
                        } label: {
                            if isBusy {
                                ProgressView()
                            } else {
                                Text(step == .mapping ? "Preview" : "Apply")
                            }
                        }
                        .disabled(isBusy || (step == .mapping && (mapping?.mappedCount ?? 0) == 0)
                            || (step == .preview && !(preview.map(changesAnything) ?? false)))
                        .accessibilityIdentifier(step == .mapping ? "previewColumnOverrideButton" : "commitColumnOverrideButton")
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 460)
        #endif
        .fileImporter(
            isPresented: $isShowingPicker,
            allowedContentTypes: [.tabSeparatedText, .commaSeparatedText, .plainText, .spreadsheet, .data]
        ) { outcome in
            switch outcome {
            case .success(let url): Task { await load(url: url) }
            case .failure(let error): errorMessage = error.localizedDescription
            }
        }
    }

    private func changesAnything(_ preview: ColumnOverridePreview) -> Bool {
        !preview.columnsMatched.isEmpty || !preview.columnsToAdd.isEmpty
    }

    @ViewBuilder
    private var pickFileSections: some View {
        Section {
            Text("Replace whole columns with the values in a TSV, CSV or Excel file that has one row per sample, in table order.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        Section("Options") {
            Picker("Initial mapping", selection: $algorithm) {
                ForEach(ColumnOverrideAlgorithm.allCases) { Text($0.label).tag($0) }
            }
            .accessibilityIdentifier("columnOverrideAlgorithmPicker")
            Toggle("Update default values", isOn: $options.updateValue)
                .accessibilityIdentifier("columnOverrideUpdateValueToggle")
            Toggle("Update per-sample values", isOn: $options.updateModifiers)
                .accessibilityIdentifier("columnOverrideUpdateModifiersToggle")
            Toggle("Normalise ontology terms when applying", isOn: $options.normalizeOntology)
                .accessibilityIdentifier("columnOverrideNormalizeToggle")
        }
        Section {
            Button {
                if let fixture = UITestPickedFile.url() {
                    Task { await load(url: fixture) }
                } else {
                    isShowingPicker = true
                }
            } label: {
                if isBusy {
                    ProgressView()
                } else {
                    Label("Choose File…", systemImage: "doc.badge.plus")
                }
            }
            .accessibilityIdentifier("chooseOverrideFileButton")
        }
    }

    @ViewBuilder
    private var mappingSections: some View {
        if let mapping {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(fileName).font(.headline)
                    Text(summary(mapping)).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Columns") {
                ForEach(mapping.headers, id: \.fileColIndex) { header in
                    Picker(header.header, selection: Binding(
                        get: { mapping.choice(for: header.fileColIndex) },
                        set: { self.mapping = mapping.with(header.fileColIndex, $0) }
                    )) {
                        ForEach(mapping.tableColumns) { column in
                            Text(column.columnName).tag(ColumnOverrideChoice.existing(column.columnId))
                        }
                        Text("Create new column").tag(ColumnOverrideChoice.createNew)
                        Text("Ignore").tag(ColumnOverrideChoice.ignore)
                    }
                    .accessibilityIdentifier("columnOverrideTarget_\(header.header)")
                }
            }
        }
    }

    private func summary(_ mapping: ColumnOverrideMapping) -> String {
        var parts: [String] = []
        if let fileRowCount, let tableSampleCount {
            parts.append("\(fileRowCount) rows in the file, \(tableSampleCount) samples in the table.")
        }
        parts.append("\(mapping.mappedCount) of \(mapping.headers.count) file columns will be used, \(mapping.newColumnCount) as new columns.")
        return parts.joined(separator: " ")
    }

    @ViewBuilder
    private var previewSections: some View {
        if let preview {
            if !preview.warnings.isEmpty {
                Section("Warnings") {
                    ForEach(preview.warnings, id: \.self) { Text($0).foregroundStyle(.orange) }
                }
            }
            if !changesAnything(preview) {
                Section { Text("No columns would change.") }
            }
            if !preview.columnsMatched.isEmpty {
                Section("Columns to update (\(preview.columnsMatched.count))") {
                    ForEach(Array(preview.columnsMatched.enumerated()), id: \.offset) { _, column in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(column.columnName ?? column.fileHeader ?? "Column").font(.headline)
                            if let newValue = column.newValue, !newValue.isEmpty {
                                Text("Default: \(newValue)").font(.caption)
                            }
                            if let modifiers = column.newModifiers, !modifiers.isEmpty {
                                Text(modifiers.map { "samples \($0.samples ?? ""): \($0.value ?? "")" }.joined(separator: "; "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("columnOverrideChange_\(column.columnName ?? "")")
                    }
                }
            }
            if !preview.columnsToAdd.isEmpty {
                Section("Columns to add (\(preview.columnsToAdd.count))") {
                    ForEach(Array(preview.columnsToAdd.enumerated()), id: \.offset) { _, column in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(column.fileHeader ?? "Column").font(.headline)
                            if let newValue = column.newValue, !newValue.isEmpty {
                                Text("Default: \(newValue)").font(.caption)
                            }
                            if let warning = column.warning, !warning.isEmpty {
                                Text(warning).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("columnOverrideAdd_\(column.fileHeader ?? "")")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var doneSections: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Label("Columns updated", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.headline)
                Text("\(result?.columnsUpdated ?? 0) updated, \(result?.columnsAdded ?? 0) added.")
                if let message = result?.message, !message.isEmpty {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("columnOverrideResult")
        }
    }

    private func load(url: URL) async {
        isBusy = true
        defer { isBusy = false }
        errorMessage = nil
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let suggestion = try await appSession.makeSyncServices().metadataToolsSync.suggestColumnMapping(
                tableServerID: tableServerID, fileName: url.lastPathComponent, fileData: data, algorithm: algorithm
            )
            fileName = url.lastPathComponent
            fileData = data
            fileRowCount = suggestion.fileRowCount
            tableSampleCount = suggestion.tableSampleCount
            mapping = ColumnOverrideMapping(suggestion: suggestion)
            step = .mapping
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func runPreview() async {
        guard let mapping else { return }
        isBusy = true
        defer { isBusy = false }
        errorMessage = nil
        do {
            preview = try await appSession.makeSyncServices().metadataToolsSync.previewColumnOverride(
                tableServerID: tableServerID, fileName: fileName, fileData: fileData, mapping: mapping, options: options
            )
            step = .preview
        } catch {
            errorMessage = error.userFacingMessage
        }
    }

    private func commit() async {
        guard let mapping else { return }
        isBusy = true
        defer { isBusy = false }
        errorMessage = nil
        do {
            result = try await appSession.makeSyncServices().metadataToolsSync.commitColumnOverride(
                tableServerID: tableServerID, fileName: fileName, fileData: fileData, mapping: mapping, options: options
            )
            step = .done
            await onApplied()
        } catch {
            errorMessage = error.userFacingMessage
        }
    }
}
