import CupcakeModels
import CupcakeOntology
import CupcakeSync
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct LocalSDRFExportFile: FileDocument {
    static var readableContentTypes: [UTType] { [.tabSeparatedText, .plainText] }

    var content: String

    init(content: String) {
        self.content = content
    }

    init(configuration: ReadConfiguration) throws {
        if let data = configuration.file.regularFileContents,
           let text = String(data: data, encoding: .utf8) {
            content = text
        } else {
            content = ""
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(content.utf8))
    }
}

final class LocalSDRFColumnViewCache {
    private var sourceColumns: [LocalSDRFColumn]?
    private(set) var pairs: [(local: LocalSDRFColumn, view: CachedMetadataColumn, syntheticID: Int64)] = []
    private(set) var rulesBySyntheticID: [Int64: MetadataEditorColumnRules] = [:]

    func refresh(columns: [LocalSDRFColumn]) {
        guard columns != sourceColumns else { return }
        sourceColumns = columns
        let ordered = columns.sorted { $0.columnPosition < $1.columnPosition }
        pairs = ordered.enumerated().map { idx, col in
            let syntheticID = Int64(idx + 1)
            return (col, col.asViewColumn(syntheticID: syntheticID), syntheticID)
        }
        rulesBySyntheticID = Dictionary(uniqueKeysWithValues: pairs.map { ($0.syntheticID, $0.local.rules) })
    }
}

struct LocalSDRFEditorView: View {
    @Environment(AppSession.self) private var appSession: AppSession?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    let documentID: UUID
    let ontologyStore: ModelContainer
    var store: LocalSDRFDocumentStore = .shared
    var isPendingJobTable: Bool = false
    var onClose: (() -> Void)? = nil

    @State private var document: LocalSDRFDocument?
    @State private var columnFilter = ""
    @State private var needsAttentionOnly = false
    @State private var phoneViewMode: PhoneViewMode = .groups
    @AppStorage("metadataEditorWideLayout") private var wideLayoutRaw = WideLayoutMode.grid.rawValue
    @AppStorage(SDRFAnnotationTool.preferenceKey) private var includeAnnotationTool = false
    @State private var currentSampleIndex = 1
    @State private var overviewZoomStep: Int = 0
    @State private var expandedUniqueColumnIDs: Set<Int64> = []
    @State private var selectedRange: MetadataCellRange?
    @State private var isRangeSelectionMode = false
    @State private var spreadsheetSession = MetadataSpreadsheetSession()
    @State private var columnViewCache = LocalSDRFColumnViewCache()
    @State private var tableOntologyLookupCache: [String: Bool] = [:]
    @State private var pasteOntologyLookupCache: [String: Bool] = [:]
    @State private var pasteRawTSV = ""
    @State private var isShowingPastePreviewSheet = false
    @State private var isShowingFillSeriesSheet = false
    @State private var fillSeriesConfig = MetadataFillSeriesConfig.inferred(from: "Sample 1")
    @State private var isShowingFindReplaceSheet = false
    @State private var tableFindScope: MetadataFindReplaceScope = .wholeTable
    @State private var editingTarget: LocalCellEditTarget?
    @State private var isShowingAddColumnSheet = false
    @State private var isShowingAttachSheet = false
    @State private var isShowingSignInRequiredAlert = false
    @State private var isShowingExporter = false
    @State private var exportDocument = LocalSDRFExportFile(content: "")
    @State private var errorMessage: String?
    @State private var isShowingError = false

    private enum WideLayoutMode: String, CaseIterable {
        case grid = "Grid"
        case grouped = "Grouped"
    }

    private enum PhoneViewMode: String, CaseIterable, Identifiable {
        case groups = "Groups"
        case sample = "Sample"
        case map = "Map"

        var id: String { rawValue }
    }

    private struct LocalCellEditTarget: Identifiable {
        let id = UUID()
        let column: LocalSDRFColumn
        let sampleIndices: [Int]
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

    private var orderedLocalColumns: [LocalSDRFColumn] {
        (document?.columns ?? []).sorted { $0.columnPosition < $1.columnPosition }
    }

    private var viewColumnPairs: [(local: LocalSDRFColumn, view: CachedMetadataColumn, syntheticID: Int64)] {
        columnViewCache.refresh(columns: document?.columns ?? [])
        return columnViewCache.pairs
    }

    private var rulesBySyntheticID: [Int64: MetadataEditorColumnRules] {
        columnViewCache.refresh(columns: document?.columns ?? [])
        return columnViewCache.rulesBySyntheticID
    }

    private var tableOntologyLookup: ((String, [String]) -> Bool)? {
        guard !tableOntologyLookupCache.isEmpty else { return nil }
        let cache = tableOntologyLookupCache
        return { value, keys in
            let key = Self.ontologyCacheKey(value: value, keys: keys)
            return cache[key] ?? true
        }
    }

    private var tableOntologyFingerprint: String {
        let rules = rulesBySyntheticID
        return viewColumnPairs.map { pair in
            let col = pair.local
            let keys = (rules[pair.syntheticID]?.effectiveOntologyKeys ?? []).joined(separator: ",")
            guard !keys.isEmpty else { return "" }
            let mods = col.modifiers.map { "\($0.samples)=\($0.value)" }.joined(separator: ";")
            return "\(col.id):\(keys):\(col.value ?? ""):\(mods)"
        }
        .filter { !$0.isEmpty }
        .joined(separator: "|")
    }

    private var attentionSyntheticIDs: Set<Int64> {
        guard let doc = document else { return [] }
        var ids = Set<Int64>()
        let lookup = tableOntologyLookup
        let rules = rulesBySyntheticID
        for pair in viewColumnPairs {
            let summary = MetadataEditorEngine.buildGroups(
                column: pair.view,
                sampleCount: doc.sampleCount,
                canEdit: !pair.local.readonly && !pair.local.hidden,
                pendingScope: nil,
                hasSyncConflict: false,
                rules: rules[pair.syntheticID] ?? pair.local.rules,
                ontologyLookup: lookup
            )
            if summary.needsAttention {
                ids.insert(pair.syntheticID)
            }
        }
        return ids
    }

    private var visiblePairs: [(local: LocalSDRFColumn, view: CachedMetadataColumn, syntheticID: Int64)] {
        let searchFiltered = viewColumnPairs.filter { pair in
            columnFilter.isEmpty || (pair.local.displayName ?? pair.local.name).localizedCaseInsensitiveContains(columnFilter)
        }
        guard needsAttentionOnly else { return searchFiltered }
        let attention = attentionSyntheticIDs
        return searchFiltered.filter { attention.contains($0.syntheticID) }
    }

