import CupcakeModels
import SwiftUI
#if os(macOS)
import AppKit
#endif

struct MetadataGridCellSelection: Equatable, Hashable {
    let columnServerID: Int64
    let sampleIndex: Int
}

struct MetadataEditorGridView: View {
    let columns: [CachedMetadataColumn]
    let sampleCount: Int
    let sampleLabels: [Int: String]
    let rulesByColumnID: [Int64: MetadataEditorColumnRules]
    let pendingSamplesByColumnID: [Int64: MetadataPendingColumnScope]
    let conflictColumnIDs: Set<Int64>
    var ontologyLookup: ((String, [String]) -> Bool)? = nil
    let canEditColumn: (CachedMetadataColumn) -> Bool
    @Binding var selectedRange: MetadataCellRange?
    @Binding var isRangeSelectionMode: Bool
    let onEditCell: (CachedMetadataColumn, Int) -> Void
    let onFillDown: () -> Void
    let onOpenFillSeries: () -> Void
    let onClearRange: () -> Void
    let onCopyTSV: () -> Void
    let onOpenPastePreview: () -> Void
    let onOpenFindReplace: () -> Void
    let onUndo: () -> Void
    let onRedo: () -> Void
    let onOpenColumnSettings: (CachedMetadataColumn) -> Void
    let onOpenColumnAutofill: (CachedMetadataColumn) -> Void
    let onOpenColumnFindReplace: (CachedMetadataColumn) -> Void
    let onDeleteColumn: ((CachedMetadataColumn) -> Void)?

    @State private var headerScrollPosition = ScrollPosition(edge: .leading)
    @FocusState private var isGridFocused: Bool

    private let sampleColumnWidth: CGFloat = 152
    private let dataColumnWidth: CGFloat = 156
    private let headerHeight: CGFloat = 46
    private let rowHeight: CGFloat = 44

