import SwiftUI

struct MetadataFillSeriesSheet: View {
    let rangeDescription: String
    @Binding var config: MetadataFillSeriesConfig
    let onApply: (MetadataFillSeriesConfig) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Range") {
                    Text(rangeDescription)
                        .foregroundStyle(.secondary)
                }
                Section("Series Pattern") {
                    TextField("Template (use {n})", text: $config.template)
                        .accessibilityIdentifier("fillSeriesTemplateField")
                    Stepper("Start: \(config.startNumber)", value: $config.startNumber, in: -10000...100000)
                    Stepper("Step: \(config.step)", value: $config.step, in: -1000...1000)
                    Stepper("Zero-pad width: \(config.zeroPadWidth)", value: $config.zeroPadWidth, in: 0...8)
                }
                Section("Preview") {
                    let previewValues = (0..<4).map { config.value(atOffset: $0) }
                    Text(previewValues.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("fillSeriesPreviewText")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Fill Series")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply(config)
                        dismiss()
                    }
                    .accessibilityIdentifier("applyFillSeriesButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 340)
        #endif
    }
}

struct MetadataTSVPastePreviewSheet: View {
    @Binding var rawTSV: String
    let columns: [MetadataEditableColumn]
    let sampleCount: Int
    let startCoord: MetadataCellCoord
    var ontologyLookup: ((String, [String]) -> Bool)? = nil
    var onRefreshOntologyCache: ((String) async -> Void)? = nil
    let onApply: ([MetadataColumnPatch]) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isEditingTSV: Bool

    private var preview: TSVPastePreview {
        MetadataSpreadsheetEngine.previewTSVPaste(
            rawTSV: rawTSV,
            columns: columns,
            sampleCount: sampleCount,
            startCoord: startCoord,
            ontologyLookup: ontologyLookup
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tab-Separated Text (Excel / TSV)") {
                    TextEditor(text: $rawTSV)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 80, maxHeight: 140)
                        .accessibilityIdentifier("tsvPasteInputField")
                        .focused($isEditingTSV)
                }
                Section("Summary") {
                    LabeledContent("Editable cells", value: "\(preview.editableCellCount)")
                    if preview.flaggedCellCount > 0 {
                        LabeledContent("Flagged values") {
                            Text("\(preview.flaggedCellCount)")
                                .foregroundStyle(.red)
                        }
                        .accessibilityIdentifier("tsvPasteFlaggedCount")
                    }
                    if preview.skippedLockedCount > 0 {
                        LabeledContent("Locked (skipped)", value: "\(preview.skippedLockedCount)")
                    }
                    if preview.truncatedRowCount > 0 || preview.truncatedColumnCount > 0 {
                        Text("Ignored \(preview.truncatedRowCount) extra row(s) and \(preview.truncatedColumnCount) extra column(s) beyond table bounds.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Preview (\(preview.cells.count) cells)") {
                    if preview.cells.isEmpty {
                        Text("Paste tab-separated rows from Excel above to preview changes.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(preview.cells.prefix(120)) { cell in
                            HStack(alignment: .top, spacing: 8) {
                                if cell.isLocked {
                                    Image(systemName: "lock.fill")
                                        .foregroundStyle(.secondary)
                                } else if cell.validationError != nil {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(.red)
                                } else {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(cell.columnName) · Sample \(cell.sampleIndex)")
                                        .font(.caption.bold())
                                    Text("\(cell.oldValue.isEmpty ? "(empty)" : cell.oldValue) -> \(cell.newValue.isEmpty ? "(empty)" : cell.newValue)")
                                        .font(.caption)
                                        .foregroundStyle(cell.isLocked ? .secondary : .primary)
                                    if cell.isLocked {
                                        Text("Locked cell (will be skipped)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    } else if let error = cell.validationError {
                                        Text(error)
                                            .font(.caption2)
                                            .foregroundStyle(.red)
                                    }
                                }
                            }
                            .accessibilityIdentifier("tsvPastePreviewRow_\(cell.id)")
                        }
                        if preview.cells.count > 120 {
                            Text("Showing first 120 of \(preview.cells.count) cells.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Paste Preview")
            .toolbar {
                #if os(iOS)
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isEditingTSV = false }
                        .accessibilityIdentifier("tsvPasteKeyboardDoneButton")
                }
                #endif
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if preview.flaggedCellCount > 0 && preview.validEditableCellCount > 0 {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Paste Valid Only (\(preview.validEditableCellCount))") {
                            onApply(preview.patches(includeFlagged: false))
                            dismiss()
                        }
                        .accessibilityIdentifier("pasteValidOnlyTSVButton")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Paste All (\(preview.editableCellCount))") {
                        onApply(preview.patches(includeFlagged: true))
                        dismiss()
                    }
                    .disabled(preview.editableCellCount == 0)
                    .accessibilityIdentifier("pasteAllTSVButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 460)
        #endif
        .task(id: rawTSV) {
            await onRefreshOntologyCache?(rawTSV)
        }
    }
}

struct MetadataTableFindReplaceSheet: View {
    let columns: [MetadataEditableColumn]
    let sampleCount: Int
    let currentColumnKey: String?
    @Binding var scope: MetadataFindReplaceScope
    let onApply: ([MetadataColumnPatch]) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var findText = ""
    @State private var replaceText = ""
    @State private var caseSensitive = false
    @State private var wholeCell = false

    private var preview: MetadataFindReplacePreview {
        MetadataSpreadsheetEngine.previewFindReplace(
            columns: columns,
            sampleCount: sampleCount,
            scope: scope,
            currentColumnKey: currentColumnKey,
            findText: findText,
            replaceText: replaceText,
            caseSensitive: caseSensitive,
            wholeCell: wholeCell
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Scope") {
                    Picker("Scope", selection: $scope) {
                        ForEach(MetadataFindReplaceScope.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("findReplaceScopePicker")
                    if scope == .currentColumn, let currentColumnKey,
                       let col = columns.first(where: { $0.id == currentColumnKey }) {
                        LabeledContent("Column", value: col.title)
                    } else if scope == .currentColumn {
                        Text("Select a column first or switch to Whole Table.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Find & Replace") {
                    TextField("Find", text: $findText)
                        .accessibilityIdentifier("tableFindTextField")
                    TextField("Replace with", text: $replaceText)
                        .accessibilityIdentifier("tableReplaceTextField")
                    Toggle("Case sensitive", isOn: $caseSensitive)
                        .accessibilityIdentifier("tableFindCaseSensitiveToggle")
                    Toggle("Match whole cell", isOn: $wholeCell)
                        .accessibilityIdentifier("tableFindWholeCellToggle")
                }
                Section("Matches") {
                    LabeledContent("Will replace", value: "\(preview.matches.count) cell(s) in \(preview.affectedColumnCount) column(s)")
                        .accessibilityIdentifier("tableFindMatchCount")
                    if preview.skippedLockedCount > 0 {
                        LabeledContent("Locked (skipped)", value: "\(preview.skippedLockedCount)")
                    }
                    ForEach(preview.matches.prefix(60)) { match in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(match.columnName) · Sample \(match.sampleIndex)")
                                .font(.caption.bold())
                            Text("\(match.oldValue) -> \(match.newValue)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Find & Replace")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Replace All") {
                        onApply(preview.patches())
                        dismiss()
                    }
                    .disabled(preview.matches.isEmpty)
                    .accessibilityIdentifier("applyTableFindReplaceButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 420)
        #endif
    }
}