    private var visibleViewColumns: [CachedMetadataColumn] {
        visiblePairs.map(\.view)
    }

    private var sampleLabels: [Int: String] {
        guard let doc = document else { return [:] }
        return MetadataEditorEngine.sampleLabels(columns: viewColumnPairs.map(\.view), sampleCount: doc.sampleCount)
    }

    private var selectedCellBinding: Binding<MetadataGridCellSelection?> {
        Binding(
            get: {
                guard let focus = selectedRange?.focus, visiblePairs.indices.contains(focus.columnIndex) else {
                    return nil
                }
                return MetadataGridCellSelection(columnServerID: visiblePairs[focus.columnIndex].syntheticID, sampleIndex: focus.sampleIndex)
            },
            set: { newSelection in
                guard let newSelection,
                      let colIdx = visiblePairs.firstIndex(where: { $0.syntheticID == newSelection.columnServerID }) else {
                    selectedRange = nil
                    return
                }
                let coord = MetadataCellCoord(columnIndex: colIdx, sampleIndex: newSelection.sampleIndex)
                selectedRange = MetadataCellRange(anchor: coord, focus: coord)
            }
        )
    }

    private var activeColumnKey: String? {
        guard let focus = selectedRange?.focus, visiblePairs.indices.contains(focus.columnIndex) else {
            return visiblePairs.first?.local.id
        }
        return visiblePairs[focus.columnIndex].local.id
    }

    private var pasteStartCoord: MetadataCellCoord {
        if let range = selectedRange {
            return MetadataCellCoord(
                columnIndex: min(range.columnRange.lowerBound, max(0, visiblePairs.count - 1)),
                sampleIndex: min(max(1, range.sampleRange.lowerBound), max(1, document?.sampleCount ?? 1))
            )
        }
        return MetadataCellCoord(columnIndex: 0, sampleIndex: 1)
    }

    private var resolvedSignedInSession: AppSession? {
        if let appSession, appSession.isAuthenticated {
            return appSession
        }
        return NamespaceRegistry.shared.activeSignedInSession
    }

    private func makeBackend() -> LocalSDRFSpreadsheetBackend {
        let currentVisibleIDs = visiblePairs.map(\.local.id)
        let pendingMode = isPendingJobTable
        let session = resolvedSignedInSession ?? appSession
        return LocalSDRFSpreadsheetBackend(
            getDocument: { document ?? LocalSDRFDocument(name: "SDRF", sampleCount: 0, columns: []) },
            setDocument: { updated in document = updated },
            visibleColumnIDs: { currentVisibleIDs },
            store: store,
            onDocumentSaved: { saved in
                if let session, (pendingMode || saved.attachmentState.isWaitingToAttach) {
                    let services = session.makeSyncServices()
                    await LocalSDRFAttachCoordinator.syncPendingJobEdits(
                        document: saved,
                        store: store,
                        outboxSync: services.outboxSync
                    )
                }
            }
        )
    }

    private func localColumn(for viewColumn: CachedMetadataColumn) -> LocalSDRFColumn? {
        viewColumnPairs.first(where: { $0.syntheticID == viewColumn.serverID })?.local
    }

    private func canEditColumn(_ column: CachedMetadataColumn) -> Bool {
        !column.readonly && !column.hidden
    }

