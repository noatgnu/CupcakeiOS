@testable import Cupcake
import Foundation
import Testing

@MainActor
private final class InMemorySDRFSpreadsheetBackend: MetadataSpreadsheetEditBackend {
    var storedColumns: [MetadataEditableColumn]
    let sampleCount: Int
    var saveCallCount = 0
    var failAll = false
    var failingColumns: Set<String> = []

    init(columns: [MetadataEditableColumn], sampleCount: Int) {
        self.storedColumns = columns
        self.sampleCount = sampleCount
    }

    func loadColumns() -> [MetadataEditableColumn] {
        storedColumns
    }

    func applySampleChanges(
        toColumnKey columnKey: String,
        changes: [MetadataSampleCellChange]
    ) async -> MetadataColumnApplyOutcome {
        if failAll || failingColumns.contains(columnKey) {
            return .failed(message: "Offline store unavailable")
        }
        guard let index = storedColumns.firstIndex(where: { $0.id == columnKey }) else {
            return .failed(message: "Unknown column")
        }
        let col = storedColumns[index]
        guard col.canEdit else {
            return .failed(message: "Locked column")
        }
        let updatedModifiers = MetadataSpreadsheetEngine.applyChangesToModifiers(existing: col.modifiers, changes: changes)
        storedColumns[index] = MetadataEditableColumn(
            id: col.id,
            name: col.name,
            displayName: col.displayName,
            type: col.type,
            value: col.value,
            notApplicable: col.notApplicable,
            notAvailable: col.notAvailable,
            modifiers: updatedModifiers,
            mandatory: col.mandatory,
            canEdit: col.canEdit,
            rules: col.rules
        )
        return .applied(queuedOffline: false)
    }

    func save() async -> String? {
        saveCallCount += 1
        return nil
    }
}