    var body: some View {
        if columns.isEmpty {
            ContentUnavailableView(
                "No Matching Columns",
                systemImage: "tablecells",
                description: Text("Try clearing your search or filter.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if sampleCount <= 0 {
            ContentUnavailableView(
                "No Samples",
                systemImage: "number",
                description: Text("Add samples to edit cells in grid layout.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let evaluationsByColumn: [Int64: [Int: MetadataCellEvaluation]] = Dictionary(
                uniqueKeysWithValues: columns.map { column in
                    let editable = canEditColumn(column)
                    let rules = rulesByColumnID[column.serverID] ?? MetadataEditorColumnRules.from(column: column)
                    return (
                        column.serverID,
                        MetadataEditorEngine.evaluateColumn(
                            column: column,
                            sampleCount: sampleCount,
                            canEdit: editable,
                            pendingScope: pendingSamplesByColumnID[column.serverID],
                            hasSyncConflict: conflictColumnIDs.contains(column.serverID),
                            rules: rules,
                            ontologyLookup: ontologyLookup
                        )
                    )
                }
            )
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text("Sample")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .frame(width: sampleColumnWidth, height: headerHeight, alignment: .leading)
                        .background(.bar)
                        .metadataGridCellBorders()
                        .accessibilityIdentifier("metadataGridSampleColumnHeader")

                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 0) {
                            ForEach(columns) { column in
                                columnHeaderCell(column)
                            }
                        }
                        .frame(height: headerHeight)
                    }
                    .scrollPosition($headerScrollPosition)
                    .scrollDisabled(true)
                    .frame(height: headerHeight)
                }
                .frame(height: headerHeight)
                .accessibilityElement(children: .contain)

                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(1...sampleCount, id: \.self) { sampleIndex in
                                Text(sampleLabels[sampleIndex] ?? "Sample \(sampleIndex)")
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .padding(.horizontal, 10)
                                    .frame(width: sampleColumnWidth, height: rowHeight, alignment: .leading)
                                    .background(sampleIndex.isMultiple(of: 2) ? Color.secondary.opacity(0.04) : Color.clear)
                                    .metadataGridCellBorders()
                                    .accessibilityIdentifier("metadataGridSampleHeader_\(sampleIndex)")
                            }
                        }
                        .frame(width: sampleColumnWidth)

                        ScrollView(.horizontal) {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(1...sampleCount, id: \.self) { sampleIndex in
                                    LazyHStack(spacing: 0) {
                                        ForEach(Array(columns.enumerated()), id: \.element.id) { colIndex, column in
                                            let editable = canEditColumn(column)
                                            let eval = evaluationsByColumn[column.serverID]?[sampleIndex] ?? MetadataCellEvaluation(
                                                value: "",
                                                state: .emptyOptional,
                                                validationError: nil,
                                                isLocked: !editable,
                                                isPendingSync: false,
                                                hasSyncConflict: false
                                            )
                                            let coord = MetadataCellCoord(columnIndex: colIndex, sampleIndex: sampleIndex)
                                            let isFocus = selectedRange?.focus == coord
                                            let isInRange = selectedRange?.contains(columnIndex: colIndex, sampleIndex: sampleIndex) ?? false
                                            gridCellButton(
                                                column: column,
                                                columnIndex: colIndex,
                                                sampleIndex: sampleIndex,
                                                evaluation: eval,
                                                editable: editable,
                                                isFocus: isFocus,
                                                isInRange: isInRange
                                            )
                                        }
                                    }
                                    .frame(height: rowHeight)
                                }
                            }
                        }
                        .onScrollGeometryChange(for: CGFloat.self) { geometry in
                            geometry.contentOffset.x
                        } action: { _, newOffsetX in
                            headerScrollPosition.scrollTo(x: max(0, newOffsetX))
                        }
                    }
                }
            }
            .focusable(true)
            .focused($isGridFocused)
            .focusEffectDisabled()
            .onAppear {
                DispatchQueue.main.async {
                    isGridFocused = true
                }
            }
            .onKeyPress(phases: .down) { press in
                let extend = press.modifiers.contains(.shift)
                if press.modifiers.contains(.command) {
                    switch press.characters.lowercased() {
                    case "c":
                        onCopyTSV()
                        return .handled
                    case "v":
                        onOpenPastePreview()
                        return .handled
                    case "d":
                        onFillDown()
                        return .handled
                    case "f":
                        onOpenFindReplace()
                        return .handled
                    case "z":
                        if extend {
                            onRedo()
                        } else {
                            onUndo()
                        }
                        return .handled
                    default:
                        break
                    }
                }
                switch press.key {
                case .upArrow:
                    selectedRange = MetadataSpreadsheetEngine.moveSelection(
                        current: selectedRange, direction: .up, extendSelection: extend,
                        columnCount: columns.count, sampleCount: sampleCount
                    )
                    return .handled
                case .downArrow:
                    selectedRange = MetadataSpreadsheetEngine.moveSelection(
                        current: selectedRange, direction: .down, extendSelection: extend,
                        columnCount: columns.count, sampleCount: sampleCount
                    )
                    return .handled
                case .leftArrow:
                    selectedRange = MetadataSpreadsheetEngine.moveSelection(
                        current: selectedRange, direction: .left, extendSelection: extend,
                        columnCount: columns.count, sampleCount: sampleCount
                    )
                    return .handled
                case .rightArrow:
                    selectedRange = MetadataSpreadsheetEngine.moveSelection(
                        current: selectedRange, direction: .right, extendSelection: extend,
                        columnCount: columns.count, sampleCount: sampleCount
                    )
                    return .handled
                case .tab:
                    selectedRange = MetadataSpreadsheetEngine.moveSelection(
                        current: selectedRange, direction: extend ? .tabBackward : .tabForward, extendSelection: false,
                        columnCount: columns.count, sampleCount: sampleCount
                    )
                    return .handled
                case .return:
                    guard let focus = selectedRange?.focus,
                          columns.indices.contains(focus.columnIndex) else {
                        return .ignored
                    }
                    let column = columns[focus.columnIndex]
                    guard canEditColumn(column) else { return .ignored }
                    onEditCell(column, focus.sampleIndex)
                    return .handled
                case .delete, .deleteForward:
                    if selectedRange != nil {
                        onClearRange()
                        return .handled
                    }
                    return .ignored
                case .escape:
                    if let focus = selectedRange?.focus {
                        selectedRange = MetadataCellRange(anchor: focus, focus: focus)
                        isRangeSelectionMode = false
                        return .handled
                    }
                    return .ignored
                default:
                    return .ignored
                }
            }
            .accessibilityIdentifier("metadataEditorGridView")
        }
    }

    @ViewBuilder
    private func columnHeaderCell(_ column: CachedMetadataColumn) -> some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 3) {
                    Text(column.displayName ?? column.name)
                        .font(.caption.bold())
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if column.mandatory {
                        Image(systemName: "asterisk")
                            .font(.system(size: 8))
                            .foregroundStyle(.red)
                    }
                    if column.staffOnly {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 9))
                            .foregroundStyle(.orange)
                            .accessibilityIdentifier("staffOnlyBadge_\(column.name)")
                    }
                    if column.readonly || column.hidden {
                        Image(systemName: column.hidden ? "eye.slash" : "lock")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                }
                Text(column.type)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 2)
            Menu {
                Button { onOpenColumnSettings(column) } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                Button { onOpenColumnAutofill(column) } label: {
                    Label("Autofill", systemImage: "wand.and.stars")
                }
                Button { onOpenColumnFindReplace(column) } label: {
                    Label("Find & Replace", systemImage: "text.magnifyingglass")
                }
                if let onDeleteColumn {
                    Button(role: .destructive) { onDeleteColumn(column) } label: {
                        Label("Delete Column", systemImage: "trash")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .frame(width: 22, height: 22)
            .accessibilityLabel("Column Actions for \(column.displayName ?? column.name)")
            .accessibilityIdentifier("metadataTableColumnMenu_\(column.name)")
        }
        .padding(.horizontal, 8)
        .frame(width: dataColumnWidth, height: headerHeight, alignment: .leading)
        .background(.bar)
        .metadataGridCellBorders()
    }

    @ViewBuilder
    private func gridCellButton(
        column: CachedMetadataColumn,
        columnIndex: Int,
        sampleIndex: Int,
        evaluation: MetadataCellEvaluation,
        editable: Bool,
        isFocus: Bool,
        isInRange: Bool
    ) -> some View {
        let coord = MetadataCellCoord(columnIndex: columnIndex, sampleIndex: sampleIndex)
        Button {
            isGridFocused = true
            #if os(macOS)
            let isShiftHeld = NSEvent.modifierFlags.contains(.shift)
            #else
            let isShiftHeld = false
            #endif
            if isShiftHeld || isRangeSelectionMode {
                if let current = selectedRange {
                    selectedRange = current.extended(to: coord)
                } else {
                    selectedRange = MetadataCellRange(anchor: coord, focus: coord)
                }
            } else {
                selectedRange = MetadataCellRange(anchor: coord, focus: coord)
                if editable {
                    onEditCell(column, sampleIndex)
                }
            }
        } label: {
            HStack(spacing: 4) {
                if evaluation.state != .filled && evaluation.state != .emptyOptional {
                    Image(systemName: evaluation.state.symbolName)
                        .font(.caption2)
                        .foregroundStyle(evaluation.state.displayColor)
                }
                Text(evaluation.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "-" : evaluation.value)
                    .font(.caption)
                    .foregroundStyle(editable ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(width: dataColumnWidth, height: rowHeight, alignment: .leading)
            .background(
                isInRange
                    ? Color.accentColor.opacity(isFocus ? 0.2 : 0.12)
                    : (evaluation.state == .filled || evaluation.state == .emptyOptional ? Color.clear : evaluation.state.fillColor)
            )
            .overlay {
                if isFocus {
                    Rectangle().stroke(Color.accentColor, lineWidth: 2)
                } else if isInRange {
                    Rectangle().stroke(Color.accentColor.opacity(0.65), lineWidth: 1)
                } else if evaluation.state == .emptyRequired || evaluation.state == .invalid || evaluation.state == .syncConflict {
                    Rectangle().stroke(evaluation.state.displayColor.opacity(0.8), lineWidth: 1)
                }
            }
            .metadataGridCellBorders()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!editable && !isRangeSelectionMode)
        .contextMenu {
            if editable {
                Button {
                    selectedRange = MetadataCellRange(anchor: coord, focus: coord)
                    onEditCell(column, sampleIndex)
                } label: {
                    Label("Edit Value", systemImage: "pencil")
                }
            }
            Button {
                if let current = selectedRange {
                    selectedRange = current.extended(to: coord)
                } else {
                    selectedRange = MetadataCellRange(anchor: coord, focus: coord)
                }
            } label: {
                Label("Extend Selection Here", systemImage: "selection.pin.in.out")
            }
            Button {
                selectedRange = MetadataCellRange(
                    anchor: MetadataCellCoord(columnIndex: columnIndex, sampleIndex: 1),
                    focus: MetadataCellCoord(columnIndex: columnIndex, sampleIndex: sampleCount)
                )
            } label: {
                Label("Select Column Samples", systemImage: "arrow.up.and.down.text.horizontal")
            }
            if editable {
                Divider()
                Button {
                    if selectedRange == nil || !(selectedRange?.contains(columnIndex: columnIndex, sampleIndex: sampleIndex) ?? false) {
                        selectedRange = MetadataCellRange(anchor: coord, focus: coord)
                    }
                    onFillDown()
                } label: {
                    Label("Fill Down", systemImage: "arrow.down.to.line")
                }
                Button {
                    if selectedRange == nil || !(selectedRange?.contains(columnIndex: columnIndex, sampleIndex: sampleIndex) ?? false) {
                        selectedRange = MetadataCellRange(anchor: coord, focus: coord)
                    }
                    onOpenFillSeries()
                } label: {
                    Label("Fill Series…", systemImage: "list.number")
                }
                Button(role: .destructive) {
                    if selectedRange == nil || !(selectedRange?.contains(columnIndex: columnIndex, sampleIndex: sampleIndex) ?? false) {
                        selectedRange = MetadataCellRange(anchor: coord, focus: coord)
                    }
                    onClearRange()
                } label: {
                    Label("Clear Selection", systemImage: "eraser")
                }
            }
            Divider()
            Button {
                if selectedRange == nil || !(selectedRange?.contains(columnIndex: columnIndex, sampleIndex: sampleIndex) ?? false) {
                    selectedRange = MetadataCellRange(anchor: coord, focus: coord)
                }
                onCopyTSV()
            } label: {
                Label("Copy TSV", systemImage: "doc.on.doc")
            }
            if editable {
                Button {
                    selectedRange = MetadataCellRange(anchor: coord, focus: coord)
                    onOpenPastePreview()
                } label: {
                    Label("Paste TSV…", systemImage: "doc.on.clipboard")
                }
            }
        }
        .accessibilityLabel("\(column.displayName ?? column.name), sample \(sampleIndex), \(evaluation.value.isEmpty ? "empty" : evaluation.value), \(evaluation.state.label)")
        .accessibilityHint(evaluation.validationError ?? (editable ? "Opens value editor" : "Locked"))
        .accessibilityIdentifier("metadataTableCell_\(column.name)_\(sampleIndex)")
    }
}

struct MetadataEditorGroupedView: View {
    let columns: [CachedMetadataColumn]
    let sampleCount: Int
    let sampleLabels: [Int: String]
    let rulesByColumnID: [Int64: MetadataEditorColumnRules]
    let pendingSamplesByColumnID: [Int64: MetadataPendingColumnScope]
    let conflictColumnIDs: Set<Int64>
    var ontologyLookup: ((String, [String]) -> Bool)? = nil
    let needsAttentionOnly: Bool
    let canEditColumn: (CachedMetadataColumn) -> Bool
    @Binding var selectedCell: MetadataGridCellSelection?
    @Binding var expandedUniqueColumnIDs: Set<Int64>
    let onEditGroup: (CachedMetadataColumn, [Int]?) -> Void
    let onOpenColumnSettings: (CachedMetadataColumn) -> Void
    let onOpenColumnAutofill: (CachedMetadataColumn) -> Void
    let onOpenColumnFindReplace: (CachedMetadataColumn) -> Void
    let onDeleteColumn: ((CachedMetadataColumn) -> Void)?

    var body: some View {
        if columns.isEmpty {
            Section {
                Text("No columns match this filter.")
                    .foregroundStyle(.secondary)
            }
        } else {
            ForEach(columns) { column in
                let editable = canEditColumn(column)
                let rules = rulesByColumnID[column.serverID] ?? MetadataEditorColumnRules.from(column: column)
                let summary = MetadataEditorEngine.buildGroups(
                    column: column,
                    sampleCount: sampleCount,
                    canEdit: editable,
                    pendingScope: pendingSamplesByColumnID[column.serverID],
                    hasSyncConflict: conflictColumnIDs.contains(column.serverID),
                    rules: rules,
                    ontologyLookup: ontologyLookup
                )
                let displayedGroups = needsAttentionOnly
                    ? summary.groups.filter(\.needsAttention)
                    : summary.groups
                Section {
                    if summary.isCollapsedUniquePerSample && !expandedUniqueColumnIDs.contains(column.serverID) {
                        Button {
                            expandedUniqueColumnIDs.insert(column.serverID)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(summary.collapsedLabel)
                                        .foregroundStyle(.primary)
                                    if summary.emptyRequiredCount > 0 || summary.invalidCount > 0 {
                                        Text("\(summary.emptyRequiredCount) required empty, \(summary.invalidCount) invalid")
                                            .font(.caption)
                                            .foregroundStyle(.orange)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(summary.accessibilitySummary(columnTitle: column.displayName ?? column.name, sampleCount: sampleCount))
                        .accessibilityHint("Expands individual sample values")
                        .accessibilityIdentifier("metadataTableListRow_\(column.name)")
                    } else {
                        if summary.isCollapsedUniquePerSample {
                            Button("Collapse \(summary.collapsedLabel)") {
                                expandedUniqueColumnIDs.remove(column.serverID)
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        ForEach(Array(displayedGroups.enumerated()), id: \.element.id) { index, group in
                            let targetIndices: [Int]? = (group.sampleIndices.count == sampleCount && column.modifiers.isEmpty)
                                ? nil
                                : group.sampleIndices
                            Button {
                                if let firstSample = group.sampleIndices.first {
                                    selectedCell = MetadataGridCellSelection(columnServerID: column.serverID, sampleIndex: firstSample)
                                }
                                if editable {
                                    onEditGroup(column, targetIndices)
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: group.state.symbolName)
                                        .font(.caption)
                                        .foregroundStyle(group.state.displayColor)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(group.displayValue)
                                            .foregroundStyle(editable ? .primary : .secondary)
                                        Text(group.rangeLabel)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        if let error = group.validationError {
                                            Text(error)
                                                .font(.caption2)
                                                .foregroundStyle(.red)
                                        }
                                    }
                                    Spacer()
                                    if !editable {
                                        Image(systemName: "lock")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!editable)
                            .accessibilityLabel("\(column.displayName ?? column.name), \(group.displayValue), \(group.rangeLabel), \(group.state.label)")
                            .accessibilityHint(group.validationError ?? (editable ? "Edits samples in this group" : "Locked"))
                            .accessibilityIdentifier(index == 0 ? "metadataTableListRow_\(column.name)" : "metadataGroupRow_\(column.name)_\(index)")
                        }
                    }
                } header: {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 4) {
                                Text(column.displayName ?? column.name)
                                    .font(.subheadline.weight(.semibold))
                                if column.mandatory {
                                    Image(systemName: "asterisk")
                                        .font(.caption2)
                                        .foregroundStyle(.red)
                                        .accessibilityLabel("Required")
                                }
                                if column.staffOnly {
                                    Image(systemName: "lock.shield")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                        .accessibilityLabel("Staff only")
                                        .accessibilityIdentifier("staffOnlyBadge_\(column.name)")
                                }
                                if column.readonly {
                                    Image(systemName: "lock")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .accessibilityLabel("Read only")
                                }
                                if column.hidden {
                                    Image(systemName: "eye.slash")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .accessibilityLabel("Hidden")
                                }
                                if rules.isOntologyColumn {
                                    Image(systemName: "list.bullet.rectangle")
                                        .font(.caption2)
                                        .foregroundStyle(.blue)
                                        .accessibilityLabel("Ontology column")
                                }
                            }
                            Text(column.type)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Menu {
                            Button { onOpenColumnSettings(column) } label: {
                                Label("Settings", systemImage: "gearshape")
                            }
                            .accessibilityIdentifier("metadataTableColumnSettingsMenuItem_\(column.name)")
                            Button { onOpenColumnAutofill(column) } label: {
                                Label("Autofill", systemImage: "wand.and.stars")
                            }
                            .accessibilityIdentifier("metadataTableColumnAutofillMenuItem_\(column.name)")
                            Button { onOpenColumnFindReplace(column) } label: {
                                Label("Find & Replace", systemImage: "text.magnifyingglass")
                            }
                            .accessibilityIdentifier("metadataTableColumnFindReplaceMenuItem_\(column.name)")
                            if let onDeleteColumn {
                                Button(role: .destructive) { onDeleteColumn(column) } label: {
                                    Label("Delete Column", systemImage: "trash")
                                }
                                .accessibilityIdentifier("metadataTableColumnDeleteMenuItem_\(column.name)")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .accessibleTapTarget()
                        }
                        .accessibilityLabel("Column Actions for \(column.displayName ?? column.name)")
                        .accessibilityIdentifier("metadataTableColumnMenu_\(column.name)")
                    }
                    .textCase(nil)
                }
            }
        }
    }
}

struct MetadataEditorSampleCardView: View {
    let columns: [CachedMetadataColumn]
    let sampleCount: Int
    let sampleLabels: [Int: String]
    let rulesByColumnID: [Int64: MetadataEditorColumnRules]
    let pendingSamplesByColumnID: [Int64: MetadataPendingColumnScope]
    let conflictColumnIDs: Set<Int64>
    var ontologyLookup: ((String, [String]) -> Bool)? = nil
    let needsAttentionOnly: Bool
    let canEditColumn: (CachedMetadataColumn) -> Bool
    @Binding var currentSampleIndex: Int
    let onEditCell: (CachedMetadataColumn, Int) -> Void

    var body: some View {
        if sampleCount <= 0 {
            ContentUnavailableView(
                "No Samples",
                systemImage: "person.text.rectangle",
                description: Text("Add samples to inspect sample cards.")
            )
        } else {
            VStack(spacing: 0) {
                HStack {
                    Button {
                        currentSampleIndex = max(1, currentSampleIndex - 1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .accessibleTapTarget()
                    }
                    .disabled(currentSampleIndex <= 1)
                    .accessibilityLabel("Previous Sample")
                    .accessibilityIdentifier("sampleCardPreviousButton")

                    Spacer()

                    VStack(spacing: 2) {
                        Text(sampleLabels[currentSampleIndex] ?? "Sample \(currentSampleIndex)")
                            .font(.headline)
                            .lineLimit(1)
                        Text("Sample \(currentSampleIndex) of \(sampleCount)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityIdentifier("sampleCardHeaderLabel")

                    Spacer()

                    Button {
                        currentSampleIndex = min(sampleCount, currentSampleIndex + 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .accessibleTapTarget()
                    }
                    .disabled(currentSampleIndex >= sampleCount)
                    .accessibilityLabel("Next Sample")
                    .accessibilityIdentifier("sampleCardNextButton")
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                Divider()

                #if os(iOS)
                TabView(selection: $currentSampleIndex) {
                    ForEach(1...sampleCount, id: \.self) { sampleIndex in
                        sampleCardList(for: sampleIndex)
                            .tag(sampleIndex)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                #else
                sampleCardList(for: currentSampleIndex)
                #endif
            }
            .accessibilityIdentifier("metadataSampleCardView")
        }
    }

    @ViewBuilder
    private func sampleCardList(for sampleIndex: Int) -> some View {
        List {
            let rows: [(CachedMetadataColumn, MetadataCellEvaluation, Bool)] = columns.compactMap { column in
                let values = MetadataEditorEngine.resolvedValues(for: column, sampleCount: sampleCount)
                let editable = canEditColumn(column)
                let rules = rulesByColumnID[column.serverID] ?? MetadataEditorColumnRules.from(column: column)
                let eval = MetadataEditorEngine.evaluateCell(
                    value: values[sampleIndex] ?? "",
                    mandatory: column.mandatory,
                    hidden: column.hidden,
                    canEdit: editable,
                    isPendingSync: pendingSamplesByColumnID[column.serverID]?.isPending(sampleIndex: sampleIndex) ?? false,
                    hasSyncConflict: conflictColumnIDs.contains(column.serverID),
                    rules: rules,
                    ontologyLookup: ontologyLookup
                )
                if needsAttentionOnly && !eval.needsAttention {
                    return nil
                }
                return (column, eval, editable)
            }
            if rows.isEmpty {
                Text(needsAttentionOnly ? "No issues on this sample." : "No columns match this filter.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(rows, id: \.0.id) { column, eval, editable in
                    Button {
                        if editable {
                            onEditCell(column, sampleIndex)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: eval.state.symbolName)
                                .foregroundStyle(eval.state.displayColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(column.displayName ?? column.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(eval.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "(Empty)" : eval.value)
                                    .font(.caption)
                                    .foregroundStyle(editable ? .secondary : .tertiary)
                                if let error = eval.validationError {
                                    Text(error)
                                        .font(.caption2)
                                        .foregroundStyle(.red)
                                }
                            }
                            Spacer()
                            if !editable {
                                Image(systemName: "lock")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!editable)
                    .accessibilityLabel("\(column.displayName ?? column.name), \(eval.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "empty" : eval.value), \(eval.state.label)")
                    .accessibilityHint(eval.validationError ?? (editable ? "Opens value editor" : "Locked"))
                    .accessibilityIdentifier("sampleCardRow_\(column.name)_\(sampleIndex)")
                }
            }
        }
    }
}

struct MetadataEditorOverviewMapView: View {
    let columns: [CachedMetadataColumn]
    let sampleCount: Int
    let rulesByColumnID: [Int64: MetadataEditorColumnRules]
    let pendingSamplesByColumnID: [Int64: MetadataPendingColumnScope]
    let conflictColumnIDs: Set<Int64>
    var ontologyLookup: ((String, [String]) -> Bool)? = nil
    let canEditColumn: (CachedMetadataColumn) -> Bool
    @Binding var zoomStep: Int
    let onSelectColumn: (CachedMetadataColumn) -> Void

    @State private var lastPinchScale: CGFloat = 1.0

    private var zoomLabel: String {
        switch zoomStep {
        case 0: "Colours"
        case 1: "Short values"
        default: "Full cells"
        }
    }

    private var cellWidth: CGFloat {
        switch zoomStep {
        case 0: 22
        case 1: 72
        default: 140
        }
    }

    private var cellHeight: CGFloat {
        switch zoomStep {
        case 0: 22
        case 1: 28
        default: 36
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Zoom: \(zoomLabel)")
                    .font(.caption.weight(.medium))
                    .accessibilityIdentifier("overviewMapZoomLabel")
                Spacer()
                Button {
                    zoomStep = max(0, zoomStep - 1)
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                        .accessibleTapTarget()
                }
                .disabled(zoomStep <= 0)
                .accessibilityLabel("Zoom Out")
                .accessibilityIdentifier("overviewMapZoomOutButton")

                Button {
                    zoomStep = min(2, zoomStep + 1)
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                        .accessibleTapTarget()
                }
                .disabled(zoomStep >= 2)
                .accessibilityLabel("Zoom In")
                .accessibilityIdentifier("overviewMapZoomInButton")
            }
            .padding(.horizontal)
            .padding(.vertical, 6)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(
                        [
                            MetadataCellVisualState.filled,
                            .emptyRequired,
                            .invalid,
                            .notApplicable,
                            .locked,
                            .waitingToSync,
                            .syncConflict
                        ],
                        id: \.self
                    ) { state in
                        HStack(spacing: 3) {
                            Image(systemName: state.symbolName)
                                .font(.caption2)
                                .foregroundStyle(state.displayColor)
                            Text(state.label)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 6)
            }
            Divider()

            if columns.isEmpty || sampleCount <= 0 {
                ContentUnavailableView(
                    "Nothing to Map",
                    systemImage: "square.grid.3x3",
                    description: Text("No matching columns or samples.")
                )
            } else {
                ScrollView([.vertical, .horizontal]) {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(columns) { column in
                            overviewColumnBlock(column)
                        }
                    }
                    .padding()
                }
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            let delta = value.magnification / lastPinchScale
                            if delta > 1.25 {
                                zoomStep = min(2, zoomStep + 1)
                                lastPinchScale = value.magnification
                            } else if delta < 0.8 {
                                zoomStep = max(0, zoomStep - 1)
                                lastPinchScale = value.magnification
                            }
                        }
                        .onEnded { _ in
                            lastPinchScale = 1.0
                        }
                )
            }
        }
        .accessibilityIdentifier("metadataOverviewMapView")
    }

    @ViewBuilder
    private func overviewColumnBlock(_ column: CachedMetadataColumn) -> some View {
        let editable = canEditColumn(column)
        let rules = rulesByColumnID[column.serverID] ?? MetadataEditorColumnRules.from(column: column)
        let pendingScope = pendingSamplesByColumnID[column.serverID]
        let summary = MetadataEditorEngine.buildGroups(
            column: column,
            sampleCount: sampleCount,
            canEdit: editable,
            pendingScope: pendingScope,
            hasSyncConflict: conflictColumnIDs.contains(column.serverID),
            rules: rules,
            ontologyLookup: ontologyLookup
        )
        let evaluationsBySample = MetadataEditorEngine.evaluateColumn(
            column: column,
            sampleCount: sampleCount,
            canEdit: editable,
            pendingScope: pendingScope,
            hasSyncConflict: conflictColumnIDs.contains(column.serverID),
            rules: rules,
            ontologyLookup: ontologyLookup
        )
        let title = column.displayName ?? column.name

        Button {
            onSelectColumn(column)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.caption.bold())
                        .foregroundStyle(.primary)
                    if summary.needsAttention {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
                LazyHStack(spacing: 3) {
                    ForEach(1...sampleCount, id: \.self) { sampleIndex in
                        let eval = evaluationsBySample[sampleIndex] ?? MetadataCellEvaluation(
                            value: "",
                            state: .emptyOptional,
                            validationError: nil,
                            isLocked: !editable,
                            isPendingSync: false,
                            hasSyncConflict: false
                        )
                        overviewTile(sampleIndex: sampleIndex, evaluation: eval)
                    }
                }
                .frame(height: cellHeight)
            }
            .padding(8)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary.accessibilitySummary(columnTitle: title, sampleCount: sampleCount))
        .accessibilityHint("Opens value groups for \(title)")
        .accessibilityIdentifier("overviewMapColumn_\(column.name)")
    }

    @ViewBuilder
    private func overviewTile(sampleIndex: Int, evaluation: MetadataCellEvaluation) -> some View {
        HStack(spacing: 2) {
            if zoomStep == 0 {
                Text(evaluation.state.shortGlyph)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(evaluation.state.displayColor)
            } else {
                Image(systemName: evaluation.state.symbolName)
                    .font(.system(size: 10))
                    .foregroundStyle(evaluation.state.displayColor)
                Text(evaluation.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "\(sampleIndex)" : evaluation.value)
                    .font(.caption2)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, zoomStep == 0 ? 0 : 4)
        .frame(width: cellWidth, height: cellHeight, alignment: zoomStep == 0 ? .center : .leading)
        .background(evaluation.state.fillColor)
        .overlay {
            RoundedRectangle(cornerRadius: 4)
                .stroke(evaluation.state.displayColor.opacity(0.75), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

private extension View {
    func metadataGridCellBorders() -> some View {
        overlay(alignment: .bottom) {
            Rectangle().fill(.separator).frame(height: 0.5)
        }
        .overlay(alignment: .trailing) {
            Rectangle().fill(.separator).frame(width: 0.5)
        }
    }
}
