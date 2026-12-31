import CupcakeModels
import CupcakeNetworking
import CupcakeOntology
import CupcakeSync
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct MetadataTableDetailWindowID: Codable, Hashable {
    let namespaceID: UUID
    let metadataTableServerID: Int64
    let jobClientID: UUID?
    let jobServerID: Int64?
}

struct MetadataTableDetailWindowContent: View {
    let windowID: MetadataTableDetailWindowID?
    let ontologyStore: ModelContainer

    @Query private var metadataTables: [CachedMetadataTable]
    @Query private var jobs: [CachedInstrumentJob]

    private var table: CachedMetadataTable? {
        guard let windowID else { return nil }
        return metadataTables.first { $0.serverID == windowID.metadataTableServerID }
    }

    private var job: CachedInstrumentJob? {
        guard let jobClientID = windowID?.jobClientID else { return nil }
        return jobs.first { $0.clientID == jobClientID }
    }

    var body: some View {
        if let windowID, let table {
            NavigationStack {
                MetadataTableDetailView(
                    metadataTableServerID: windowID.metadataTableServerID,
                    sampleCount: table.sampleCount,
                    canEdit: table.canEdit,
                    isTableLocked: table.isLocked,
                    jobServerID: windowID.jobServerID,
                    canEditStaffOnlyColumns: job?.canEditStaffOnlyColumns ?? (windowID.jobClientID == nil),
                    ontologyStore: ontologyStore
                )
                .closableWindowToolbar(id: "metadata-table-detail")
            }
            .tutorialOverlayHost(showsCompletionDialog: false)
        } else {
            ContentUnavailableView("Metadata Table Not Found", systemImage: "tablecells")
        }
    }
}

struct MetadataTableDetailView: View {
    let metadataTableServerID: Int64
    let sampleCount: Int
    let canEdit: Bool
    var isTableLocked: Bool = false
    let jobServerID: Int64?
    var canEditStaffOnlyColumns: Bool = true
    let ontologyStore: ModelContainer
    var onOpenInNewWindow: (() -> Void)? = nil