    var body: some View {
        Group {
            if let doc = document {
                documentEditorContent(doc: doc)
                    .navigationTitle(doc.name)
                    .focusedSceneValue(
                        \.metadataSpreadsheetActions,
                        MetadataSpreadsheetCommandActions(
                            canEdit: true,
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
                            openFindReplace: {
                                tableFindScope = .wholeTable
                                isShowingFindReplaceSheet = true
                            }
                        )
                    )
                    .toolbar {
                        if let onClose {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { onClose() }
                                    .accessibilityIdentifier("closeLocalSdrfEditorButton")
                            }
                        }
                        if !isCompactPhone {
                            ToolbarItem(placement: .principal) {
                                Picker("Layout", selection: wideLayoutBinding) {
                                    ForEach(WideLayoutMode.allCases, id: \.self) { mode in
                                        Text(mode.rawValue).tag(mode)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 170)
                                .accessibilityIdentifier("metadataTableViewModePicker")
                            }
                        }
                        ToolbarItemGroup(placement: .primaryAction) {
                            if !isPendingJobTable {
                                Button {
                                    if resolvedSignedInSession != nil {
                                        isShowingAttachSheet = true
                                    } else {
                                        isShowingSignInRequiredAlert = true
                                    }
                                } label: {
                                    Label("Attach to Job", systemImage: "paperclip.badge.ellipsis")
                                }
                                .accessibilityIdentifier("attachSdrfToJobButton")
                            }
                            Menu {
                                Button {
                                    exportDocument = LocalSDRFExportFile(
                                        content: LocalSDRFTSVCodec.write(document: doc, annotationTool: SDRFAnnotationTool.exportValue())
                                    )
                                    isShowingExporter = true
                                } label: {
                                    Label("Export TSV", systemImage: "square.and.arrow.up")
                                }
                                .accessibilityIdentifier("exportLocalSdrfButton")
                                Toggle("Name Cupcake in the SDRF", isOn: $includeAnnotationTool)
                                    .accessibilityIdentifier("includeAnnotationToolToggle")
                            } label: {
                                Label("Export", systemImage: "square.and.arrow.up")
                            }
                            .accessibilityIdentifier("localSdrfExportMenu")
                        }
                    }
                    .fileExporter(
                        isPresented: $isShowingExporter,
                        document: exportDocument,
                        contentType: .tabSeparatedText,
                        defaultFilename: doc.suggestedFileName
                    ) { result in
                        if case .success(let url) = result {
                            do {
                                try store.exportTSV(documentID: doc.id, to: url)
                            } catch {
                                errorMessage = error.localizedDescription
                                isShowingError = true
                            }
                            document = store.document(id: doc.id)
                        } else if case .failure(let error) = result {
                            errorMessage = error.localizedDescription
                            isShowingError = true
                        }
                    }
                    .sheet(item: $editingTarget) { target in
                        LocalSDRFValueEditorSheet(
                            column: target.column,
                            sampleIndices: target.sampleIndices,
                            sampleCount: doc.sampleCount,
                            ontologyStore: ontologyStore
                        ) { newValue in
                            Task {
                                await applyCellEdit(column: target.column, sampleIndices: target.sampleIndices, newValue: newValue)
                            }
                        }
                    }
                    .sheet(isPresented: $isShowingAddColumnSheet) {
                        LocalSDRFAddColumnSheet { name, colType, ontologyType, mandatory in
                            Task { await addColumn(name: name, type: colType, ontologyType: ontologyType, mandatory: mandatory) }
                        }
                    }
                    .sheet(isPresented: $isShowingAttachSheet) {
                        if let session = resolvedSignedInSession {
                            AttachLocalSDRFToJobSheet(
                                document: doc,
                                store: store
                            ) { updatedDoc in
                                document = updatedDoc
                            }
                            .environment(session)
                            .modelContainer(session.modelContainer)
                        }
                    }
                    .sheet(isPresented: $isShowingPastePreviewSheet) {
                        let editableCols = visiblePairs.map { $0.local.asEditableColumn() }
                        let startCoord = pasteStartCoord
                        let lookup: ((String, [String]) -> Bool)? = pasteOntologyLookupCache.isEmpty ? nil : { val, keys in
                            let cacheKey = Self.ontologyCacheKey(value: val, keys: keys)
                            return pasteOntologyLookupCache[cacheKey] ?? true
                        }
                        MetadataTSVPastePreviewSheet(
                            rawTSV: $pasteRawTSV,
                            columns: editableCols,
                            sampleCount: doc.sampleCount,
                            startCoord: startCoord,
                            ontologyLookup: lookup,
                            onRefreshOntologyCache: { raw in
                                await refreshPasteOntologyCache(rawTSV: raw, columns: editableCols, startCoord: startCoord)
                            }
                        ) { patches in
                            Task {
                                await spreadsheetSession.applyPatches(patches, label: "Paste TSV", recordUndo: true, backend: makeBackend())
                                surfaceSessionErrorIfNeeded()
                            }
                        }
                    }
                    .sheet(isPresented: $isShowingFillSeriesSheet) {
                        let range = selectedRange ?? MetadataCellRange(
                            anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
                            focus: MetadataCellCoord(columnIndex: 0, sampleIndex: max(1, doc.sampleCount))
                        )
                        MetadataFillSeriesSheet(
                            rangeDescription: "\(range.sampleRange.count) sample(s)",
                            config: $fillSeriesConfig
                        ) { config in
                            Task {
                                await spreadsheetSession.fillSeries(range: range, config: config, backend: makeBackend())
                                surfaceSessionErrorIfNeeded()
                            }
                        }
                    }
                    .sheet(isPresented: $isShowingFindReplaceSheet) {
                        MetadataTableFindReplaceSheet(
                            columns: visiblePairs.map { $0.local.asEditableColumn() },
                            sampleCount: doc.sampleCount,
                            currentColumnKey: activeColumnKey,
                            scope: $tableFindScope
                        ) { patches in
                            Task {
                                await spreadsheetSession.applyPatches(patches, label: "Find & Replace", recordUndo: true, backend: makeBackend())
                                surfaceSessionErrorIfNeeded()
                            }
                        }
                    }
                    .alert("Sign In Required", isPresented: $isShowingSignInRequiredAlert) {
                        Button("OK") {}
                    } message: {
                        Text("Sign in to a Cupcake server first, then open this local SDRF file to attach it to a job.")
                    }
                    .alert("Error", isPresented: $isShowingError) {
                        Button("OK") {}
                    } message: {
                        Text(errorMessage ?? "")
                    }
                    .task(id: tableOntologyFingerprint) {
                        await refreshTableOntologyCache()
                    }
            } else {
                ContentUnavailableView(
                    "SDRF Document Not Found",
                    systemImage: "doc.text.magnifyingglass",
                    description: Text("This local SDRF document could not be opened.")
                )
            }
        }
        .onAppear {
            document = store.document(id: documentID)
        }
        .onChange(of: store.documents) { _, _ in
            if let latest = store.document(id: documentID) {
                document = latest
            }
        }
    }

    @ViewBuilder
    private func documentEditorContent(doc: LocalSDRFDocument) -> some View {
        VStack(spacing: 0) {
            if store.externalWriteFailures.contains(doc.id) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("Changes aren't in \(doc.externalPathDisplay ?? "the original file"). Export to save them there.")
                        .font(.caption.weight(.medium))
                        .accessibilityIdentifier("localSdrfExternalWriteFailedBanner")
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.vertical, 6)
            }
            if let badge = doc.attachmentState.badgeText {
                HStack(spacing: 8) {
                    Image(systemName: doc.attachmentState.isWaitingToAttach ? "clock.arrow.circlepath" : "checkmark.circle.fill")
                        .foregroundStyle(doc.attachmentState.isWaitingToAttach ? .orange : .green)
                    Text(badge)
                        .font(.caption.weight(.medium))
                        .accessibilityIdentifier("localSdrfAttachmentStatusBanner")
                    Spacer()
                    if let templateName = doc.templateName {
                        Text(templateName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 6)
                .background(Color.secondary.opacity(0.1))
            }

            if isCompactPhone {
                compactPhoneEditor(doc: doc)
            } else {
                wideEditor(doc: doc)
            }
        }
    }