struct MetadataSpreadsheetEngineTests {
    @Test
    func fillDownFillSeriesAndClearRangeRespectEditableColumns() {
        let organism = MetadataEditableColumn(
            id: "col-organism",
            name: "characteristics[organism]",
            value: "",
            modifiers: [MetadataEditableModifier(samples: "1", value: "Homo sapiens")],
            canEdit: true
        )
        let sampleName = MetadataEditableColumn(
            id: "col-sample",
            name: "source name",
            value: "",
            modifiers: [MetadataEditableModifier(samples: "1", value: "sample 01")],
            canEdit: true
        )
        let locked = MetadataEditableColumn(
            id: "col-locked",
            name: "comment[instrument]",
            value: "Orbitrap",
            canEdit: false
        )
        let columns = [organism, sampleName, locked]

        let fillDownRange = MetadataCellRange(
            anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
            focus: MetadataCellCoord(columnIndex: 2, sampleIndex: 4)
        )
        let fillDownPatches = MetadataSpreadsheetEngine.computeFillDown(
            columns: columns,
            sampleCount: 4,
            range: fillDownRange
        )
        #expect(fillDownPatches.count == 2)
        #expect(fillDownPatches.map(\.columnKey) == ["col-organism", "col-sample"])
        #expect(fillDownPatches[0].after == [
            MetadataSampleCellChange(sampleIndex: 2, value: "Homo sapiens"),
            MetadataSampleCellChange(sampleIndex: 3, value: "Homo sapiens"),
            MetadataSampleCellChange(sampleIndex: 4, value: "Homo sapiens")
        ])

        let singleRowOne = MetadataSpreadsheetEngine.computeFillDown(
            columns: columns,
            sampleCount: 4,
            range: MetadataCellRange(
                anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
                focus: MetadataCellCoord(columnIndex: 0, sampleIndex: 1)
            )
        )
        #expect(singleRowOne.isEmpty)

        let singleRowTwo = MetadataSpreadsheetEngine.computeFillDown(
            columns: columns,
            sampleCount: 4,
            range: MetadataCellRange(
                anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 2),
                focus: MetadataCellCoord(columnIndex: 0, sampleIndex: 2)
            )
        )
        #expect(singleRowTwo.count == 1)
        #expect(singleRowTwo[0].after == [MetadataSampleCellChange(sampleIndex: 2, value: "Homo sapiens")])

        let inferred = MetadataFillSeriesConfig.inferred(from: "sample 01")
        #expect(inferred.template == "sample {n}")
        #expect(inferred.startNumber == 1)
        #expect(inferred.zeroPadWidth == 2)

        let seriesRange = MetadataCellRange(
            anchor: MetadataCellCoord(columnIndex: 1, sampleIndex: 1),
            focus: MetadataCellCoord(columnIndex: 1, sampleIndex: 3)
        )
        let seriesPatches = MetadataSpreadsheetEngine.computeFillSeries(
            columns: columns,
            sampleCount: 4,
            range: seriesRange,
            config: inferred
        )
        #expect(seriesPatches.count == 1)
        #expect(seriesPatches[0].after == [
            MetadataSampleCellChange(sampleIndex: 2, value: "sample 02"),
            MetadataSampleCellChange(sampleIndex: 3, value: "sample 03")
        ])

        let clearPatches = MetadataSpreadsheetEngine.computeClearRange(
            columns: columns,
            sampleCount: 4,
            range: MetadataCellRange(
                anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
                focus: MetadataCellCoord(columnIndex: 2, sampleIndex: 2)
            )
        )
        #expect(clearPatches.map(\.columnKey) == ["col-organism", "col-sample"])
        #expect(clearPatches[0].after == [MetadataSampleCellChange(sampleIndex: 1, value: "")])
    }

    @Test
    func copyAndPasteTSVFlagsInvalidValuesAndSkipsLockedCells() {
        let organism = MetadataEditableColumn(
            id: "col-organism",
            name: "characteristics[organism]",
            value: "Homo sapiens",
            canEdit: true,
            rules: MetadataEditorColumnRules(ontologyType: "species")
        )
        let temp = MetadataEditableColumn(
            id: "col-temp",
            name: "characteristics[temperature]",
            value: "37 C",
            canEdit: true,
            rules: MetadataEditorColumnRules(inputType: "number_with_unit", units: ["C", "K"])
        )
        let locked = MetadataEditableColumn(
            id: "col-locked",
            name: "comment[instrument]",
            value: "Orbitrap",
            canEdit: false
        )
        let columns = [organism, temp, locked]

        let exportRange = MetadataCellRange(
            anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
            focus: MetadataCellCoord(columnIndex: 1, sampleIndex: 2)
        )
        let exported = MetadataSpreadsheetEngine.exportTSV(columns: columns, sampleCount: 2, range: exportRange)
        #expect(exported == "Homo sapiens\t37 C\nHomo sapiens\t37 C")

        let pastedTSV = "Mus musculus\t25 C\tIgnoredLocked\nUnknownBeast\t99 F\tIgnoredLocked\nExtraRow\t10 C\tExtra"
        let preview = MetadataSpreadsheetEngine.previewTSVPaste(
            rawTSV: pastedTSV,
            columns: columns,
            sampleCount: 2,
            startCoord: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
            ontologyLookup: { value, _ in value == "Mus musculus" || value == "Homo sapiens" }
        )

        #expect(preview.truncatedRowCount == 1)
        #expect(preview.truncatedColumnCount == 0)
        #expect(preview.editableCellCount == 4)
        #expect(preview.skippedLockedCount == 2)
        #expect(preview.flaggedCellCount == 2)
        #expect(preview.validEditableCellCount == 2)

        let validOnlyPatches = preview.patches(includeFlagged: false)
        #expect(validOnlyPatches.count == 2)
        #expect(validOnlyPatches[0].after == [MetadataSampleCellChange(sampleIndex: 1, value: "Mus musculus")])
        #expect(validOnlyPatches[1].after == [MetadataSampleCellChange(sampleIndex: 1, value: "25 C")])

        let allPatches = preview.patches(includeFlagged: true)
        #expect(allPatches.count == 2)
        #expect(allPatches[0].after.count == 2)
        #expect(allPatches[1].after.count == 2)
    }

    @Test
    func findReplaceUndoRedoAndKeyboardNavigationWorkCleanly() {
        let colA = MetadataEditableColumn(
            id: "col-a",
            name: "characteristics[tissue]",
            value: "liver control",
            modifiers: [MetadataEditableModifier(samples: "2", value: "brain control")],
            canEdit: true
        )
        let colB = MetadataEditableColumn(
            id: "col-b",
            name: "comment[note]",
            value: "control batch",
            canEdit: true
        )
        let locked = MetadataEditableColumn(
            id: "col-locked",
            name: "comment[staff]",
            value: "control secret",
            canEdit: false
        )
        let columns = [colA, colB, locked]

        let columnOnly = MetadataSpreadsheetEngine.previewFindReplace(
            columns: columns,
            sampleCount: 2,
            scope: .currentColumn,
            currentColumnKey: "col-a",
            findText: "control",
            replaceText: "treated",
            caseSensitive: false,
            wholeCell: false
        )
        #expect(columnOnly.matches.count == 2)
        #expect(columnOnly.affectedColumnCount == 1)

        let wholeTable = MetadataSpreadsheetEngine.previewFindReplace(
            columns: columns,
            sampleCount: 2,
            scope: .wholeTable,
            currentColumnKey: "col-a",
            findText: "control",
            replaceText: "treated",
            caseSensitive: false,
            wholeCell: false
        )
        #expect(wholeTable.matches.count == 4)
        #expect(wholeTable.affectedColumnCount == 2)
        #expect(wholeTable.skippedLockedCount == 2)

        var stack = MetadataEditorUndoStack(maxEntries: 2)
        let p1 = MetadataColumnPatch(
            columnKey: "col-a",
            before: [MetadataSampleCellChange(sampleIndex: 1, value: "a")],
            after: [MetadataSampleCellChange(sampleIndex: 1, value: "b")]
        )
        let p2 = MetadataColumnPatch(
            columnKey: "col-a",
            before: [MetadataSampleCellChange(sampleIndex: 1, value: "b")],
            after: [MetadataSampleCellChange(sampleIndex: 1, value: "c")]
        )
        let p3 = MetadataColumnPatch(
            columnKey: "col-a",
            before: [MetadataSampleCellChange(sampleIndex: 1, value: "c")],
            after: [MetadataSampleCellChange(sampleIndex: 1, value: "d")]
        )
        stack.record(MetadataEditTransaction(label: "Edit 1", patches: [p1]))
        stack.record(MetadataEditTransaction(label: "Edit 2", patches: [p2]))
        stack.record(MetadataEditTransaction(label: "Edit 3", patches: [p3]))
        #expect(stack.undoStack.count == 2)
        #expect(stack.undoLabel == "Edit 3")

        let undone = stack.popUndo()
        #expect(undone?.label == "Edit 3")
        #expect(stack.canRedo)
        let redone = stack.popRedo()
        #expect(redone?.label == "Edit 3")
        #expect(!stack.canRedo)

        let r0 = MetadataSpreadsheetEngine.moveSelection(current: nil, direction: .down, extendSelection: false, columnCount: 3, sampleCount: 4)
        #expect(r0 == MetadataCellRange(anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 2), focus: MetadataCellCoord(columnIndex: 0, sampleIndex: 2)))

        let extended = MetadataSpreadsheetEngine.moveSelection(current: r0, direction: .right, extendSelection: true, columnCount: 3, sampleCount: 4)
        #expect(extended?.anchor == MetadataCellCoord(columnIndex: 0, sampleIndex: 2))
        #expect(extended?.focus == MetadataCellCoord(columnIndex: 1, sampleIndex: 2))

        let tabbed = MetadataSpreadsheetEngine.moveSelection(
            current: MetadataCellRange(anchor: MetadataCellCoord(columnIndex: 2, sampleIndex: 1), focus: MetadataCellCoord(columnIndex: 2, sampleIndex: 1)),
            direction: .tabForward,
            extendSelection: false,
            columnCount: 3,
            sampleCount: 4
        )
        #expect(tabbed?.focus == MetadataCellCoord(columnIndex: 0, sampleIndex: 2))
    }

    @Test
    @MainActor
    func sessionRunsEndToEndAgainstLocalBackendWithoutServerIDs() async {
        let backend = InMemorySDRFSpreadsheetBackend(
            columns: [
                MetadataEditableColumn(
                    id: "local-source",
                    name: "source name",
                    value: "",
                    modifiers: [MetadataEditableModifier(samples: "1", value: "sample 1")],
                    canEdit: true
                ),
                MetadataEditableColumn(
                    id: "local-organism",
                    name: "characteristics[organism]",
                    value: "Homo sapiens",
                    canEdit: true
                )
            ],
            sampleCount: 3
        )
        let session = MetadataSpreadsheetSession()

        let fillSeriesOk = await session.fillSeries(
            range: MetadataCellRange(
                anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
                focus: MetadataCellCoord(columnIndex: 0, sampleIndex: 3)
            ),
            config: MetadataFillSeriesConfig(template: "sample {n}", startNumber: 1, step: 1, zeroPadWidth: 0),
            backend: backend
        )
        #expect(fillSeriesOk)
        #expect(backend.saveCallCount == 1)
        #expect(backend.loadColumns()[0].resolvedValues(sampleCount: 3) == [1: "sample 1", 2: "sample 2", 3: "sample 3"])
        #expect(session.canUndo)

        let pastePreview = MetadataSpreadsheetEngine.previewTSVPaste(
            rawTSV: "Mus musculus\nRattus norvegicus",
            columns: backend.loadColumns(),
            sampleCount: backend.sampleCount,
            startCoord: MetadataCellCoord(columnIndex: 1, sampleIndex: 1)
        )
        let pasteOk = await session.applyPatches(pastePreview.patches(includeFlagged: true), label: "Paste TSV", recordUndo: true, backend: backend)
        #expect(pasteOk)
        #expect(backend.saveCallCount == 2)
        #expect(backend.loadColumns()[1].resolvedValues(sampleCount: 3) == [1: "Mus musculus", 2: "Rattus norvegicus", 3: "Homo sapiens"])

        let undoOk = await session.undo(backend: backend)
        #expect(undoOk)
        #expect(backend.saveCallCount == 3)
        #expect(backend.loadColumns()[1].resolvedValues(sampleCount: 3) == [1: "Homo sapiens", 2: "Homo sapiens", 3: "Homo sapiens"])
        #expect(session.canRedo)

        let redoOk = await session.redo(backend: backend)
        #expect(redoOk)
        #expect(backend.saveCallCount == 4)
        #expect(backend.loadColumns()[1].resolvedValues(sampleCount: 3) == [1: "Mus musculus", 2: "Rattus norvegicus", 3: "Homo sapiens"])
    }

    @Test
    @MainActor
    func failedUndoStaysOnTheStackAndCanBeRetried() async {
        let backend = InMemorySDRFSpreadsheetBackend(
            columns: [MetadataEditableColumn(id: "organism", name: "characteristics[organism]", value: "Homo sapiens")],
            sampleCount: 2
        )
        let session = MetadataSpreadsheetSession()
        let cleared = await session.clearRange(
            range: MetadataCellRange(
                anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
                focus: MetadataCellCoord(columnIndex: 0, sampleIndex: 2)
            ),
            backend: backend
        )
        #expect(cleared)

        backend.failAll = true
        #expect(await session.undo(backend: backend) == false)
        #expect(session.canUndo)
        #expect(session.canRedo == false)

        backend.failAll = false
        #expect(await session.undo(backend: backend))
        #expect(session.canUndo == false)
        #expect(session.canRedo)
        #expect(backend.loadColumns()[0].resolvedValues(sampleCount: 2) == [1: "Homo sapiens", 2: "Homo sapiens"])
    }

    @Test
    @MainActor
    func undoLeavesCellsChangedSinceAsTheyAre() async {
        let backend = InMemorySDRFSpreadsheetBackend(
            columns: [MetadataEditableColumn(id: "organism", name: "characteristics[organism]", value: "Homo sapiens")],
            sampleCount: 3
        )
        let session = MetadataSpreadsheetSession()
        let cleared = await session.clearRange(
            range: MetadataCellRange(
                anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
                focus: MetadataCellCoord(columnIndex: 0, sampleIndex: 3)
            ),
            backend: backend
        )
        #expect(cleared)
        _ = await backend.applySampleChanges(
            toColumnKey: "organism", changes: [MetadataSampleCellChange(sampleIndex: 2, value: "Mus musculus")]
        )

        #expect(await session.undo(backend: backend))
        #expect(backend.loadColumns()[0].resolvedValues(sampleCount: 3) == [1: "Homo sapiens", 2: "Mus musculus", 3: "Homo sapiens"])
        #expect(session.statusMessage?.contains("1 cell(s) changed since") == true)
        #expect(session.canRedo)
    }

    @Test
    @MainActor
    func partlyFailedUndoKeepsTheFailedColumnForAnotherTry() async {
        let backend = InMemorySDRFSpreadsheetBackend(
            columns: [
                MetadataEditableColumn(id: "organism", name: "characteristics[organism]", value: "Homo sapiens"),
                MetadataEditableColumn(id: "tissue", name: "characteristics[organism part]", value: "liver"),
            ],
            sampleCount: 2
        )
        let session = MetadataSpreadsheetSession()
        let cleared = await session.clearRange(
            range: MetadataCellRange(
                anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
                focus: MetadataCellCoord(columnIndex: 1, sampleIndex: 2)
            ),
            backend: backend
        )
        #expect(cleared)

        backend.failingColumns = ["tissue"]
        #expect(await session.undo(backend: backend))
        #expect(backend.loadColumns()[0].resolvedValues(sampleCount: 2) == [1: "Homo sapiens", 2: "Homo sapiens"])
        #expect(backend.loadColumns()[1].resolvedValues(sampleCount: 2) == [1: "", 2: ""])
        #expect(session.canUndo)
        #expect(session.canRedo)

        backend.failingColumns = []
        #expect(await session.undo(backend: backend))
        #expect(backend.loadColumns()[1].resolvedValues(sampleCount: 2) == [1: "liver", 2: "liver"])
        #expect(session.canUndo == false)
    }

    @Test
    func selectionFollowsColumnsWhenTheVisibleListChanges() {
        let range = MetadataCellRange(
            anchor: MetadataCellCoord(columnIndex: 1, sampleIndex: 2),
            focus: MetadataCellCoord(columnIndex: 2, sampleIndex: 5)
        )
        let moved = MetadataSpreadsheetEngine.remapRange(range, from: ["a", "b", "c", "d"], to: ["b", "c", "d"])
        #expect(moved == MetadataCellRange(
            anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 2),
            focus: MetadataCellCoord(columnIndex: 1, sampleIndex: 5)
        ))
        #expect(MetadataSpreadsheetEngine.remapRange(range, from: ["a", "b", "c", "d"], to: ["a", "c", "d"]) == nil)
        #expect(MetadataSpreadsheetEngine.remapRange(range, from: ["a", "b", "c", "d"], to: ["a", "b", "x", "c", "d"]) == nil)
        #expect(MetadataSpreadsheetEngine.remapRange(range, from: ["a", "b", "c"], to: ["a", "b", "c"]) == range)
    }

    @Test
    @MainActor
    func largeTableHEp3ScaleHandles48SamplesBy40ColumnsQuickly() async {
        let sampleCount = 48
        let columnCount = 40
        let columns: [MetadataEditableColumn] = (0..<columnCount).map { colIdx in
            MetadataEditableColumn(
                id: "hep3-col-\(colIdx)",
                name: colIdx == 0 ? "source name" : "characteristics[field_\(colIdx)]",
                value: colIdx % 3 == 0 ? "" : "baseline_\(colIdx)",
                modifiers: colIdx == 0 ? [MetadataEditableModifier(samples: "1", value: "HEp3_01")] : [],
                mandatory: colIdx < 5,
                canEdit: colIdx < 35
            )
        }
        let backend = InMemorySDRFSpreadsheetBackend(columns: columns, sampleCount: sampleCount)
        let session = MetadataSpreadsheetSession()

        let start = Date()
        let seriesOk = await session.fillSeries(
            range: MetadataCellRange(
                anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
                focus: MetadataCellCoord(columnIndex: 0, sampleIndex: sampleCount)
            ),
            config: MetadataFillSeriesConfig(template: "HEp3_{n}", startNumber: 1, step: 1, zeroPadWidth: 2),
            backend: backend
        )
        #expect(seriesOk)
        #expect(backend.loadColumns()[0].resolvedValues(sampleCount: sampleCount)[48] == "HEp3_48")

        let exported = session.exportTSV(range: nil, backend: backend)
        #expect(exported?.cellCount == sampleCount * columnCount)
        #expect(exported?.tsv.split(separator: "\n").count == sampleCount)

        let findPreview = MetadataSpreadsheetEngine.previewFindReplace(
            columns: backend.loadColumns(),
            sampleCount: sampleCount,
            scope: .wholeTable,
            currentColumnKey: nil,
            findText: "baseline_",
            replaceText: "updated_",
            caseSensitive: false,
            wholeCell: false
        )
        #expect(findPreview.matches.count > 0)
        #expect(findPreview.skippedLockedCount > 0)

        let replaceOk = await session.applyPatches(findPreview.patches(), label: "Replace All", recordUndo: true, backend: backend)
        #expect(replaceOk)
        #expect(await session.undo(backend: backend))
        #expect(Date().timeIntervalSince(start) < 2.0)
    }
}