    @Environment(AppSession.self) private var appSession
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openWindow) private var openWindow
    @Environment(\.namespaceID) private var namespaceID
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    #endif
    @Query private var allColumns: [CachedMetadataColumn]
    @Query private var cachedSamplePools: [CachedSamplePool]
    @Query private var outboxEntries: [OutboxEntry]

    private enum WideLayoutMode: String, CaseIterable, Identifiable {
        case grid = "Grid"
        case grouped = "Grouped"
        var id: String { rawValue }
    }

    private enum PhoneViewMode: String, CaseIterable, Identifiable {
        case groups = "Groups"
        case sample = "Sample"
        case map = "Map"
        var id: String { rawValue }
    }

    private enum StaffOnlyFilter: String, CaseIterable {
        case all = "All"
        case user = "User"
        case staff = "Staff"
    }

    @AppStorage("metadataEditorWideLayout") private var wideLayoutRaw: String = WideLayoutMode.grid.rawValue
    @AppStorage(SDRFAnnotationTool.preferenceKey) private var includeAnnotationTool = false
    @State private var phoneViewMode: PhoneViewMode = .groups
    @State private var staffOnlyFilter: StaffOnlyFilter = .all
    @State private var columnFilter = ""
    @State private var needsAttentionOnly = false
    @State private var selectedRange: MetadataCellRange?
    @State private var isRangeSelectionMode = false
    @State private var spreadsheetSession = MetadataSpreadsheetSession()
    @State private var isShowingFillSeriesSheet = false
    @State private var fillSeriesConfig = MetadataFillSeriesConfig()
    @State private var isShowingPastePreviewSheet = false
    @State private var pasteRawTSV = ""
    @State private var pasteOntologyLookupCache: [String: Bool] = [:]
    @State private var tableOntologyLookupCache: [String: Bool] = [:]
    @State private var isShowingTableFindReplaceSheet = false
    @State private var tableFindReplaceScope: MetadataFindReplaceScope = .currentColumn
    @State private var expandedUniqueColumnIDs: Set<Int64> = []
    @State private var currentSampleIndex = 1
    @State private var overviewZoomStep = 0
    @State private var rulesByColumnID: [Int64: MetadataEditorColumnRules] = [:]
    @State private var samplePools: [SamplePoolDTO] = []
    @State private var isLoadingPools = false
    @State private var isShowingSamplePoolsSheet = false
    @State private var editingCell: MetadataCellEditTarget?
    @State private var isShowingAddColumnSheet = false
    @State private var isShowingNewSamplePoolSheet = false
    @State private var editingSamplePool: CachedSamplePool?
    @State private var columnSettingsTarget: CachedMetadataColumn?
    @State private var autofillTarget: CachedMetadataColumn?
    @State private var findReplaceTarget: CachedMetadataColumn?
    @State private var errorMessage: String?
    @State private var isShowingError = false
    @State private var isExportingSDRF = false
    @State private var isExportingExcel = false
    @State private var isShowingAsyncTaskCenter = false
    @State private var exportedTaskMessage: String?
    @State private var isShowingExportedTaskMessage = false
    @State private var isShowingImportPicker = false
    @State private var isImporting = false
    @State private var isShowingShareSheet = false
    @State private var isShowingValidationSheet = false
    @State private var isShowingColumnOverrideSheet = false
    @State private var isShowingReorderBySchemaSheet = false
    @State private var replaceExistingOnImport = false
    @State private var importScope: AsyncMetadataImportScope = .userMetadata
    @State private var pendingAsyncTaskCount = 0

    private var canImportStaffColumns: Bool {
        jobServerID != nil ? canEditStaffOnlyColumns : appSession.isStaff
    }

    private var isCompactPhone: Bool {
        #if os(macOS)
        false
        #else
        horizontalSizeClass == .compact
        #endif
    }

    private var wideLayoutBinding: Binding<WideLayoutMode> {
        Binding(
            get: { WideLayoutMode(rawValue: wideLayoutRaw) ?? .grid },
            set: { wideLayoutRaw = $0.rawValue }
        )
    }

    private var wideLayout: WideLayoutMode {
        WideLayoutMode(rawValue: wideLayoutRaw) ?? .grid
    }

    private var selectedCellBinding: Binding<MetadataGridCellSelection?> {
        Binding(
            get: {
                guard let focus = selectedRange?.focus, columns.indices.contains(focus.columnIndex) else {
                    return nil
                }
                return MetadataGridCellSelection(columnServerID: columns[focus.columnIndex].serverID, sampleIndex: focus.sampleIndex)
            },
            set: { newSelection in
                guard let newSelection,
                      let colIndex = columns.firstIndex(where: { $0.serverID == newSelection.columnServerID }) else {
                    selectedRange = nil
                    return
                }
                let coord = MetadataCellCoord(columnIndex: colIndex, sampleIndex: newSelection.sampleIndex)
                selectedRange = MetadataCellRange(anchor: coord, focus: coord)
            }
        )
    }

    private var activeColumnKey: String? {
        guard let focus = selectedRange?.focus, columns.indices.contains(focus.columnIndex) else {
            return columns.first.map { String($0.serverID) }
        }
        return String(columns[focus.columnIndex].serverID)
    }

    private func makeEditableColumns(_ source: [CachedMetadataColumn]) -> [MetadataEditableColumn] {
        source.map { column in
            MetadataEditableColumn(
                id: String(column.serverID),
                name: column.name,
                displayName: column.displayName,
                type: column.type,
                value: column.value,
                notApplicable: column.notApplicable,
                notAvailable: column.notAvailable,
                modifiers: column.modifiers.map { MetadataEditableModifier(samples: $0.samples, value: $0.value) },
                mandatory: column.mandatory,
                canEdit: canEditCell(column),
                rules: rulesByColumnID[column.serverID] ?? MetadataEditorColumnRules.from(column: column)
            )
        }
    }

    private func makeSpreadsheetBackend() -> ServerMetadataSpreadsheetBackend {
        ServerMetadataSpreadsheetBackend(
            visibleColumns: columns,
            allTableColumns: allTableColumns,
            sampleCount: sampleCount,
            rulesByColumnID: rulesByColumnID,
            canEditColumn: canEditCell,
            appSession: appSession,
            modelContext: modelContext
        )
    }

    private var pasteStartCoord: MetadataCellCoord {
        if let range = selectedRange {
            return MetadataCellCoord(
                columnIndex: min(range.columnRange.lowerBound, max(0, columns.count - 1)),
                sampleIndex: min(max(1, range.sampleRange.lowerBound), max(1, sampleCount))
            )
        }
        return MetadataCellCoord(columnIndex: 0, sampleIndex: 1)
    }

    private var selectedRangeSummary: String? {
        guard let range = selectedRange, !columns.isEmpty, sampleCount > 0 else { return nil }
        let startCol = columns[min(range.columnRange.lowerBound, columns.count - 1)]
        let endCol = columns[min(range.columnRange.upperBound, columns.count - 1)]
        let colText = range.columnRange.count == 1
            ? (startCol.displayName ?? startCol.name)
            : "\(startCol.displayName ?? startCol.name) to \(endCol.displayName ?? endCol.name)"
        let sampleText = range.sampleRange.count == 1
            ? "Sample \(range.sampleRange.lowerBound)"
            : "Samples \(range.sampleRange.lowerBound)-\(range.sampleRange.upperBound)"
        return "\(colText) · \(sampleText)"
    }

    private var contextEditable: Bool {
        appSession.isEditableInContext(serverID: metadataTableServerID > 0 ? metadataTableServerID : nil)
    }

    private var isEditable: Bool {
        canEdit && !isTableLocked && contextEditable
    }

    private var allTableColumns: [CachedMetadataColumn] {
        allColumns
            .filter { $0.metadataTableServerID == metadataTableServerID }
            .sorted { $0.columnPosition < $1.columnPosition }
    }

    private var outboxColumnStatus: (pending: [Int64: MetadataPendingColumnScope], conflict: Set<Int64>) {
        var pending: [Int64: MetadataPendingColumnScope] = [:]
        var conflict = Set<Int64>()
        let decoder = JSONDecoder()
        for entry in outboxEntries {
            guard entry.operationType == OutboxOperationType.updateMetadataColumnValue.rawValue
                    || entry.operationType == OutboxOperationType.bulkUpdateMetadataColumnValues.rawValue else {
                continue
            }
            if entry.operationType == OutboxOperationType.updateMetadataColumnValue.rawValue {
                guard let payload = try? decoder.decode(UpdateMetadataColumnValuePayload.self, from: entry.payloadJSON) else {
                    continue
                }
                if entry.status == OutboxEntryStatus.conflict.rawValue {
                    conflict.insert(payload.columnServerID)
                } else if entry.status != OutboxEntryStatus.rejected.rawValue {
                    let scope: MetadataPendingColumnScope
                    if payload.valueType == ColumnValueUpdateType.sampleSpecific.rawValue,
                       let indices = payload.sampleIndices, !indices.isEmpty {
                        scope = .samples(Set(indices))
                    } else {
                        scope = .allSamples
                    }
                    pending[payload.columnServerID] = pending[payload.columnServerID]?.merged(with: scope) ?? scope
                }
            } else {
                guard let payload = try? decoder.decode(BulkUpdateMetadataColumnValuesPayload.self, from: entry.payloadJSON) else {
                    continue
                }
                if entry.status == OutboxEntryStatus.conflict.rawValue {
                    conflict.insert(payload.columnServerID)
                } else if entry.status != OutboxEntryStatus.rejected.rawValue {
                    let scope = MetadataPendingColumnScope.samples(Set(payload.updates.map(\.sampleIndex)))
                    pending[payload.columnServerID] = pending[payload.columnServerID]?.merged(with: scope) ?? scope
                }
            }
        }
        return (pending, conflict)
    }

    private var tableOntologyLookup: ((String, [String]) -> Bool)? {
        guard !tableOntologyLookupCache.isEmpty else { return nil }
        let cache = tableOntologyLookupCache
        return { value, keys in
            let cacheKey = Self.pasteOntologyCacheKey(value: value, keys: keys)
            return cache[cacheKey] ?? true
        }
    }

    private var tableOntologyFingerprint: String {
        allTableColumns.map { col in
            let rules = rulesByColumnID[col.serverID] ?? MetadataEditorColumnRules.from(column: col)
            let keys = rules.effectiveOntologyKeys.joined(separator: ",")
            guard !keys.isEmpty else { return "" }
            let mods = col.modifiers.map { "\($0.samples)=\($0.value)" }.joined(separator: ";")
            return "\(col.serverID):\(keys):\(col.value ?? ""):\(mods)"
        }
        .filter { !$0.isEmpty }
        .joined(separator: "|")
    }

    private func canEditCell(_ column: CachedMetadataColumn) -> Bool {
        MetadataEditorEngine.canEditCell(
            tableCanEdit: canEdit,
            tableIsLocked: isTableLocked,
            contextEditable: contextEditable,
            readonly: column.readonly,
            hidden: column.hidden,
            staffOnly: column.staffOnly,
            canEditStaffOnlyColumns: canEditStaffOnlyColumns
        )
    }

    private func attentionColumnIDs(status: (pending: [Int64: MetadataPendingColumnScope], conflict: Set<Int64>)) -> Set<Int64> {
        var ids = Set<Int64>()
        let lookup = tableOntologyLookup
        for column in allTableColumns {
            let rules = rulesByColumnID[column.serverID] ?? MetadataEditorColumnRules.from(column: column)
            if MetadataEditorEngine.buildGroups(
                column: column,
                sampleCount: sampleCount,
                canEdit: canEditCell(column),
                pendingScope: status.pending[column.serverID],
                hasSyncConflict: status.conflict.contains(column.serverID),
                rules: rules,
                ontologyLookup: lookup
            ).needsAttention {
                ids.insert(column.serverID)
            }
        }
        return ids
    }

    private func filteredColumns(attentionIDs: Set<Int64>) -> [CachedMetadataColumn] {
        let staffFiltered: [CachedMetadataColumn]
        switch staffOnlyFilter {
        case .all: staffFiltered = allTableColumns
        case .user: staffFiltered = allTableColumns.filter { !$0.staffOnly }
        case .staff: staffFiltered = allTableColumns.filter { $0.staffOnly }
        }
        let searchFiltered = staffFiltered.filter {
            columnFilter.isEmpty || ($0.displayName ?? $0.name).localizedCaseInsensitiveContains(columnFilter)
        }
        guard needsAttentionOnly else { return searchFiltered }
        return searchFiltered.filter { attentionIDs.contains($0.serverID) }
    }

    private var columns: [CachedMetadataColumn] {
        let status = outboxColumnStatus
        return filteredColumns(attentionIDs: needsAttentionOnly ? attentionColumnIDs(status: status) : [])
    }

    private var attentionColumnCount: Int {
        attentionColumnIDs(status: outboxColumnStatus).count
    }

    private var sampleLabels: [Int: String] {
        MetadataEditorEngine.sampleLabels(columns: allTableColumns, sampleCount: sampleCount)
    }

    private var sortedCachedSamplePools: [CachedSamplePool] {
        cachedSamplePools
            .filter { $0.metadataTableServerID == metadataTableServerID }
            .sorted { $0.poolName < $1.poolName }
    }

    var body: some View {
        let status = outboxColumnStatus
        VStack(spacing: 0) {
            if isTableLocked {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.secondary)
                    Text("This metadata table is locked and read-only.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color.secondary.opacity(0.1))
                .accessibilityIdentifier("metadataTableLockedBanner")
            }

            if isCompactPhone {
                phoneFilterHeader
                Divider()
                switch phoneViewMode {
                case .groups:
                    Form {
                        if isEditable {
                            Section {
                                Button("Add Column") {
                                    isShowingAddColumnSheet = true
                                }
                                .accessibilityIdentifier("addMetadataColumnButton")
                            }
                        }
                        MetadataEditorGroupedView(
                            columns: columns,
                            sampleCount: sampleCount,
                            sampleLabels: sampleLabels,
                            rulesByColumnID: rulesByColumnID,
                            pendingSamplesByColumnID: status.pending,
                            conflictColumnIDs: status.conflict,
                            ontologyLookup: tableOntologyLookup,
                            needsAttentionOnly: needsAttentionOnly,
                            canEditColumn: canEditCell,
                            selectedCell: selectedCellBinding,
                            expandedUniqueColumnIDs: $expandedUniqueColumnIDs,
                            onEditGroup: { column, indices in
                                openCellEditor(column: column, sampleIndex: nil, sampleIndices: indices)
                            },
                            onOpenColumnSettings: { columnSettingsTarget = $0 },
                            onOpenColumnAutofill: { autofillTarget = $0 },
                            onOpenColumnFindReplace: { findReplaceTarget = $0 },
                            onDeleteColumn: isEditable ? { col in Task { await removeColumn(col) } } : nil
                        )
                        samplePoolsSection
                    }
                    .formStyle(.grouped)
                case .sample:
                    MetadataEditorSampleCardView(
                        columns: columns,
                        sampleCount: sampleCount,
                        sampleLabels: sampleLabels,
                        rulesByColumnID: rulesByColumnID,
                        pendingSamplesByColumnID: status.pending,
                        conflictColumnIDs: status.conflict,
                        ontologyLookup: tableOntologyLookup,
                        needsAttentionOnly: needsAttentionOnly,
                        canEditColumn: canEditCell,
                        currentSampleIndex: $currentSampleIndex,
                        onEditCell: { column, sampleIndex in
                            openCellEditor(column: column, sampleIndex: sampleIndex, sampleIndices: nil)
                        }
                    )
                case .map:
                    MetadataEditorOverviewMapView(
                        columns: columns,
                        sampleCount: sampleCount,
                        rulesByColumnID: rulesByColumnID,
                        pendingSamplesByColumnID: status.pending,
                        conflictColumnIDs: status.conflict,
                        ontologyLookup: tableOntologyLookup,
                        canEditColumn: canEditCell,
                        zoomStep: $overviewZoomStep,
                        onSelectColumn: { column in
                            columnFilter = column.displayName ?? column.name
                            phoneViewMode = .groups
                        }
                    )
                }
            } else {
                wideFilterHeader
                spreadsheetToolsBar
                Divider()
                if wideLayout == .grid {
                    MetadataEditorGridView(
                        columns: columns,
                        sampleCount: sampleCount,
                        sampleLabels: sampleLabels,
                        rulesByColumnID: rulesByColumnID,
                        pendingSamplesByColumnID: status.pending,
                        conflictColumnIDs: status.conflict,
                        ontologyLookup: tableOntologyLookup,
                        canEditColumn: canEditCell,
                        selectedRange: $selectedRange,
                        isRangeSelectionMode: $isRangeSelectionMode,
                        onEditCell: { column, sampleIndex in
                            openCellEditor(column: column, sampleIndex: sampleIndex, sampleIndices: nil)
                        },
                        onFillDown: { Task { await performFillDown() } },
                        onOpenFillSeries: { openFillSeriesSheet() },
                        onClearRange: { Task { await performClearRange() } },
                        onCopyTSV: { copySelectionAsTSV() },
                        onOpenPastePreview: { openPastePreviewSheet() },
                        onOpenFindReplace: { openTableFindReplace(scope: .currentColumn) },
                        onUndo: { Task { await performUndo() } },
                        onRedo: { Task { await performRedo() } },
                        onOpenColumnSettings: { columnSettingsTarget = $0 },
                        onOpenColumnAutofill: { autofillTarget = $0 },
                        onOpenColumnFindReplace: { findReplaceTarget = $0 },
                        onDeleteColumn: isEditable ? { col in Task { await removeColumn(col) } } : nil
                    )
                } else {
                    Form {
                        MetadataEditorGroupedView(
                            columns: columns,
                            sampleCount: sampleCount,
                            sampleLabels: sampleLabels,
                            rulesByColumnID: rulesByColumnID,
                            pendingSamplesByColumnID: status.pending,
                            conflictColumnIDs: status.conflict,
                            ontologyLookup: tableOntologyLookup,
                            needsAttentionOnly: needsAttentionOnly,
                            canEditColumn: canEditCell,
                            selectedCell: selectedCellBinding,
                            expandedUniqueColumnIDs: $expandedUniqueColumnIDs,
                            onEditGroup: { column, indices in
                                openCellEditor(column: column, sampleIndex: nil, sampleIndices: indices)
                            },
                            onOpenColumnSettings: { columnSettingsTarget = $0 },
                            onOpenColumnAutofill: { autofillTarget = $0 },
                            onOpenColumnFindReplace: { findReplaceTarget = $0 },
                            onDeleteColumn: isEditable ? { col in Task { await removeColumn(col) } } : nil
                        )
                        samplePoolsSection
                    }
                    .formStyle(.grouped)
                }
            }
        }
        .navigationTitle("Metadata Table")
        .focusedSceneValue(
            \.metadataSpreadsheetActions,
            MetadataSpreadsheetCommandActions(
                canEdit: isEditable,
                canUndo: spreadsheetSession.canUndo && !spreadsheetSession.isApplying,
                canRedo: spreadsheetSession.canRedo && !spreadsheetSession.isApplying,
                undoLabel: spreadsheetSession.undoLabel,
                redoLabel: spreadsheetSession.redoLabel,
                hasSelection: selectedRange != nil,
                undo: { Task { await performUndo() } },
                redo: { Task { await performRedo() } },
                copyTSV: { copySelectionAsTSV() },
                pasteTSV: { openPastePreviewSheet() },
                fillDown: { Task { await performFillDown() } },
                clearRange: { Task { await performClearRange() } },
                selectAll: { selectAllCells() },
                openFindReplace: { openTableFindReplace(scope: wideLayout == .grid ? .currentColumn : .wholeTable) }
            )
        )
        .overlay(alignment: .topLeading) {
            Text("\(pendingAsyncTaskCount)")
                .accessibilityIdentifier("pendingAsyncTaskCount")
                .frame(width: 0, height: 0)
                .clipped()
                .allowsHitTesting(false)
        }
        .toolbar {
            if !isCompactPhone {
                ToolbarItem {
                    Picker("Layout", selection: wideLayoutBinding) {
                        ForEach(WideLayoutMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("metadataTableViewModePicker")
                }
            }
            if let onOpenInNewWindow {
                ToolbarItem {
                    Button {
                        onOpenInNewWindow()
                    } label: {
                        Label("Open in New Window", systemImage: "macwindow.badge.plus")
                    }
                    .accessibilityIdentifier("openMetadataTableInWindowButton")
                    .help("Open in New Window")
                }
            }
            ToolbarItem {
                Menu {
                    Button {
                        Task { await submitExport(format: .sdrf) }
                    } label: {
                        if isExportingSDRF {
                            ProgressView()
                        } else {
                            Text("Export as SDRF")
                        }
                    }
                    .accessibilityIdentifier("exportSDRFButton")
                    .disabled(allTableColumns.isEmpty || isExportingSDRF || isExportingExcel)
                    Button {
                        Task { await submitExport(format: .excel) }
                    } label: {
                        if isExportingExcel {
                            ProgressView()
                        } else {
                            Text("Export as Excel")
                        }
                    }
                    .accessibilityIdentifier("exportExcelButton")
                    .disabled(allTableColumns.isEmpty || isExportingSDRF || isExportingExcel)
                    Toggle("Name Cupcake in the SDRF", isOn: $includeAnnotationTool)
                        .accessibilityIdentifier("includeAnnotationToolToggle")
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("exportMenu")
                .help("Export Table")
            }
            if isEditable {
                ToolbarItem {
                    Button {
                        isShowingShareSheet = true
                    } label: {
                        Label("Share", systemImage: "link")
                    }
                    .accessibilityIdentifier("shareMetadataTableButton")
                    .help("Share Table")
                }
                ToolbarItem {
                    Menu {
                        Toggle("Replace Existing Data", isOn: $replaceExistingOnImport)
                            .accessibilityIdentifier("importReplaceExistingToggle")
                        if canImportStaffColumns {
                            Picker("Columns to Import", selection: $importScope) {
                                ForEach(AsyncMetadataImportScope.allCases, id: \.self) { scope in
                                    Text(scope.displayName).tag(scope)
                                }
                            }
                            .accessibilityIdentifier("importScopePicker")
                        }
                        Button {
                            isShowingImportPicker = true
                        } label: {
                            if isImporting {
                                ProgressView()
                            } else {
                                Text("Choose SDRF File…")
                            }
                        }
                        .accessibilityIdentifier("importSDRFButton")
                        .disabled(isImporting)
                    } label: {
                        Label("Import", systemImage: "square.and.arrow.down")
                    }
                    .accessibilityIdentifier("importMenu")
                    .help("Import Table")
                }
                ToolbarItem {
                    Menu {
                        Button {
                            isShowingValidationSheet = true
                        } label: {
                            Label("Validate SDRF…", systemImage: "checkmark.seal")
                        }
                        .accessibilityIdentifier("validateSDRFButton")
                        Button {
                            isShowingColumnOverrideSheet = true
                        } label: {
                            Label("Override Columns from File…", systemImage: "doc.badge.arrow.up")
                        }
                        .accessibilityIdentifier("columnOverrideButton")
                        Button {
                            isShowingReorderBySchemaSheet = true
                        } label: {
                            Label("Reorder by Schema…", systemImage: "arrow.up.arrow.down")
                        }
                        .accessibilityIdentifier("reorderBySchemaButton")
                    } label: {
                        Label("Table Tools", systemImage: "wrench.and.screwdriver")
                    }
                    .accessibilityIdentifier("tableToolsMenu")
                    .help("Table Tools")
                }
            }
            ToolbarItem {
                Button {
                    if PlatformWindowPreference.prefersSeparateWindow {
                        PlatformWindowPreference.openOrFocusWindow(id: "async-task-center", namespaceID: namespaceID, using: openWindow)
                    } else {
                        isShowingAsyncTaskCenter = true
                    }
                } label: {
                    Label(
                        pendingAsyncTaskCount == 0 ? "Async Tasks" : "Async Tasks (\(pendingAsyncTaskCount))",
                        systemImage: pendingAsyncTaskCount == 0 ? "clock.arrow.circlepath" : "clock.badge.exclamationmark"
                    )
                }
                .accessibilityIdentifier("openAsyncTaskCenterButton")
                .help("Async Tasks")
            }
        }
        .alert("Error", isPresented: $isShowingError) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("Export Queued", isPresented: $isShowingExportedTaskMessage) {
            Button("OK") {}
        } message: {
            Text(exportedTaskMessage ?? "")
        }
        .sheet(isPresented: $isShowingAsyncTaskCenter) {
            NavigationStack {
                AsyncTaskCenterView()
            }
        }
        .sheet(isPresented: $isShowingShareSheet) {
            ShareMetadataTableSheet(metadataTableServerID: metadataTableServerID)
        }
        .sheet(isPresented: $isShowingValidationSheet) {
            TableValidationSheet(tableServerID: metadataTableServerID, taskID: nil)
        }
        .sheet(isPresented: $isShowingColumnOverrideSheet) {
            ColumnOverrideSheet(tableServerID: metadataTableServerID) {
                await refreshColumns()
            }
        }
        .sheet(isPresented: $isShowingReorderBySchemaSheet) {
            ReorderBySchemaSheet(target: .table(metadataTableServerID)) {
                await refreshColumns()
            }
        }
        .sheet(isPresented: $isShowingSamplePoolsSheet) {
            NavigationStack {
                Form {
                    samplePoolsSection
                }
                .formStyle(.grouped)
                .navigationTitle("Sample Pools")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { isShowingSamplePoolsSheet = false }
                    }
                }
            }
            #if os(macOS)
            .frame(minWidth: 420, minHeight: 360)
            #endif
        }
        .onChange(of: isShowingAsyncTaskCenter) { _, isShowing in
            if !isShowing {
                Task { await refreshAsyncTaskAttentionCount() }
            }
        }
        .fileImporter(isPresented: $isShowingImportPicker, allowedContentTypes: [.tabSeparatedText, .commaSeparatedText, .plainText, .data]) { result in
            switch result {
            case .success(let url):
                Task { await submitImport(fileURL: url) }
            case .failure(let error):
                errorMessage = error.localizedDescription
                isShowingError = true
            }
        }
        .sheet(item: $editingCell) { target in
            MetadataValueEditSheet(
                column: target.column,
                sampleIndex: target.sampleIndex,
                sampleIndices: target.sampleIndices,
                sampleCount: sampleCount,
                jobServerID: jobServerID,
                ontologyStore: ontologyStore
            )
        }
        .sheet(isPresented: $isShowingFillSeriesSheet) {
            MetadataFillSeriesSheet(
                rangeDescription: selectedRangeSummary ?? "Selected cells",
                config: $fillSeriesConfig
            ) { config in
                Task { await performFillSeries(config: config) }
            }
        }
        .sheet(isPresented: $isShowingPastePreviewSheet) {
            let editableColumns = makeEditableColumns(columns)
            MetadataTSVPastePreviewSheet(
                rawTSV: $pasteRawTSV,
                columns: editableColumns,
                sampleCount: sampleCount,
                startCoord: pasteStartCoord,
                ontologyLookup: pasteOntologyLookupCache.isEmpty ? nil : { value, keys in
                    let cacheKey = Self.pasteOntologyCacheKey(value: value, keys: keys)
                    return pasteOntologyLookupCache[cacheKey] ?? true
                },
                onRefreshOntologyCache: { raw in
                    await refreshPasteOntologyCache(rawTSV: raw, columns: editableColumns, startCoord: pasteStartCoord)
                }
            ) { patches in
                Task { await applySpreadsheetPatches(patches, label: "Paste TSV", recordUndo: true) }
            }
        }
        .sheet(isPresented: $isShowingTableFindReplaceSheet) {
            MetadataTableFindReplaceSheet(
                columns: makeEditableColumns(columns),
                sampleCount: sampleCount,
                currentColumnKey: activeColumnKey,
                scope: $tableFindReplaceScope
            ) { patches in
                Task { await applySpreadsheetPatches(patches, label: "Find & Replace", recordUndo: true) }
            }
        }
        .onChange(of: columns.map(\.serverID)) { oldIDs, newIDs in
            selectedRange = MetadataSpreadsheetEngine.remapRange(selectedRange, from: oldIDs, to: newIDs)
        }
        .onReceive(NotificationCenter.default.publisher(for: .metadataColumnUndoableEdit)) { notification in
            guard let payload = notification.object as? MetadataUndoableEditPayload,
                  payload.metadataTableServerID == metadataTableServerID else {
                return
            }
            spreadsheetSession.recordExternalEdit(label: payload.label, patches: [payload.patch])
        }
        .sheet(isPresented: $isShowingAddColumnSheet) {
            AddMetadataColumnSheet(tableServerID: metadataTableServerID, ontologyStore: ontologyStore) {
                await refreshColumns(reportErrors: false)
            }
        }
        .sheet(item: $columnSettingsTarget) { column in
            MetadataColumnSettingsSheet(column: column.asDTO) { _ in
                await refreshColumns(reportErrors: false)
            }
        }
        .sheet(item: $autofillTarget) { column in
            MetadataColumnAutofillSheet(
                column: column.asDTO,
                metadataTableServerID: metadataTableServerID,
                sampleCount: sampleCount,
                allColumns: columns.map(\.asDTO)
            ) {
                await refreshColumns(reportErrors: false)
            }
        }
        .sheet(item: $findReplaceTarget) { column in
            ColumnFindReplaceSheet(column: column.asDTO) {
                await refreshColumns(reportErrors: false)
            }
        }
        .sheet(isPresented: $isShowingNewSamplePoolSheet) {
            SamplePoolEditSheet(metadataTableServerID: metadataTableServerID, sampleCount: sampleCount)
        }
        .sheet(item: $editingSamplePool) { pool in
            SamplePoolEditSheet(metadataTableServerID: pool.metadataTableServerID, sampleCount: sampleCount, existingPool: pool)
        }
        .task {
            await refreshColumns(reportErrors: false)
            await loadPools(reportErrors: false)
        }
        .task(id: allTableColumns.count) {
            loadColumnTemplateRules()
        }
        .task(id: tableOntologyFingerprint) {
            await refreshTableOntologyCache()
        }
        .task {
            await refreshAsyncTaskAttentionCount()
            for await _ in await appSession.asyncTaskEvents() {
                await refreshAsyncTaskAttentionCount()
            }
        }
    }

    @ViewBuilder
    private var wideFilterField: some View {
        HStack(spacing: 6) {
            TextField("Filter columns", text: $columnFilter)
                .frame(minWidth: 220)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("metadataTableColumnFilterField")
            if !columnFilter.isEmpty {
                Button {
                    columnFilter = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear column filter")
            }
        }
    }

    @ViewBuilder
    private var wideHeaderActions: some View {
        Toggle(isOn: $needsAttentionOnly) {
            Label(
                attentionColumnCount > 0 ? "Needs attention (\(attentionColumnCount))" : "Needs attention",
                systemImage: "exclamationmark.triangle"
            )
        }
        .toggleStyle(.button)
        .tint(needsAttentionOnly ? .orange : .secondary)
        .accessibilityIdentifier("needsAttentionFilterButton")

        if wideLayout == .grid {
            Button {
                isShowingSamplePoolsSheet = true
            } label: {
                Label("Sample Pools (\(sortedCachedSamplePools.count))", systemImage: "square.stack.3d.down.right")
            }
            .accessibilityIdentifier("openSamplePoolsButton")
        }

        if isEditable {
            Button("Add Column") {
                isShowingAddColumnSheet = true
            }
            .accessibilityIdentifier("addMetadataColumnButton")
        }
    }

    private var wideFilterHeader: some View {
        VStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    wideFilterField
                    wideHeaderActions
                }
                VStack(alignment: .leading, spacing: 8) {
                    wideFilterField
                    HStack(spacing: 10) {
                        wideHeaderActions
                        Spacer(minLength: 0)
                    }
                }
            }
            if allTableColumns.contains(where: \.staffOnly) {
                Picker("Show", selection: $staffOnlyFilter) {
                    ForEach(StaffOnlyFilter.allCases, id: \.self) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("staffOnlyFilterPicker")
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var phoneFilterHeader: some View {
        VStack(spacing: 8) {
            Picker("Mode", selection: $phoneViewMode) {
                ForEach(PhoneViewMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("metadataPhoneViewModePicker")

            HStack(spacing: 8) {
                TextField("Filter columns", text: $columnFilter)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("metadataTableColumnFilterField")
                if !columnFilter.isEmpty {
                    Button {
                        columnFilter = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear column filter")
                }
                Toggle(isOn: $needsAttentionOnly) {
                    Label(
                        attentionColumnCount > 0 ? "\(attentionColumnCount)" : "Attention",
                        systemImage: "exclamationmark.triangle"
                    )
                }
                .toggleStyle(.button)
                .tint(needsAttentionOnly ? .orange : .secondary)
                .accessibilityLabel("Needs attention filter")
                .accessibilityIdentifier("needsAttentionFilterButton")
            }

            if allTableColumns.contains(where: \.staffOnly) {
                Picker("Show", selection: $staffOnlyFilter) {
                    ForEach(StaffOnlyFilter.allCases, id: \.self) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("staffOnlyFilterPicker")
            }

            phoneSpreadsheetToolsBar
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var spreadsheetToolsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if wideLayout == .grid {
                    Toggle(isOn: $isRangeSelectionMode) {
                        Label("Select Range", systemImage: "selection.pin.in.out")
                    }
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .accessibilityIdentifier("rangeSelectionModeButton")

                    if isEditable {
                        Button {
                            Task { await performFillDown() }
                        } label: {
                            Label("Fill Down", systemImage: "arrow.down.to.line")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(selectedRange == nil || spreadsheetSession.isApplying)
                        .accessibilityIdentifier("fillDownButton")

                        Button {
                            openFillSeriesSheet()
                        } label: {
                            Label("Fill Series", systemImage: "list.number")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(selectedRange == nil || spreadsheetSession.isApplying)
                        .accessibilityIdentifier("fillSeriesButton")

                        Button {
                            Task { await performClearRange() }
                        } label: {
                            Label("Clear", systemImage: "eraser")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(selectedRange == nil || spreadsheetSession.isApplying)
                        .accessibilityIdentifier("clearRangeButton")
                    }
                }

                Button {
                    copySelectionAsTSV()
                } label: {
                    Label("Copy TSV", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(columns.isEmpty || sampleCount <= 0)
                .accessibilityIdentifier("copyTSVButton")

                if isEditable {
                    Button {
                        openPastePreviewSheet()
                    } label: {
                        Label("Paste TSV", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(columns.isEmpty || sampleCount <= 0 || spreadsheetSession.isApplying)
                    .accessibilityIdentifier("pasteTSVButton")

                    Button {
                        openTableFindReplace(scope: wideLayout == .grid ? .currentColumn : .wholeTable)
                    } label: {
                        Label("Find & Replace", systemImage: "text.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(columns.isEmpty || sampleCount <= 0 || spreadsheetSession.isApplying)
                    .accessibilityIdentifier("tableFindReplaceButton")

                    Button {
                        Task { await performUndo() }
                    } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!spreadsheetSession.canUndo || spreadsheetSession.isApplying)
                    .help(spreadsheetSession.undoLabel.map { "Undo \($0)" } ?? "Undo")
                    .accessibilityLabel(spreadsheetSession.undoLabel.map { "Undo \($0)" } ?? "Undo")
                    .accessibilityIdentifier("metadataUndoButton")

                    Button {
                        Task { await performRedo() }
                    } label: {
                        Label("Redo", systemImage: "arrow.uturn.forward")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!spreadsheetSession.canRedo || spreadsheetSession.isApplying)
                    .help(spreadsheetSession.redoLabel.map { "Redo \($0)" } ?? "Redo")
                    .accessibilityLabel(spreadsheetSession.redoLabel.map { "Redo \($0)" } ?? "Redo")
                    .accessibilityIdentifier("metadataRedoButton")
                }

                if spreadsheetSession.isApplying {
                    ProgressView()
                        .controlSize(.small)
                } else if let statusText = spreadsheetSession.statusMessage ?? selectedRangeSummary {
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("spreadsheetStatusLabel")
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private var phoneSpreadsheetToolsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if isEditable {
                    Button {
                        Task { await performUndo() }
                    } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!spreadsheetSession.canUndo || spreadsheetSession.isApplying)
                    .accessibilityIdentifier("metadataUndoButton")

                    Button {
                        Task { await performRedo() }
                    } label: {
                        Label("Redo", systemImage: "arrow.uturn.forward")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!spreadsheetSession.canRedo || spreadsheetSession.isApplying)
                    .accessibilityIdentifier("metadataRedoButton")

                    Button {
                        openTableFindReplace(scope: .wholeTable)
                    } label: {
                        Label("Find & Replace", systemImage: "text.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(columns.isEmpty || sampleCount <= 0 || spreadsheetSession.isApplying)
                    .accessibilityIdentifier("tableFindReplaceButton")

                    Button {
                        openPastePreviewSheet()
                    } label: {
                        Label("Paste TSV", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(columns.isEmpty || sampleCount <= 0 || spreadsheetSession.isApplying)
                    .accessibilityIdentifier("pasteTSVButton")
                }

                Button {
                    copySelectionAsTSV()
                } label: {
                    Label("Copy TSV", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(columns.isEmpty || sampleCount <= 0)
                .accessibilityIdentifier("copyTSVButton")
            }
        }
    }

    @ViewBuilder
    private var samplePoolsSection: some View {
        Section("Sample Pools") {
            ForEach(sortedCachedSamplePools) { pool in
                Button {
                    editingSamplePool = pool
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(pool.poolName)
                                .foregroundStyle(.primary)
                            if pool.isReference {
                                Text("· Reference")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text("\(pool.totalSamples) sample(s)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .disabled(!isEditable)
                .deleteDisabled(!isEditable)
                .accessibilityIdentifier("samplePoolRow_\(pool.poolName)")
            }
            .onDelete { offsets in
                Task { await deleteSamplePools(at: offsets) }
            }
            if isEditable {
                Button("New Sample Pool") {
                    isShowingNewSamplePoolSheet = true
                }
                .disabled(sampleCount < 1)
                .accessibilityIdentifier("newSamplePoolButton")
            }
            if isLoadingPools {
                ProgressView()
            } else if !samplePools.isEmpty {
                ScrollView(.horizontal) {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                        GridRow {
                            Text("Pool")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                            ForEach(columns) { column in
                                Text(column.displayName ?? column.name)
                                    .font(.caption.bold())
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Divider().gridCellUnsizedAxes(.horizontal)
                        ForEach(samplePools, id: \.id) { pool in
                            GridRow {
                                Text(pool.poolName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                ForEach(columns) { column in
                                    let poolValue = (pool.metadataColumns ?? []).first(where: { $0.name == column.name })?.value ?? ""
                                    Text(poolValue.isEmpty ? "-" : poolValue)
                                        .font(.caption)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(minWidth: 80, alignment: .leading)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func loadColumnTemplateRules() {
        let context = ModelContext(ontologyStore)
        let templates = (try? context.fetch(FetchDescriptor<CachedColumnTemplate>())) ?? []
        var byName: [String: CachedColumnTemplate] = [:]
        for template in templates {
            if let colName = template.columnName?.lowercased(), byName[colName] == nil {
                byName[colName] = template
            }
        }
        var mapped: [Int64: MetadataEditorColumnRules] = [:]
        for column in allTableColumns {
            mapped[column.serverID] = MetadataEditorColumnRules.from(
                column: column,
                offlineTemplate: byName[column.name.lowercased()]
            )
        }
        rulesByColumnID = mapped
    }

    private func openCellEditor(column: CachedMetadataColumn, sampleIndex: Int?, sampleIndices: [Int]?) {
        #if os(macOS)
        openWindow(
            id: "metadata-value-editor",
            value: MetadataValueEditWindowID(
                namespaceID: namespaceID,
                columnServerID: column.serverID,
                sampleIndex: sampleIndex,
                sampleIndices: sampleIndices,
                sampleCount: sampleCount,
                jobServerID: jobServerID
            )
        )
        #else
        editingCell = MetadataCellEditTarget(column: column, sampleIndex: sampleIndex, sampleIndices: sampleIndices)
        #endif
    }

    private func openFillSeriesSheet() {
        guard let range = selectedRange, !columns.isEmpty, sampleCount > 0 else { return }
        let startColIdx = min(range.columnRange.lowerBound, columns.count - 1)
        let startSample = min(max(1, range.sampleRange.lowerBound), sampleCount)
        let seed = MetadataEditorEngine.resolvedValues(for: columns[startColIdx], sampleCount: sampleCount)[startSample] ?? ""
        fillSeriesConfig = MetadataFillSeriesConfig.inferred(from: seed)
        isShowingFillSeriesSheet = true
    }

    private func openPastePreviewSheet() {
        pasteRawTSV = readClipboardString() ?? ""
        isShowingPastePreviewSheet = true
    }

    private static func pasteOntologyCacheKey(value: String, keys: [String]) -> String {
        "\(keys.joined(separator: "|"))::\(value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }

    private func refreshTableOntologyCache() async {
        guard sampleCount > 0 else {
            tableOntologyLookupCache = [:]
            return
        }
        var candidates: [(value: String, keys: [String])] = []
        var seen = Set<String>()
        var allKeys = Set<String>()
        let sentinels: Set<String> = ["not applicable", "not available", "anonymized", "pooled"]
        for column in allTableColumns {
            let rules = rulesByColumnID[column.serverID] ?? MetadataEditorColumnRules.from(column: column)
            let keys = rules.effectiveOntologyKeys
            guard rules.isOntologyColumn, !keys.isEmpty else { continue }
            var uniqueValues = Set<String>()
            if let defaultVal = column.value {
                uniqueValues.insert(defaultVal)
            }
            for modifier in column.modifiers {
                uniqueValues.insert(modifier.value)
            }
            for rawVal in uniqueValues {
                let trimmed = rawVal.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.count >= 2,
                      !sentinels.contains(trimmed.lowercased()),
                      !trimmed.contains("NT="),
                      !trimmed.contains("AC=") else { continue }
                let cacheKey = Self.pasteOntologyCacheKey(value: trimmed, keys: keys)
                if seen.insert(cacheKey).inserted {
                    candidates.append((trimmed, keys))
                    allKeys.formUnion(keys)
                }
                if candidates.count >= 200 { break }
            }
            if candidates.count >= 200 { break }
        }
        guard !candidates.isEmpty else {
            tableOntologyLookupCache = [:]
            return
        }
        tableOntologyLookupCache = await lookupOfflineOntologyCandidates(candidates, allKeys: allKeys)
    }

    private func refreshPasteOntologyCache(
        rawTSV: String,
        columns: [MetadataEditableColumn],
        startCoord: MetadataCellCoord
    ) async {
        let matrix = MetadataSpreadsheetEngine.parseTSV(rawTSV)
        guard !matrix.isEmpty else {
            pasteOntologyLookupCache = [:]
            return
        }
        var candidates: [(value: String, keys: [String])] = []
        var seen = Set<String>()
        var allKeys = Set<String>()
        for (rowOffset, row) in matrix.enumerated() {
            let targetSample = startCoord.sampleIndex + rowOffset
            guard targetSample >= 1 && targetSample <= sampleCount else { continue }
            for (colOffset, rawVal) in row.enumerated() {
                let colIdx = startCoord.columnIndex + colOffset
                guard columns.indices.contains(colIdx) else { continue }
                let col = columns[colIdx]
                guard col.canEdit else { continue }
                let trimmed = rawVal.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.count >= 2, !trimmed.contains("NT="), !trimmed.contains("AC=") else { continue }
                let keys = col.rules.effectiveOntologyKeys
                guard col.rules.isOntologyColumn, !keys.isEmpty else { continue }
                let key = Self.pasteOntologyCacheKey(value: trimmed, keys: keys)
                if seen.insert(key).inserted {
                    candidates.append((trimmed, keys))
                    allKeys.formUnion(keys)
                }
                if candidates.count >= 50 { break }
            }
            if candidates.count >= 50 { break }
        }
        guard !candidates.isEmpty else {
            pasteOntologyLookupCache = [:]
            return
        }
        pasteOntologyLookupCache = await lookupOfflineOntologyCandidates(candidates, allKeys: allKeys)
    }

    private func lookupOfflineOntologyCandidates(
        _ candidates: [(value: String, keys: [String])],
        allKeys: Set<String>
    ) async -> [String: Bool] {
        let service = OfflineOntologySearchService(modelContainer: ontologyStore)
        var importedKeys = Set<String>()
        for key in allKeys {
            let probeA = (try? await service.search(text: "a", enabledTypeKeys: [key], matchType: .contains, limitPerType: 1))?[key] ?? []
            if !probeA.isEmpty {
                importedKeys.insert(key)
                continue
            }
            let probeE = (try? await service.search(text: "e", enabledTypeKeys: [key], matchType: .contains, limitPerType: 1))?[key] ?? []
            if !probeE.isEmpty {
                importedKeys.insert(key)
            }
        }
        guard !importedKeys.isEmpty else {
            return [:]
        }
        var updated: [String: Bool] = [:]
        for candidate in candidates {
            let activeKeys = candidate.keys.filter { importedKeys.contains($0) }
            guard !activeKeys.isEmpty else { continue }
            let cacheKey = Self.pasteOntologyCacheKey(value: candidate.value, keys: candidate.keys)
            let searchLimit = 50
            let buckets = (try? await service.search(text: candidate.value, enabledTypeKeys: Set(activeKeys), matchType: .startsWith, limitPerType: searchLimit)) ?? [:]
            let searchedEverything = activeKeys.allSatisfy { (buckets[$0]?.count ?? 0) < searchLimit }
            let matched = buckets.values.joined().contains { item in
                switch item {
                case .simpleTerm(let term):
                    return term.title.caseInsensitiveCompare(candidate.value) == .orderedSame
                        || term.accession?.caseInsensitiveCompare(candidate.value) == .orderedSame
                case .taxonomy(let term):
                    return term.scientificName.caseInsensitiveCompare(candidate.value) == .orderedSame
                        || term.commonName?.caseInsensitiveCompare(candidate.value) == .orderedSame
                case .chemicalCompound(let term):
                    return term.name.caseInsensitiveCompare(candidate.value) == .orderedSame
                        || term.accession?.caseInsensitiveCompare(candidate.value) == .orderedSame
                case .subcellularLocation(let term):
                    return term.title.caseInsensitiveCompare(candidate.value) == .orderedSame
                        || term.accession?.caseInsensitiveCompare(candidate.value) == .orderedSame
                case .unimod(let term):
                    return term.name.caseInsensitiveCompare(candidate.value) == .orderedSame
                        || term.accession?.caseInsensitiveCompare(candidate.value) == .orderedSame
                }
            }
            if matched || searchedEverything {
                updated[cacheKey] = matched
            }
        }
        return updated
    }

    private func openTableFindReplace(scope: MetadataFindReplaceScope) {
        tableFindReplaceScope = scope
        isShowingTableFindReplaceSheet = true
    }

    private func copySelectionAsTSV() {
        let backend = makeSpreadsheetBackend()
        if let exported = spreadsheetSession.exportTSV(range: selectedRange, backend: backend) {
            writeClipboardString(exported.tsv)
        }
    }

    private func selectAllCells() {
        guard !columns.isEmpty, sampleCount > 0 else { return }
        selectedRange = MetadataCellRange(
            anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
            focus: MetadataCellCoord(columnIndex: columns.count - 1, sampleIndex: sampleCount)
        )
    }

    private func surfaceSessionErrorIfNeeded() {
        if let message = spreadsheetSession.errorMessage {
            errorMessage = message
            isShowingError = true
            spreadsheetSession.errorMessage = nil
        }
    }

    private func performFillDown() async {
        guard let range = selectedRange else { return }
        await spreadsheetSession.fillDown(range: range, backend: makeSpreadsheetBackend())
        surfaceSessionErrorIfNeeded()
    }

    private func performFillSeries(config: MetadataFillSeriesConfig) async {
        guard let range = selectedRange else { return }
        await spreadsheetSession.fillSeries(range: range, config: config, backend: makeSpreadsheetBackend())
        surfaceSessionErrorIfNeeded()
    }

    private func performClearRange() async {
        guard let range = selectedRange else { return }
        await spreadsheetSession.clearRange(range: range, backend: makeSpreadsheetBackend())
        surfaceSessionErrorIfNeeded()
    }

    private func performUndo() async {
        await spreadsheetSession.undo(backend: makeSpreadsheetBackend())
        surfaceSessionErrorIfNeeded()
    }

    private func performRedo() async {
        await spreadsheetSession.redo(backend: makeSpreadsheetBackend())
        surfaceSessionErrorIfNeeded()
    }

    @discardableResult
    private func applySpreadsheetPatches(
        _ patches: [MetadataColumnPatch],
        label: String,
        recordUndo: Bool
    ) async -> Bool {
        let ok = await spreadsheetSession.applyPatches(
            patches,
            label: label,
            recordUndo: recordUndo,
            backend: makeSpreadsheetBackend()
        )
        surfaceSessionErrorIfNeeded()
        return ok
    }

    private func readClipboardString() -> String? {
        #if os(macOS)
        return NSPasteboard.general.string(forType: .string)
        #else
        return UIPasteboard.general.string
        #endif
    }

    private func writeClipboardString(_ value: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        #else
        UIPasteboard.general.string = value
        #endif
    }

    private func deleteSamplePools(at offsets: IndexSet) async {
        let poolsToRemove = offsets.map { sortedCachedSamplePools[$0] }
        do {
            let services = appSession.makeSyncServices()
            for pool in poolsToRemove {
                try await services.samplePoolSync.delete(serverID: pool.serverID)
            }
            await loadPools(reportErrors: false)
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func removeColumn(_ column: CachedMetadataColumn) async {
        do {
            let services = appSession.makeSyncServices()
            try await services.metadataColumnSync.removeColumn(tableServerID: metadataTableServerID, columnServerID: column.serverID)
            await refreshColumns(reportErrors: false)
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func loadPools(reportErrors: Bool = true) async {
        isLoadingPools = true
        defer { isLoadingPools = false }
        let services = appSession.makeSyncServices()
        try? await services.samplePoolSync.refetch(metadataTableServerID: metadataTableServerID)
        do {
            samplePools = try await services.samplePoolSync.fetchDetail(metadataTableServerID: metadataTableServerID)
        } catch {
            if reportErrors {
                errorMessage = error.userFacingMessage
                isShowingError = true
            }
        }
    }

    private func refreshColumns(reportErrors: Bool = true) async {
        do {
            let services = appSession.makeSyncServices()
            let detail = try await services.metadataTableSync.fetchDetail(tableServerID: metadataTableServerID)
            let tableServerID = metadataTableServerID
            let status = outboxColumnStatus
            let protectedIDs = Set(status.pending.keys).union(status.conflict)
            let existing = try modelContext.fetch(
                FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.metadataTableServerID == tableServerID })
            )
            var existingByID: [Int64: CachedMetadataColumn] = [:]
            for column in existing {
                existingByID[column.serverID] = column
                if column.serverID > 0 && !detail.columns.contains(where: { $0.id == column.serverID }) {
                    modelContext.delete(column)
                }
            }
            for columnDTO in detail.columns {
                let keepLocalValues = protectedIDs.contains(columnDTO.id)
                if let current = existingByID[columnDTO.id] {
                    current.name = columnDTO.name
                    current.displayName = columnDTO.displayName
                    current.type = columnDTO.type
                    current.columnPosition = columnDTO.columnPosition ?? current.columnPosition
                    current.mandatory = columnDTO.mandatory
                    current.hidden = columnDTO.hidden
                    current.readonly = columnDTO.readonly
                    current.ontologyType = columnDTO.ontologyType
                    current.staffOnly = columnDTO.staffOnly
                    current.ontologyOptions = columnDTO.ontologyOptions
                    current.possibleDefaultValues = columnDTO.possibleDefaultValues
                    current.validatorsJSON = columnDTO.validatorsJSON
                    current.inputType = columnDTO.inputType
                    current.units = columnDTO.units
                    current.customValidationRulesJSON = columnDTO.customValidationRulesJSON
                    if !keepLocalValues {
                        current.value = columnDTO.value
                        current.notApplicable = columnDTO.notApplicable
                        current.notAvailable = columnDTO.notAvailable
                        current.modifiers = columnDTO.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) }
                        current.updatedAt = columnDTO.updatedAt
                    }
                } else {
                    modelContext.insert(CachedMetadataColumn(
                        serverID: columnDTO.id,
                        metadataTableServerID: tableServerID,
                        name: columnDTO.name,
                        displayName: columnDTO.displayName,
                        type: columnDTO.type,
                        columnPosition: columnDTO.columnPosition ?? 0,
                        value: columnDTO.value,
                        notApplicable: columnDTO.notApplicable,
                        notAvailable: columnDTO.notAvailable,
                        mandatory: columnDTO.mandatory,
                        hidden: columnDTO.hidden,
                        readonly: columnDTO.readonly,
                        ontologyType: columnDTO.ontologyType,
                        staffOnly: columnDTO.staffOnly,
                        modifiers: columnDTO.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) },
                        updatedAt: columnDTO.updatedAt,
                        ontologyOptions: columnDTO.ontologyOptions,
                        possibleDefaultValues: columnDTO.possibleDefaultValues,
                        validatorsJSON: columnDTO.validatorsJSON,
                        inputType: columnDTO.inputType,
                        units: columnDTO.units,
                        customValidationRulesJSON: columnDTO.customValidationRulesJSON
                    ))
                }
            }
            try modelContext.save()
        } catch {
            if reportErrors {
                errorMessage = error.userFacingMessage
                isShowingError = true
            }
        }
    }

    private enum ExportFormat {
        case sdrf, excel
    }

    private func submitExport(format: ExportFormat) async {
        switch format {
        case .sdrf: isExportingSDRF = true
        case .excel: isExportingExcel = true
        }
        defer {
            switch format {
            case .sdrf: isExportingSDRF = false
            case .excel: isExportingExcel = false
            }
        }
        do {
            let services = appSession.makeSyncServices()
            let columnIDs = allTableColumns.compactMap(\.serverID)
            let taskID: String
            switch format {
            case .sdrf:
                let annotationTool = includeAnnotationTool ? SDRFAnnotationTool.current : nil
                taskID = try await services.asyncTaskSync.exportSDRFFile(
                    metadataTableServerID: metadataTableServerID, metadataColumnIDs: columnIDs,
                    sampleNumber: sampleCount, includePools: !samplePools.isEmpty, annotationTool: annotationTool
                )
                appSession.recordRetryAction(
                    .exportSDRF(
                        metadataTableServerID: metadataTableServerID, metadataColumnIDs: columnIDs, sampleNumber: sampleCount,
                        includePools: !samplePools.isEmpty, annotationTool: annotationTool
                    ),
                    forTaskID: taskID
                )
            case .excel:
                taskID = try await services.asyncTaskSync.exportExcelTemplate(
                    metadataTableServerID: metadataTableServerID, metadataColumnIDs: columnIDs,
                    sampleNumber: sampleCount, includePools: !samplePools.isEmpty
                )
                appSession.recordRetryAction(
                    .exportExcel(metadataTableServerID: metadataTableServerID, metadataColumnIDs: columnIDs, sampleNumber: sampleCount, includePools: !samplePools.isEmpty),
                    forTaskID: taskID
                )
            }
            exportedTaskMessage = "Export queued (task \(taskID.prefix(8))…). Check Async Tasks for progress and download."
            isShowingExportedTaskMessage = true
            await refreshAsyncTaskAttentionCount()
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func submitImport(fileURL: URL) async {
        isImporting = true
        defer { isImporting = false }
        let didAccess = fileURL.startAccessingSecurityScopedResource()
        defer { if didAccess { fileURL.stopAccessingSecurityScopedResource() } }
        do {
            let fileData = try Data(contentsOf: fileURL)
            let fileName = fileURL.lastPathComponent
            let effectiveImportScope = canImportStaffColumns ? importScope : .userMetadata
            let services = appSession.makeSyncServices()
            let taskID = try await services.asyncTaskSync.importSDRFFile(
                metadataTableServerID: metadataTableServerID, fileData: fileData, fileName: fileName,
                replaceExisting: replaceExistingOnImport, importScope: effectiveImportScope
            )
            appSession.recordRetryAction(
                .importSDRF(metadataTableServerID: metadataTableServerID, fileData: fileData, fileName: fileName, replaceExisting: replaceExistingOnImport, importScope: effectiveImportScope),
                forTaskID: taskID
            )
            exportedTaskMessage = "Import queued (task \(taskID.prefix(8))…). Check Async Tasks for progress."
            isShowingExportedTaskMessage = true
            await refreshAsyncTaskAttentionCount()
        } catch {
            errorMessage = error.userFacingMessage
            isShowingError = true
        }
    }

    private func refreshAsyncTaskAttentionCount() async {
        do {
            let services = appSession.makeSyncServices()
            let page = try await services.asyncTaskSync.fetchAll(limit: 100)
            pendingAsyncTaskCount = page.results.filter { !$0.isTerminal || $0.status == "FAILURE" }.count
        } catch {
        }
    }
}

@MainActor
private final class ServerMetadataSpreadsheetBackend: MetadataSpreadsheetEditBackend {
    private let visibleColumns: [CachedMetadataColumn]
    private let allTableColumns: [CachedMetadataColumn]
    let sampleCount: Int
    private let rulesByColumnID: [Int64: MetadataEditorColumnRules]
    private let canEditColumn: (CachedMetadataColumn) -> Bool
    private let appSession: AppSession
    private let modelContext: ModelContext

    init(
        visibleColumns: [CachedMetadataColumn],
        allTableColumns: [CachedMetadataColumn],
        sampleCount: Int,
        rulesByColumnID: [Int64: MetadataEditorColumnRules],
        canEditColumn: @escaping (CachedMetadataColumn) -> Bool,
        appSession: AppSession,
        modelContext: ModelContext
    ) {
        self.visibleColumns = visibleColumns
        self.allTableColumns = allTableColumns
        self.sampleCount = sampleCount
        self.rulesByColumnID = rulesByColumnID
        self.canEditColumn = canEditColumn
        self.appSession = appSession
        self.modelContext = modelContext
    }

    func loadColumns() -> [MetadataEditableColumn] {
        visibleColumns.map { column in
            MetadataEditableColumn(
                id: String(column.serverID),
                name: column.name,
                displayName: column.displayName,
                type: column.type,
                value: column.value,
                notApplicable: column.notApplicable,
                notAvailable: column.notAvailable,
                modifiers: column.modifiers.map { MetadataEditableModifier(samples: $0.samples, value: $0.value) },
                mandatory: column.mandatory,
                canEdit: canEditColumn(column),
                rules: rulesByColumnID[column.serverID] ?? MetadataEditorColumnRules.from(column: column)
            )
        }
    }

    func applySampleChanges(
        toColumnKey columnKey: String,
        changes: [MetadataSampleCellChange]
    ) async -> MetadataColumnApplyOutcome {
        guard let serverID = Int64(columnKey),
              let column = allTableColumns.first(where: { $0.serverID == serverID }) else {
            return .failed(message: "Column not found.")
        }
        let services = appSession.makeSyncServices()
        let bulkUpdates = changes.map { BulkSampleValueUpdate(sampleIndex: $0.sampleIndex, value: $0.value) }
        let bulkEntries = changes.map { BulkUpdateSampleValueEntry(sampleIndex: $0.sampleIndex, value: $0.value) }

        if column.serverID < 0 || appSession.isForceOffline {
            applyLocalBulkChanges(to: column, changes: changes)
            try? await services.metadataColumnSync.applyLocalBulkSampleValueUpdates(
                columnServerID: column.serverID,
                updates: bulkUpdates
            )
            try? await services.outboxSync.enqueueBulkUpdateMetadataColumnValues(
                columnServerID: column.serverID,
                tableServerID: column.metadataTableServerID,
                updates: bulkUpdates,
                expectedUpdatedAt: column.updatedAt
            )
            return .applied(queuedOffline: true)
        }

        do {
            let response = try await services.metadataColumnSync.bulkUpdateSampleValues(
                columnServerID: column.serverID,
                updates: bulkEntries,
                expectedUpdatedAt: column.updatedAt
            )
            let dto = response.column
            column.value = dto.value
            column.notApplicable = dto.notApplicable
            column.notAvailable = dto.notAvailable
            column.modifiers = dto.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) }
            column.updatedAt = dto.updatedAt
            return .applied(queuedOffline: false)
        } catch let error as APIError {
            if case .transport = error {
                applyLocalBulkChanges(to: column, changes: changes)
                try? await services.metadataColumnSync.applyLocalBulkSampleValueUpdates(
                    columnServerID: column.serverID,
                    updates: bulkUpdates
                )
                try? await services.outboxSync.enqueueBulkUpdateMetadataColumnValues(
                    columnServerID: column.serverID,
                    tableServerID: column.metadataTableServerID,
                    updates: bulkUpdates,
                    expectedUpdatedAt: column.updatedAt
                )
                return .applied(queuedOffline: true)
            } else if case let .http(status, _) = error, status == 409 {
                if let latest = try? await services.metadataColumnSync.refreshColumnFromServer(columnServerID: column.serverID) {
                    column.value = latest.value
                    column.notApplicable = latest.notApplicable
                    column.notAvailable = latest.notAvailable
                    column.modifiers = latest.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) }
                    column.updatedAt = latest.updatedAt
                }
                return .failed(message: "Column \(column.displayName ?? column.name) changed on the server. The latest values are now shown.")
            }
            return .failed(message: error.userFacingMessage)
        } catch MetadataColumnSyncError.noDeviceToken {
            applyLocalBulkChanges(to: column, changes: changes)
            try? await services.metadataColumnSync.applyLocalBulkSampleValueUpdates(
                columnServerID: column.serverID,
                updates: bulkUpdates
            )
            try? await services.outboxSync.enqueueBulkUpdateMetadataColumnValues(
                columnServerID: column.serverID,
                tableServerID: column.metadataTableServerID,
                updates: bulkUpdates,
                expectedUpdatedAt: column.updatedAt
            )
            return .applied(queuedOffline: true)
        } catch {
            return .failed(message: error.userFacingMessage)
        }
    }

    func save() async -> String? {
        do {
            try modelContext.save()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func applyLocalBulkChanges(to column: CachedMetadataColumn, changes: [MetadataSampleCellChange]) {
        let existing = column.modifiers.map { MetadataEditableModifier(samples: $0.samples, value: $0.value) }
        let updated = MetadataSpreadsheetEngine.applyChangesToModifiers(existing: existing, changes: changes)
        column.modifiers = updated.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) }
    }
}