    @ViewBuilder
    private func compactPhoneEditor(doc: LocalSDRFDocument) -> some View {
        phoneHeader(doc: doc)
        Divider()
        switch phoneViewMode {
        case .groups:
            Form {
                Section {
                    Button("Add Column") {
                        isShowingAddColumnSheet = true
                    }
                    .accessibilityIdentifier("addMetadataColumnButton")
                    Stepper("Samples: \(doc.sampleCount)", value: sampleCountBinding, in: 1...500)
                        .accessibilityIdentifier("localSdrfSampleCountStepper")
                }
                MetadataEditorGroupedView(
                    columns: visibleViewColumns,
                    sampleCount: doc.sampleCount,
                    sampleLabels: sampleLabels,
                    rulesByColumnID: rulesBySyntheticID,
                    pendingSamplesByColumnID: [:],
                    conflictColumnIDs: [],
                    ontologyLookup: tableOntologyLookup,
                    needsAttentionOnly: needsAttentionOnly,
                    canEditColumn: canEditColumn,
                    selectedCell: selectedCellBinding,
                    expandedUniqueColumnIDs: $expandedUniqueColumnIDs,
                    onEditGroup: { viewCol, indices in
                        if let localCol = localColumn(for: viewCol) {
                            let targetSamples = indices ?? (doc.sampleCount > 0 ? Array(1...doc.sampleCount) : [])
                            editingTarget = LocalCellEditTarget(column: localCol, sampleIndices: targetSamples)
                        }
                    },
                    onOpenColumnSettings: { _ in },
                    onOpenColumnAutofill: { _ in },
                    onOpenColumnFindReplace: { viewCol in
                        if let idx = visiblePairs.firstIndex(where: { $0.syntheticID == viewCol.serverID }) {
                            let coord = MetadataCellCoord(columnIndex: idx, sampleIndex: 1)
                            selectedRange = MetadataCellRange(anchor: coord, focus: coord)
                        }
                        tableFindScope = .currentColumn
                        isShowingFindReplaceSheet = true
                    },
                    onDeleteColumn: { viewCol in
                        if let localCol = localColumn(for: viewCol) {
                            Task { await deleteColumn(localCol) }
                        }
                    }
                )
            }
            .formStyle(.grouped)
        case .sample:
            MetadataEditorSampleCardView(
                columns: visibleViewColumns,
                sampleCount: doc.sampleCount,
                sampleLabels: sampleLabels,
                rulesByColumnID: rulesBySyntheticID,
                pendingSamplesByColumnID: [:],
                conflictColumnIDs: [],
                ontologyLookup: tableOntologyLookup,
                needsAttentionOnly: needsAttentionOnly,
                canEditColumn: canEditColumn,
                currentSampleIndex: $currentSampleIndex,
                onEditCell: { viewCol, sampleIndex in
                    if let localCol = localColumn(for: viewCol) {
                        editingTarget = LocalCellEditTarget(column: localCol, sampleIndices: [sampleIndex])
                    }
                }
            )
        case .map:
            MetadataEditorOverviewMapView(
                columns: visibleViewColumns,
                sampleCount: doc.sampleCount,
                rulesByColumnID: rulesBySyntheticID,
                pendingSamplesByColumnID: [:],
                conflictColumnIDs: [],
                ontologyLookup: tableOntologyLookup,
                canEditColumn: canEditColumn,
                zoomStep: $overviewZoomStep,
                onSelectColumn: { viewCol in
                    columnFilter = viewCol.displayName ?? viewCol.name
                    phoneViewMode = .groups
                }
            )
        }
    }

    @ViewBuilder
    private func wideEditor(doc: LocalSDRFDocument) -> some View {
        wideHeader(doc: doc)
        wideToolsBar(doc: doc)
        Divider()
        if wideLayout == .grid {
            MetadataEditorGridView(
                columns: visibleViewColumns,
                sampleCount: doc.sampleCount,
                sampleLabels: sampleLabels,
                rulesByColumnID: rulesBySyntheticID,
                pendingSamplesByColumnID: [:],
                conflictColumnIDs: [],
                ontologyLookup: tableOntologyLookup,
                canEditColumn: canEditColumn,
                selectedRange: $selectedRange,
                isRangeSelectionMode: $isRangeSelectionMode,
                onEditCell: { viewCol, sampleIndex in
                    if let localCol = localColumn(for: viewCol) {
                        editingTarget = LocalCellEditTarget(column: localCol, sampleIndices: [sampleIndex])
                    }
                },
                onFillDown: { Task { await performFillDown() } },
                onOpenFillSeries: { openFillSeriesSheet() },
                onClearRange: { Task { await performClearRange() } },
                onCopyTSV: { copySelectionAsTSV() },
                onOpenPastePreview: { openPastePreviewSheet() },
                onOpenFindReplace: {
                    tableFindScope = .wholeTable
                    isShowingFindReplaceSheet = true
                },
                onUndo: { Task { await performUndo() } },
                onRedo: { Task { await performRedo() } },
                onOpenColumnSettings: { _ in },
                onOpenColumnAutofill: { _ in },
                onOpenColumnFindReplace: { viewCol in
                    if let idx = visiblePairs.firstIndex(where: { $0.syntheticID == viewCol.serverID }) {
                        let coord = MetadataCellCoord(columnIndex: idx, sampleIndex: 1)
                        selectedRange = MetadataCellRange(anchor: coord, focus: coord)
                    }
                    tableFindScope = .currentColumn
                    isShowingFindReplaceSheet = true
                },
                onDeleteColumn: { viewCol in
                    if let localCol = localColumn(for: viewCol) {
                        Task { await deleteColumn(localCol) }
                    }
                }
            )
        } else {
            Form {
                MetadataEditorGroupedView(
                    columns: visibleViewColumns,
                    sampleCount: doc.sampleCount,
                    sampleLabels: sampleLabels,
                    rulesByColumnID: rulesBySyntheticID,
                    pendingSamplesByColumnID: [:],
                    conflictColumnIDs: [],
                    ontologyLookup: tableOntologyLookup,
                    needsAttentionOnly: needsAttentionOnly,
                    canEditColumn: canEditColumn,
                    selectedCell: selectedCellBinding,
                    expandedUniqueColumnIDs: $expandedUniqueColumnIDs,
                    onEditGroup: { viewCol, indices in
                        if let localCol = localColumn(for: viewCol) {
                            let targetSamples = indices ?? (doc.sampleCount > 0 ? Array(1...doc.sampleCount) : [])
                            editingTarget = LocalCellEditTarget(column: localCol, sampleIndices: targetSamples)
                        }
                    },
                    onOpenColumnSettings: { _ in },
                    onOpenColumnAutofill: { _ in },
                    onOpenColumnFindReplace: { viewCol in
                        if let idx = visiblePairs.firstIndex(where: { $0.syntheticID == viewCol.serverID }) {
                            let coord = MetadataCellCoord(columnIndex: idx, sampleIndex: 1)
                            selectedRange = MetadataCellRange(anchor: coord, focus: coord)
                        }
                        tableFindScope = .currentColumn
                        isShowingFindReplaceSheet = true
                    },
                    onDeleteColumn: { viewCol in
                        if let localCol = localColumn(for: viewCol) {
                            Task { await deleteColumn(localCol) }
                        }
                    }
                )
            }
            .formStyle(.grouped)
        }
    }

    private var sampleCountBinding: Binding<Int> {
        Binding(
            get: { document?.sampleCount ?? 1 },
            set: { newCount in
                guard var doc = document else { return }
                doc = doc.resizingSamples(to: newCount)
                if currentSampleIndex > doc.sampleCount {
                    currentSampleIndex = doc.sampleCount
                }
                Task { await persistDirectChange(doc) }
            }
        )
    }

