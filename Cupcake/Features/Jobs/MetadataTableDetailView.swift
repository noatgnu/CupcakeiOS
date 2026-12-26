import CupcakeModels
import CupcakeNetworking
import CupcakeOntology
import CupcakeSync
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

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
    @State private var phoneViewMode: PhoneViewMode = .groups
    @State private var staffOnlyFilter: StaffOnlyFilter = .all
    @State private var columnFilter = ""
    @State private var needsAttentionOnly = false
    @State private var selectedCell: MetadataGridCellSelection?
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
    @State private var replaceExistingOnImport = false
    @State private var importScope: AsyncMetadataImportScope = .userMetadata
    @State private var pendingAsyncTaskCount = 0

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

    private var outboxColumnStatus: (pending: Set<Int64>, conflict: Set<Int64>) {
        var pending = Set<Int64>()
        var conflict = Set<Int64>()
        let decoder = JSONDecoder()
        for entry in outboxEntries {
            guard entry.operationType == OutboxOperationType.updateMetadataColumnValue.rawValue
                    || entry.operationType == OutboxOperationType.bulkUpdateMetadataColumnValues.rawValue else {
                continue
            }
            let columnID: Int64?
            if entry.operationType == OutboxOperationType.updateMetadataColumnValue.rawValue {
                columnID = (try? decoder.decode(UpdateMetadataColumnValuePayload.self, from: entry.payloadJSON))?.columnServerID
            } else {
                columnID = (try? decoder.decode(BulkUpdateMetadataColumnValuesPayload.self, from: entry.payloadJSON))?.columnServerID
            }
            guard let columnID else { continue }
            if entry.status == OutboxEntryStatus.conflict.rawValue {
                conflict.insert(columnID)
            } else if entry.status != OutboxEntryStatus.rejected.rawValue {
                pending.insert(columnID)
            }
        }
        return (pending, conflict)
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

    private var attentionColumnCount: Int {
        let status = outboxColumnStatus
        return allTableColumns.filter { column in
            let rules = rulesByColumnID[column.serverID] ?? MetadataEditorColumnRules.from(column: column)
            return MetadataEditorEngine.buildGroups(
                column: column,
                sampleCount: sampleCount,
                canEdit: canEditCell(column),
                isPendingSync: status.pending.contains(column.serverID),
                hasSyncConflict: status.conflict.contains(column.serverID),
                rules: rules
            ).needsAttention
        }.count
    }

    private var columns: [CachedMetadataColumn] {
        let status = outboxColumnStatus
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
        return searchFiltered.filter { column in
            let rules = rulesByColumnID[column.serverID] ?? MetadataEditorColumnRules.from(column: column)
            return MetadataEditorEngine.buildGroups(
                column: column,
                sampleCount: sampleCount,
                canEdit: canEditCell(column),
                isPendingSync: status.pending.contains(column.serverID),
                hasSyncConflict: status.conflict.contains(column.serverID),
                rules: rules
            ).needsAttention
        }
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
                            pendingColumnIDs: status.pending,
                            conflictColumnIDs: status.conflict,
                            needsAttentionOnly: needsAttentionOnly,
                            canEditColumn: canEditCell,
                            selectedCell: $selectedCell,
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
                        pendingColumnIDs: status.pending,
                        conflictColumnIDs: status.conflict,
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
                        pendingColumnIDs: status.pending,
                        conflictColumnIDs: status.conflict,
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
                Divider()
                if wideLayout == .grid {
                    MetadataEditorGridView(
                        columns: columns,
                        sampleCount: sampleCount,
                        sampleLabels: sampleLabels,
                        rulesByColumnID: rulesByColumnID,
                        pendingColumnIDs: status.pending,
                        conflictColumnIDs: status.conflict,
                        canEditColumn: canEditCell,
                        selectedCell: $selectedCell,
                        onEditCell: { column, sampleIndex in
                            openCellEditor(column: column, sampleIndex: sampleIndex, sampleIndices: nil)
                        },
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
                            pendingColumnIDs: status.pending,
                            conflictColumnIDs: status.conflict,
                            needsAttentionOnly: needsAttentionOnly,
                            canEditColumn: canEditCell,
                            selectedCell: $selectedCell,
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
                        if appSession.isStaff {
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
                jobServerID: jobServerID,
                ontologyStore: ontologyStore
            )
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
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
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
                jobServerID: jobServerID
            )
        )
        #else
        editingCell = MetadataCellEditTarget(column: column, sampleIndex: sampleIndex, sampleIndices: sampleIndices)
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
            let existing = try modelContext.fetch(
                FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.metadataTableServerID == tableServerID })
            )
            for column in existing {
                modelContext.delete(column)
            }
            for columnDTO in detail.columns {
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
                taskID = try await services.asyncTaskSync.exportSDRFFile(
                    metadataTableServerID: metadataTableServerID, metadataColumnIDs: columnIDs,
                    sampleNumber: sampleCount, includePools: !samplePools.isEmpty
                )
                appSession.recordRetryAction(
                    .exportSDRF(metadataTableServerID: metadataTableServerID, metadataColumnIDs: columnIDs, sampleNumber: sampleCount, includePools: !samplePools.isEmpty),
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
            let effectiveImportScope = appSession.isStaff ? importScope : .userMetadata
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