    @ViewBuilder
    private func wideHeader(doc: LocalSDRFDocument) -> some View {
        HStack(spacing: 10) {
            TextField("Filter columns", text: $columnFilter)
                .frame(minWidth: 200)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("metadataTableColumnFilterField")
            Toggle(isOn: $needsAttentionOnly) {
                let count = attentionSyntheticIDs.count
                Label(count > 0 ? "Needs attention (\(count))" : "Needs attention", systemImage: "exclamationmark.triangle")
            }
            .toggleStyle(.button)
            .tint(needsAttentionOnly ? .orange : .secondary)
            .accessibilityIdentifier("needsAttentionFilterButton")
            Stepper("Samples: \(doc.sampleCount)", value: sampleCountBinding, in: 1...500)
                .fixedSize()
                .accessibilityIdentifier("localSdrfSampleCountStepper")
            Button("Add Column") {
                isShowingAddColumnSheet = true
            }
            .accessibilityIdentifier("addMetadataColumnButton")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func wideToolsBar(doc: LocalSDRFDocument) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if wideLayout == .grid {
                    Toggle(isOn: $isRangeSelectionMode) {
                        Label("Select Range", systemImage: "selection.pin.in.out")
                    }
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .accessibilityIdentifier("rangeSelectionModeButton")

                    Button { Task { await performFillDown() } } label: {
                        Label("Fill Down", systemImage: "arrow.down.to.line")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(selectedRange == nil || spreadsheetSession.isApplying)
                    .accessibilityIdentifier("fillDownButton")

                    Button { openFillSeriesSheet() } label: {
                        Label("Fill Series", systemImage: "list.number")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(selectedRange == nil || spreadsheetSession.isApplying)
                    .accessibilityIdentifier("fillSeriesButton")

                    Button { Task { await performClearRange() } } label: {
                        Label("Clear", systemImage: "eraser")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(selectedRange == nil || spreadsheetSession.isApplying)
                    .accessibilityIdentifier("clearRangeButton")
                }

                Button { copySelectionAsTSV() } label: {
                    Label("Copy TSV", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(visiblePairs.isEmpty || doc.sampleCount <= 0)
                .accessibilityIdentifier("copyTSVButton")

                Button { openPastePreviewSheet() } label: {
                    Label("Paste TSV", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(visiblePairs.isEmpty || doc.sampleCount <= 0 || spreadsheetSession.isApplying)
                .accessibilityIdentifier("pasteTSVButton")

                Button {
                    tableFindScope = wideLayout == .grid ? .currentColumn : .wholeTable
                    isShowingFindReplaceSheet = true
                } label: {
                    Label("Find & Replace", systemImage: "text.magnifyingglass")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(visiblePairs.isEmpty || doc.sampleCount <= 0 || spreadsheetSession.isApplying)
                .accessibilityIdentifier("tableFindReplaceButton")

                Button { Task { await performUndo() } } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!spreadsheetSession.canUndo || spreadsheetSession.isApplying)
                .accessibilityIdentifier("metadataUndoButton")

                Button { Task { await performRedo() } } label: {
                    Label("Redo", systemImage: "arrow.uturn.forward")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!spreadsheetSession.canRedo || spreadsheetSession.isApplying)
                .accessibilityIdentifier("metadataRedoButton")

                if let statusText = spreadsheetSession.statusMessage {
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
    private func phoneHeader(doc: LocalSDRFDocument) -> some View {
        VStack(spacing: 8) {
            Picker("View", selection: $phoneViewMode) {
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
                Toggle(isOn: $needsAttentionOnly) {
                    let count = attentionSyntheticIDs.count
                    Label(count > 0 ? "Attention (\(count))" : "Attention", systemImage: "exclamationmark.triangle")
                        .labelStyle(.titleAndIcon)
                        .font(.caption)
                }
                .toggleStyle(.button)
                .tint(needsAttentionOnly ? .orange : .secondary)
                .accessibilityIdentifier("needsAttentionFilterButton")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Button { Task { await performUndo() } } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!spreadsheetSession.canUndo || spreadsheetSession.isApplying)
                    .accessibilityIdentifier("metadataUndoButton")

                    Button { Task { await performRedo() } } label: {
                        Label("Redo", systemImage: "arrow.uturn.forward")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!spreadsheetSession.canRedo || spreadsheetSession.isApplying)
                    .accessibilityIdentifier("metadataRedoButton")

                    Button {
                        tableFindScope = .wholeTable
                        isShowingFindReplaceSheet = true
                    } label: {
                        Label("Find & Replace", systemImage: "text.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(visiblePairs.isEmpty || doc.sampleCount <= 0)
                    .accessibilityIdentifier("tableFindReplaceButton")

                    Button { openPastePreviewSheet() } label: {
                        Label("Paste TSV", systemImage: "doc.on.clipboard")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(visiblePairs.isEmpty || doc.sampleCount <= 0)
                    .accessibilityIdentifier("pasteTSVButton")

                    Button { copySelectionAsTSV() } label: {
                        Label("Copy TSV", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(visiblePairs.isEmpty || doc.sampleCount <= 0)
                    .accessibilityIdentifier("copyTSVButton")
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func applyCellEdit(column: LocalSDRFColumn, sampleIndices: [Int], newValue: String) async {
        guard let doc = document else { return }
        let resolved = column.resolvedValues(sampleCount: doc.sampleCount)
        let before = sampleIndices.map { MetadataSampleCellChange(sampleIndex: $0, value: resolved[$0] ?? "") }
        let after = sampleIndices.map { MetadataSampleCellChange(sampleIndex: $0, value: newValue) }
        let patch = MetadataColumnPatch(columnKey: column.id, before: before, after: after)
        guard patch.hasChanges else { return }
        await spreadsheetSession.applyPatches([patch], label: "Edit \(column.displayName ?? column.name)", recordUndo: true, backend: makeBackend())
        surfaceSessionErrorIfNeeded()
    }

    private func addColumn(name: String, type: String, ontologyType: String?, mandatory: Bool) async {
        guard var doc = document else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let nextPos = (doc.columns.map(\.columnPosition).max() ?? -1) + 1
        let ont = ontologyType?.trimmingCharacters(in: .whitespacesAndNewlines)
        let column = LocalSDRFColumn(
            name: trimmed,
            displayName: LocalSDRFTSVCodec.inferDisplayName(from: trimmed),
            type: type,
            columnPosition: nextPos,
            mandatory: mandatory,
            ontologyType: ont?.isEmpty == false ? ont : nil,
            ontologyOptions: ont?.isEmpty == false ? [ont!] : []
        )
        doc.columns.append(column)
        await persistDirectChange(doc)
    }

    private func deleteColumn(_ column: LocalSDRFColumn) async {
        guard var doc = document else { return }
        doc.columns.removeAll { $0.id == column.id }
        for idx in doc.columns.indices {
            doc.columns[idx].columnPosition = idx
        }
        await persistDirectChange(doc)
    }

    private func persistDirectChange(_ doc: LocalSDRFDocument) async {
        do {
            let saved = try store.save(doc, bumpVersion: true, writeExternal: true)
            document = saved
            if let session = resolvedSignedInSession ?? appSession, (isPendingJobTable || saved.attachmentState.isWaitingToAttach) {
                let services = session.makeSyncServices()
                await LocalSDRFAttachCoordinator.syncPendingJobEdits(
                    document: saved,
                    store: store,
                    outboxSync: services.outboxSync
                )
            }
        } catch {
            errorMessage = error.localizedDescription
            isShowingError = true
        }
    }

    private func performFillDown() async {
        guard let range = selectedRange else { return }
        await spreadsheetSession.fillDown(range: range, backend: makeBackend())
        surfaceSessionErrorIfNeeded()
    }

    private func performClearRange() async {
        guard let range = selectedRange else { return }
        await spreadsheetSession.clearRange(range: range, backend: makeBackend())
        surfaceSessionErrorIfNeeded()
    }

    private func performUndo() async {
        await spreadsheetSession.undo(backend: makeBackend())
        surfaceSessionErrorIfNeeded()
    }

    private func performRedo() async {
        await spreadsheetSession.redo(backend: makeBackend())
        surfaceSessionErrorIfNeeded()
    }

    private func selectAllCells() {
        guard let doc = document, !visiblePairs.isEmpty, doc.sampleCount > 0 else { return }
        selectedRange = MetadataCellRange(
            anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
            focus: MetadataCellCoord(columnIndex: visiblePairs.count - 1, sampleIndex: doc.sampleCount)
        )
    }

    private func openFillSeriesSheet() {
        guard let doc = document, let range = selectedRange, !visiblePairs.isEmpty, doc.sampleCount > 0 else { return }
        let startCol = visiblePairs[min(range.columnRange.lowerBound, visiblePairs.count - 1)].local
        let seed = startCol.resolvedValues(sampleCount: doc.sampleCount)[min(max(1, range.sampleRange.lowerBound), doc.sampleCount)] ?? ""
        fillSeriesConfig = MetadataFillSeriesConfig.inferred(from: seed)
        isShowingFillSeriesSheet = true
    }

    private func openPastePreviewSheet() {
        #if os(macOS)
        pasteRawTSV = NSPasteboard.general.string(forType: .string) ?? ""
        #else
        pasteRawTSV = UIPasteboard.general.string ?? ""
        #endif
        isShowingPastePreviewSheet = true
    }

    private func copySelectionAsTSV() {
        guard let exported = spreadsheetSession.exportTSV(range: selectedRange, backend: makeBackend()) else { return }
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(exported.tsv, forType: .string)
        #else
        UIPasteboard.general.string = exported.tsv
        #endif
    }

    private func surfaceSessionErrorIfNeeded() {
        if let msg = spreadsheetSession.errorMessage {
            errorMessage = msg
            isShowingError = true
            spreadsheetSession.errorMessage = nil
        }
    }

    private static func ontologyCacheKey(value: String, keys: [String]) -> String {
        "\(keys.joined(separator: "|"))::\(value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }

    private func refreshTableOntologyCache() async {
        guard let doc = document, doc.sampleCount > 0 else {
            tableOntologyLookupCache = [:]
            return
        }
        var candidates: [(value: String, keys: [String], columnName: String)] = []
        var seen = Set<String>()
        let sentinels: Set<String> = ["not applicable", "not available", "anonymized", "pooled"]
        for col in doc.columns {
            let keys = col.rules.effectiveOntologyKeys
            guard col.rules.isOntologyColumn, !keys.isEmpty else { continue }
            var values = Set<String>()
            if let def = col.value { values.insert(def) }
            for mod in col.modifiers { values.insert(mod.value) }
            for raw in values {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.count >= 2, !sentinels.contains(trimmed.lowercased()), !trimmed.contains("NT="), !trimmed.contains("AC=") else {
                    continue
                }
                let cacheKey = Self.ontologyCacheKey(value: trimmed, keys: keys)
                if seen.insert("\(cacheKey)::\(col.name.lowercased())").inserted {
                    candidates.append((trimmed, keys, col.name))
                }
                if candidates.count >= 200 { break }
            }
            if candidates.count >= 200 { break }
        }
        guard !candidates.isEmpty else {
            tableOntologyLookupCache = [:]
            return
        }
        tableOntologyLookupCache = await lookupOfflineOntologyCandidates(candidates)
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
        var candidates: [(value: String, keys: [String], columnName: String)] = []
        var seen = Set<String>()
        let sentinels: Set<String> = ["not applicable", "not available", "anonymized", "pooled"]
        for (rowOffset, row) in matrix.enumerated() {
            let targetSample = startCoord.sampleIndex + rowOffset
            guard targetSample >= 1 && targetSample <= (document?.sampleCount ?? 0) else { continue }
            for (colOffset, rawVal) in row.enumerated() {
                let colIdx = startCoord.columnIndex + colOffset
                guard columns.indices.contains(colIdx) else { continue }
                let col = columns[colIdx]
                guard col.canEdit, col.rules.isOntologyColumn else { continue }
                let trimmed = rawVal.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.count >= 2, !sentinels.contains(trimmed.lowercased()), !trimmed.contains("NT="), !trimmed.contains("AC=") else {
                    continue
                }
                let keys = col.rules.effectiveOntologyKeys
                guard !keys.isEmpty else { continue }
                let cacheKey = Self.ontologyCacheKey(value: trimmed, keys: keys)
                if seen.insert("\(cacheKey)::\(col.name.lowercased())").inserted {
                    candidates.append((trimmed, keys, col.name))
                }
                if candidates.count >= 120 { break }
            }
            if candidates.count >= 120 { break }
        }
        guard !candidates.isEmpty else {
            pasteOntologyLookupCache = [:]
            return
        }
        pasteOntologyLookupCache = await lookupOfflineOntologyCandidates(candidates)
    }

    private func lookupOfflineOntologyCandidates(
        _ candidates: [(value: String, keys: [String], columnName: String)]
    ) async -> [String: Bool] {
        let service = OfflineOntologySearchService(modelContainer: ontologyStore)
        var availability: [String: Bool] = [:]
        var resolved: [String: Bool] = [:]
        let searchLimit = 50
        for candidate in candidates {
            var activeQueries: [OfflineOntologyQuery] = []
            var everyNameSearchable = true
            for name in candidate.keys {
                var nameSearchable = false
                for query in SDRFOntologyMapping.queries(forOntologyName: name, columnName: candidate.columnName) {
                    let available: Bool
                    if let known = availability[query.typeKey] {
                        available = known
                    } else {
                        available = (try? await service.hasTerms(typeKey: query.typeKey)) ?? false
                        availability[query.typeKey] = available
                    }
                    if available {
                        activeQueries.append(query)
                        nameSearchable = true
                    }
                }
                if !nameSearchable { everyNameSearchable = false }
            }
            guard !activeQueries.isEmpty else { continue }
            let buckets = (try? await service.search(text: candidate.value, queries: activeQueries, matchType: .startsWith, limitPerQuery: searchLimit)) ?? [:]
            let searchedEverything = everyNameSearchable && activeQueries.allSatisfy { (buckets[$0]?.count ?? 0) < searchLimit }
            let matched = buckets.values.joined().contains { Self.ontologyItem($0, matches: candidate.value) }
            let key = Self.ontologyCacheKey(value: candidate.value, keys: candidate.keys)
            if matched {
                resolved[key] = true
            } else if searchedEverything, resolved[key] == nil {
                resolved[key] = false
            }
        }
        return resolved
    }

    private static func ontologyItem(_ item: OntologyBrowserResult, matches value: String) -> Bool {
        switch item {
        case .simpleTerm(let term):
            return term.title.caseInsensitiveCompare(value) == .orderedSame
                || term.accession?.caseInsensitiveCompare(value) == .orderedSame
        case .taxonomy(let term):
            return term.scientificName.caseInsensitiveCompare(value) == .orderedSame
                || term.commonName?.caseInsensitiveCompare(value) == .orderedSame
        case .chemicalCompound(let term):
            return term.name.caseInsensitiveCompare(value) == .orderedSame
                || term.accession?.caseInsensitiveCompare(value) == .orderedSame
        case .subcellularLocation(let term):
            return term.title.caseInsensitiveCompare(value) == .orderedSame
                || term.accession?.caseInsensitiveCompare(value) == .orderedSame
        case .unimod(let term):
            return term.name.caseInsensitiveCompare(value) == .orderedSame
                || term.accession?.caseInsensitiveCompare(value) == .orderedSame
        }
    }
}

private struct LocalSDRFOntologySuggestion: Identifiable, Hashable {
    let id: String
    let label: String
    let subtitle: String
}

private struct LocalSDRFValueEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let column: LocalSDRFColumn
    let sampleIndices: [Int]
    let sampleCount: Int
    let ontologyStore: ModelContainer
    let onSave: (String) -> Void

    @State private var valueText: String
    @State private var suggestions: [LocalSDRFOntologySuggestion] = []
    @State private var isSearching = false

    init(
        column: LocalSDRFColumn,
        sampleIndices: [Int],
        sampleCount: Int,
        ontologyStore: ModelContainer,
        onSave: @escaping (String) -> Void
    ) {
        self.column = column
        self.sampleIndices = sampleIndices
        self.sampleCount = sampleCount
        self.ontologyStore = ontologyStore
        self.onSave = onSave
        let resolved = column.resolvedValues(sampleCount: sampleCount)
        let firstIdx = sampleIndices.first ?? 1
        _valueText = State(initialValue: resolved[firstIdx] ?? "")
    }

    private var validationError: String? {
        MetadataEditorEngine.validateValue(valueText, rules: column.rules)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Column") {
                    LabeledContent("Name", value: column.displayName ?? column.name)
                    LabeledContent("Samples", value: sampleIndices.count == 1 ? "Sample \(sampleIndices[0])" : "\(sampleIndices.count) samples")
                }

                Section("Value") {
                    TextField("Enter value", text: $valueText)
                        .accessibilityIdentifier("metadataValueField")
                    if let error = validationError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    HStack(spacing: 8) {
                        Button("not applicable") { valueText = "not applicable" }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button("not available") { valueText = "not available" }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                }

                if !column.possibleDefaultValues.isEmpty {
                    Section("Suggested Values") {
                        ForEach(column.possibleDefaultValues.prefix(12), id: \.self) { option in
                            Button(option) { valueText = option }
                        }
                    }
                }

                if column.rules.isOntologyColumn {
                    Section("Offline Ontology Suggestions") {
                        if isSearching {
                            ProgressView()
                        } else if suggestions.isEmpty {
                            Text("Type at least 2 characters to search imported ontology packs.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(suggestions) { item in
                                Button {
                                    valueText = item.label
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.label)
                                        Text(item.subtitle)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Edit Value")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(valueText)
                        dismiss()
                    }
                    .accessibilityIdentifier("saveMetadataValueButton")
                }
            }
            .task(id: valueText) {
                await searchOntology()
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 380)
        #endif
    }

    private func searchOntology() async {
        let keys = column.rules.effectiveOntologyKeys
        let query = valueText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard column.rules.isOntologyColumn, !keys.isEmpty, query.count >= 2 else {
            suggestions = []
            return
        }
        isSearching = true
        defer { isSearching = false }
        let service = OfflineOntologySearchService(modelContainer: ontologyStore)
        let queries = keys.flatMap { SDRFOntologyMapping.queries(forOntologyName: $0, columnName: column.name) }
        let buckets = (try? await service.search(text: query, queries: queries, matchType: .contains, limitPerQuery: 8)) ?? [:]
        var collected: [LocalSDRFOntologySuggestion] = []
        for (ontologyQuery, items) in buckets {
            let typeKey = ontologyQuery.typeKey
            for item in items {
                switch item {
                case .simpleTerm(let term):
                    collected.append(LocalSDRFOntologySuggestion(id: "\(typeKey)::\(term.id)", label: term.title, subtitle: "\(term.accession ?? term.id) · \(typeKey)"))
                case .taxonomy(let term):
                    collected.append(LocalSDRFOntologySuggestion(id: "\(typeKey)::\(term.id)", label: term.scientificName, subtitle: "\(term.commonName ?? term.id) · \(typeKey)"))
                case .chemicalCompound(let term):
                    collected.append(LocalSDRFOntologySuggestion(id: "\(typeKey)::\(term.id)", label: term.name, subtitle: "\(term.accession ?? term.id) · \(typeKey)"))
                case .subcellularLocation(let term):
                    collected.append(LocalSDRFOntologySuggestion(id: "\(typeKey)::\(term.id)", label: term.title, subtitle: "\(term.accession ?? term.id) · \(typeKey)"))
                case .unimod(let term):
                    collected.append(LocalSDRFOntologySuggestion(id: "\(typeKey)::\(term.id)", label: term.name, subtitle: "\(term.accession ?? term.id) · \(typeKey)"))
                }
            }
        }
        suggestions = Array(collected.prefix(12))
    }
}

private struct LocalSDRFAddColumnSheet: View {
    @Environment(\.dismiss) private var dismiss

    let onAdd: (String, String, String?, Bool) -> Void

    @State private var name = ""
    @State private var columnType = "characteristics"
    @State private var ontologyType = ""
    @State private var mandatory = false

    private let types = ["characteristics", "comment", "factor value", "special"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Column") {
                    TextField("Header name (e.g. characteristics[treatment])", text: $name)
                        .accessibilityIdentifier("localSdrfNewColumnNameField")
                    Picker("Type", selection: $columnType) {
                        ForEach(types, id: \.self) { t in
                            Text(t).tag(t)
                        }
                    }
                    TextField("Ontology key (optional, e.g. ncbitaxon)", text: $ontologyType)
                    Toggle("Required", isOn: $mandatory)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Add Column")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        onAdd(name, columnType, ontologyType.isEmpty ? nil : ontologyType, mandatory)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("confirmAddLocalSdrfColumnButton")
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 280)
        #endif
    }
}

struct AttachLocalSDRFToJobSheet: View {
    @Environment(AppSession.self) private var appSession
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \CachedInstrumentJob.createdAt, order: .reverse) private var jobs: [CachedInstrumentJob]
    @Query private var allColumns: [CachedMetadataColumn]

    let document: LocalSDRFDocument
    let store: LocalSDRFDocumentStore
    let onAttached: (LocalSDRFDocument) -> Void

    @State private var searchText = ""
    @State private var newJobName = ""
    @State private var newJobType = "analysis"
    @State private var isCreatingJob = false
    @State private var jobPendingReplaceConfirmation: CachedInstrumentJob?
    @State private var isAttaching = false
    @State private var errorMessage: String?
    @State private var isShowingError = false

    private var filteredJobs: [CachedInstrumentJob] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return jobs }
        return jobs.filter { ($0.jobName ?? "").localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Document") {
                    LabeledContent("File", value: document.suggestedFileName)
                    LabeledContent("Samples", value: "\(document.sampleCount)")
                    LabeledContent("Columns", value: "\(document.columns.count)")
                }

                Section("Create New Job") {
                    TextField("Job name", text: $newJobName)
                        .accessibilityIdentifier("attachNewJobNameField")
                    Picker("Type", selection: $newJobType) {
                        Text("Analysis").tag("analysis")
                        Text("Maintenance").tag("maintenance")
                        Text("Other").tag("other")
                    }
                    Button {
                        Task { await createJobAndAttach() }
                    } label: {
                        Label("Create Job & Attach", systemImage: "plus.circle")
                    }
                    .disabled(newJobName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isAttaching || isCreatingJob)
                    .accessibilityIdentifier("createJobAndAttachSdrfButton")
                }

                Section("Existing Jobs") {
                    TextField("Filter jobs", text: $searchText)
                        .accessibilityIdentifier("attachJobSearchField")
                    if filteredJobs.isEmpty {
                        Text("No cached jobs found.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredJobs, id: \.clientID) { job in
                            Button {
                                handleJobSelected(job)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(job.jobName ?? "Untitled Job")
                                        Text(job.metadataTableServerID != nil ? "Has metadata table" : (job.serverID == nil ? "Offline draft" : "No metadata table yet"))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if job.metadataTableServerID != nil || store.pendingDocument(forJobClientID: job.clientID) != nil {
                                        Image(systemName: "exclamationmark.triangle")
                                            .foregroundStyle(.orange)
                                    }
                                }
                            }
                            .disabled(isAttaching)
                            .accessibilityIdentifier("attachTargetJobRow_\(job.jobName ?? job.clientID.uuidString)")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Attach to Job")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .confirmationDialog(
                "Replace existing metadata table?",
                isPresented: Binding(
                    get: { jobPendingReplaceConfirmation != nil },
                    set: { if !$0 { jobPendingReplaceConfirmation = nil } }
                ),
                titleVisibility: .visible,
                presenting: jobPendingReplaceConfirmation
            ) { job in
                Button("Replace Table", role: .destructive) {
                    Task { await performAttach(to: job) }
                }
                .accessibilityIdentifier("confirmReplaceJobMetadataButton")
                Button("Cancel", role: .cancel) {}
            } message: { job in
                Text(LocalSDRFAttachCoordinator.replacePromptMessage(
                    jobName: job.jobName ?? "This job",
                    fileName: document.suggestedFileName,
                    skippedStaffColumns: LocalSDRFAttachCoordinator.skippedStaffColumnNames(document: document, job: job, cachedColumns: allColumns)
                ))
            }
            .alert("Couldn't attach SDRF file", isPresented: $isShowingError) {
                Button("OK") {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 460)
        #endif
    }

    private func handleJobSelected(_ job: CachedInstrumentJob) {
        let pending = store.pendingDocument(forJobClientID: job.clientID)
        if LocalSDRFAttachCoordinator.jobHasExistingMetadataData(job: job, cachedColumns: allColumns, pendingDocument: pending) {
            jobPendingReplaceConfirmation = job
        } else {
            Task { await performAttach(to: job) }
        }
    }

    private func createJobAndAttach() async {
        let trimmed = newJobName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isCreatingJob = true
        defer { isCreatingJob = false }
        let job = CachedInstrumentJob(
            jobName: trimmed,
            jobType: newJobType,
            status: "draft"
        )
        modelContext.insert(job)
        do {
            try modelContext.save()
            let services = appSession.makeSyncServices()
            try await services.outboxSync.enqueueCreateInstrumentJob(clientID: job.clientID)
            await performAttach(to: job)
        } catch {
            errorMessage = error.localizedDescription
            isShowingError = true
        }
    }

    private func performAttach(to job: CachedInstrumentJob) async {
        isAttaching = true
        defer { isAttaching = false }
        do {
            let services = appSession.makeSyncServices()
            let updatedDoc = try await LocalSDRFAttachCoordinator.attach(
                document: document,
                toJob: job,
                store: store,
                outboxSync: services.outboxSync
            )
            onAttached(updatedDoc)
            if !appSession.isForceOffline {
                Task { await appSession.replayOutbox() }
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
            isShowingError = true
        }
    }
}
