import Foundation
import Observation
import SwiftUI

struct MetadataSpreadsheetCommandActions {
    let canEdit: Bool
    let canUndo: Bool
    let canRedo: Bool
    let undoLabel: String?
    let redoLabel: String?
    let hasSelection: Bool
    let undo: @MainActor () -> Void
    let redo: @MainActor () -> Void
    let copyTSV: @MainActor () -> Void
    let pasteTSV: @MainActor () -> Void
    let fillDown: @MainActor () -> Void
    let clearRange: @MainActor () -> Void
    let selectAll: @MainActor () -> Void
    let openFindReplace: @MainActor () -> Void
}

private struct MetadataSpreadsheetCommandActionsKey: FocusedValueKey {
    typealias Value = MetadataSpreadsheetCommandActions
}

extension FocusedValues {
    var metadataSpreadsheetActions: MetadataSpreadsheetCommandActions? {
        get { self[MetadataSpreadsheetCommandActionsKey.self] }
        set { self[MetadataSpreadsheetCommandActionsKey.self] = newValue }
    }
}

struct MetadataEditableModifier: Codable, Equatable, Hashable, Sendable {
    let samples: String
    let value: String
}

struct MetadataEditableColumn: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let displayName: String?
    let type: String
    let value: String?
    let notApplicable: Bool
    let notAvailable: Bool
    let modifiers: [MetadataEditableModifier]
    let mandatory: Bool
    let canEdit: Bool
    let rules: MetadataEditorColumnRules

    var title: String {
        displayName ?? name
    }

    init(
        id: String,
        name: String,
        displayName: String? = nil,
        type: String = "characteristics",
        value: String? = nil,
        notApplicable: Bool = false,
        notAvailable: Bool = false,
        modifiers: [MetadataEditableModifier] = [],
        mandatory: Bool = false,
        canEdit: Bool = true,
        rules: MetadataEditorColumnRules = MetadataEditorColumnRules()
    ) {
        self.id = id
        self.name = name
        self.displayName = displayName
        self.type = type
        self.value = value
        self.notApplicable = notApplicable
        self.notAvailable = notAvailable
        self.modifiers = modifiers
        self.mandatory = mandatory
        self.canEdit = canEdit
        self.rules = rules
    }

    func resolvedValues(sampleCount: Int) -> [Int: String] {
        guard sampleCount > 0 else { return [:] }
        let defaultValue: String
        if let raw = value, !raw.isEmpty {
            defaultValue = raw
        } else if notApplicable {
            defaultValue = "not applicable"
        } else if notAvailable {
            defaultValue = "not available"
        } else {
            defaultValue = ""
        }
        var overrides: [Int: String] = [:]
        for modifier in modifiers {
            for index in MetadataSpreadsheetEngine.parseSampleRangeText(modifier.samples) where overrides[index] == nil {
                overrides[index] = modifier.value
            }
        }
        var result: [Int: String] = [:]
        result.reserveCapacity(sampleCount)
        for sampleIndex in 1...sampleCount {
            result[sampleIndex] = overrides[sampleIndex] ?? defaultValue
        }
        return result
    }
}

struct MetadataCellCoord: Equatable, Hashable, Sendable {
    let columnIndex: Int
    let sampleIndex: Int
}

struct MetadataCellRange: Equatable, Hashable, Sendable {
    let anchor: MetadataCellCoord
    let focus: MetadataCellCoord

    var columnRange: ClosedRange<Int> {
        min(anchor.columnIndex, focus.columnIndex)...max(anchor.columnIndex, focus.columnIndex)
    }

    var sampleRange: ClosedRange<Int> {
        min(anchor.sampleIndex, focus.sampleIndex)...max(anchor.sampleIndex, focus.sampleIndex)
    }

    var isSingleCell: Bool {
        anchor == focus
    }

    var cellCount: Int {
        columnRange.count * sampleRange.count
    }

    func contains(columnIndex: Int, sampleIndex: Int) -> Bool {
        columnRange.contains(columnIndex) && sampleRange.contains(sampleIndex)
    }

    func extended(to nextFocus: MetadataCellCoord) -> MetadataCellRange {
        MetadataCellRange(anchor: anchor, focus: nextFocus)
    }
}

struct MetadataSampleCellChange: Equatable, Sendable {
    let sampleIndex: Int
    let value: String
}

struct MetadataColumnPatch: Equatable, Sendable {
    let columnKey: String
    let before: [MetadataSampleCellChange]
    let after: [MetadataSampleCellChange]

    var hasChanges: Bool {
        before != after
    }
}

struct MetadataEditTransaction: Equatable, Sendable {
    let label: String
    let patches: [MetadataColumnPatch]
}

enum MetadataColumnApplyOutcome: Equatable, Sendable {
    case applied(queuedOffline: Bool)
    case failed(message: String)
}

@MainActor
protocol MetadataSpreadsheetEditBackend: AnyObject {
    func loadColumns() -> [MetadataEditableColumn]
    var sampleCount: Int { get }
    func applySampleChanges(
        toColumnKey columnKey: String,
        changes: [MetadataSampleCellChange]
    ) async -> MetadataColumnApplyOutcome
    func save() async -> String?
}

@MainActor
@Observable
final class MetadataSpreadsheetSession {
    private(set) var undoStack = MetadataEditorUndoStack()
    private(set) var isApplying = false
    var statusMessage: String?
    var errorMessage: String?

    var canUndo: Bool { undoStack.canUndo }
    var canRedo: Bool { undoStack.canRedo }
    var undoLabel: String? { undoStack.undoLabel }
    var redoLabel: String? { undoStack.redoLabel }

    func recordExternalEdit(label: String, patches: [MetadataColumnPatch]) {
        undoStack.record(MetadataEditTransaction(label: label, patches: patches))
    }

    func exportTSV(range: MetadataCellRange?, backend: any MetadataSpreadsheetEditBackend) -> (tsv: String, cellCount: Int)? {
        let cols = backend.loadColumns()
        let count = backend.sampleCount
        guard !cols.isEmpty, count > 0 else { return nil }
        let targetRange = range ?? MetadataCellRange(
            anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
            focus: MetadataCellCoord(columnIndex: cols.count - 1, sampleIndex: count)
        )
        let tsv = MetadataSpreadsheetEngine.exportTSV(columns: cols, sampleCount: count, range: targetRange)
        statusMessage = "Copied \(targetRange.cellCount) cell(s) as TSV"
        return (tsv, targetRange.cellCount)
    }

    @discardableResult
    func fillDown(range: MetadataCellRange, backend: any MetadataSpreadsheetEditBackend) async -> Bool {
        let patches = MetadataSpreadsheetEngine.computeFillDown(
            columns: backend.loadColumns(),
            sampleCount: backend.sampleCount,
            range: range
        )
        guard !patches.isEmpty else {
            statusMessage = range.sampleRange.lowerBound == range.sampleRange.upperBound && range.sampleRange.lowerBound <= 1
                ? "Nothing above to fill down"
                : "Nothing to fill down"
            return false
        }
        return await applyPatches(patches, label: "Fill Down", recordUndo: true, backend: backend)
    }

    @discardableResult
    func fillSeries(
        range: MetadataCellRange,
        config: MetadataFillSeriesConfig,
        backend: any MetadataSpreadsheetEditBackend
    ) async -> Bool {
        let patches = MetadataSpreadsheetEngine.computeFillSeries(
            columns: backend.loadColumns(),
            sampleCount: backend.sampleCount,
            range: range,
            config: config
        )
        guard !patches.isEmpty else {
            statusMessage = "No cells changed"
            return false
        }
        return await applyPatches(patches, label: "Fill Series", recordUndo: true, backend: backend)
    }

    @discardableResult
    func clearRange(range: MetadataCellRange, backend: any MetadataSpreadsheetEditBackend) async -> Bool {
        let patches = MetadataSpreadsheetEngine.computeClearRange(
            columns: backend.loadColumns(),
            sampleCount: backend.sampleCount,
            range: range
        )
        guard !patches.isEmpty else {
            statusMessage = "Selected cells already empty"
            return false
        }
        return await applyPatches(patches, label: "Clear Range", recordUndo: true, backend: backend)
    }

    @discardableResult
    func undo(backend: any MetadataSpreadsheetEditBackend) async -> Bool {
        guard let tx = undoStack.peekUndo() else { return false }
        let result = await replay(tx, label: "Undo \(tx.label)", reversing: true, backend: backend)
        guard !result.done.isEmpty else { return false }
        undoStack.finishUndo(
            done: MetadataEditTransaction(label: tx.label, patches: result.done),
            remaining: MetadataEditTransaction(label: tx.label, patches: result.remaining)
        )
        return true
    }

    @discardableResult
    func redo(backend: any MetadataSpreadsheetEditBackend) async -> Bool {
        guard let tx = undoStack.peekRedo() else { return false }
        let result = await replay(tx, label: "Redo \(tx.label)", reversing: false, backend: backend)
        guard !result.done.isEmpty else { return false }
        undoStack.finishRedo(
            done: MetadataEditTransaction(label: tx.label, patches: result.done),
            remaining: MetadataEditTransaction(label: tx.label, patches: result.remaining)
        )
        return true
    }

    private func replay(
        _ tx: MetadataEditTransaction,
        label: String,
        reversing: Bool,
        backend: any MetadataSpreadsheetEditBackend
    ) async -> (done: [MetadataColumnPatch], remaining: [MetadataColumnPatch]) {
        let columns = Dictionary(backend.loadColumns().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let sampleCount = backend.sampleCount
        var done: [MetadataColumnPatch] = []
        var remaining: [MetadataColumnPatch] = []
        var toSend: [MetadataColumnPatch] = []
        var originals: [String: MetadataColumnPatch] = [:]
        var skippedCells = 0
        statusMessage = nil

        for patch in tx.patches {
            let expected = reversing ? patch.after : patch.before
            let target = reversing ? patch.before : patch.after
            let current = columns[patch.columnKey]?.resolvedValues(sampleCount: sampleCount) ?? [:]
            let unchanged = Set(expected.filter { (current[$0.sampleIndex] ?? "") == $0.value }.map(\.sampleIndex))
            skippedCells += expected.count - unchanged.count
            let sendBefore = expected.filter { unchanged.contains($0.sampleIndex) }
            let sendAfter = target.filter { unchanged.contains($0.sampleIndex) }
            if sendAfter.isEmpty {
                done.append(patch)
                continue
            }
            originals[patch.columnKey] = patch
            toSend.append(MetadataColumnPatch(columnKey: patch.columnKey, before: sendBefore, after: sendAfter))
        }

        let applied = await send(toSend, label: label, backend: backend)
        for sent in toSend {
            guard let original = originals[sent.columnKey] else { continue }
            if applied.contains(sent.columnKey) {
                done.append(original)
            } else {
                remaining.append(original)
            }
        }

        if skippedCells > 0 {
            let skipped = "\(skippedCells) cell(s) changed since and left as they are"
            statusMessage = statusMessage.map { "\($0). \(skipped)" } ?? "\(label): \(skipped)"
        }
        return (done, remaining)
    }

    @discardableResult
    func applyPatches(
        _ patches: [MetadataColumnPatch],
        label: String,
        recordUndo: Bool,
        backend: any MetadataSpreadsheetEditBackend
    ) async -> Bool {
        let nonEmpty = patches.filter(\.hasChanges)
        guard !nonEmpty.isEmpty else { return false }
        let applied = await send(nonEmpty, label: label, backend: backend)
        let appliedPatches = nonEmpty.filter { applied.contains($0.columnKey) }
        if recordUndo, !appliedPatches.isEmpty {
            undoStack.record(MetadataEditTransaction(label: label, patches: appliedPatches))
        }
        return !appliedPatches.isEmpty
    }

    private func send(
        _ patches: [MetadataColumnPatch],
        label: String,
        backend: any MetadataSpreadsheetEditBackend
    ) async -> Set<String> {
        guard !patches.isEmpty else { return [] }
        isApplying = true
        defer { isApplying = false }

        var applied: Set<String> = []
        var totalChangedCells = 0
        var queuedOffline = false

        for patch in patches {
            let outcome = await backend.applySampleChanges(toColumnKey: patch.columnKey, changes: patch.after)
            switch outcome {
            case .applied(let offline):
                applied.insert(patch.columnKey)
                totalChangedCells += patch.after.count
                if offline { queuedOffline = true }
            case .failed(let message):
                errorMessage = message
            }
        }

        if !applied.isEmpty {
            if let saveError = await backend.save() {
                errorMessage = saveError
            }
            statusMessage = queuedOffline
                ? "\(label): \(totalChangedCells) cell(s) queued for sync"
                : "\(label): \(totalChangedCells) cell(s) updated"
        }

        return applied
    }
}

struct MetadataEditorUndoStack: Equatable, Sendable {
    private(set) var undoStack: [MetadataEditTransaction] = []
    private(set) var redoStack: [MetadataEditTransaction] = []
    let maxEntries: Int

    init(maxEntries: Int = 50) {
        self.maxEntries = maxEntries
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var undoLabel: String? { undoStack.last?.label }
    var redoLabel: String? { redoStack.last?.label }

    mutating func record(_ transaction: MetadataEditTransaction) {
        let nonEmpty = transaction.patches.filter(\.hasChanges)
        guard !nonEmpty.isEmpty else { return }
        undoStack.append(MetadataEditTransaction(label: transaction.label, patches: nonEmpty))
        if undoStack.count > maxEntries {
            undoStack.removeFirst(undoStack.count - maxEntries)
        }
        redoStack.removeAll()
    }

    func peekUndo() -> MetadataEditTransaction? {
        undoStack.last
    }

    func peekRedo() -> MetadataEditTransaction? {
        redoStack.last
    }

    mutating func popUndo() -> MetadataEditTransaction? {
        guard let last = undoStack.popLast() else { return nil }
        redoStack.append(last)
        return last
    }

    mutating func popRedo() -> MetadataEditTransaction? {
        guard let last = redoStack.popLast() else { return nil }
        undoStack.append(last)
        return last
    }

    mutating func finishUndo(done: MetadataEditTransaction, remaining: MetadataEditTransaction) {
        guard !undoStack.isEmpty else { return }
        undoStack.removeLast()
        if !remaining.patches.isEmpty {
            undoStack.append(remaining)
        }
        redoStack.append(done)
    }

    mutating func finishRedo(done: MetadataEditTransaction, remaining: MetadataEditTransaction) {
        guard !redoStack.isEmpty else { return }
        redoStack.removeLast()
        if !remaining.patches.isEmpty {
            redoStack.append(remaining)
        }
        undoStack.append(done)
    }
}

struct MetadataFillSeriesConfig: Equatable, Sendable {
    var template: String
    var startNumber: Int
    var step: Int
    var zeroPadWidth: Int

    init(template: String = "sample {n}", startNumber: Int = 1, step: Int = 1, zeroPadWidth: Int = 0) {
        self.template = template
        self.startNumber = startNumber
        self.step = step
        self.zeroPadWidth = zeroPadWidth
    }

    func value(atOffset offset: Int) -> String {
        let number = startNumber + offset * step
        let formatted: String
        if zeroPadWidth > 1 {
            formatted = String(format: "%0*d", zeroPadWidth, number)
        } else {
            formatted = "\(number)"
        }
        if template.contains("{n}") {
            return template.replacingOccurrences(of: "{n}", with: formatted)
        }
        if template.isEmpty {
            return formatted
        }
        return "\(template)\(formatted)"
    }

    static func inferred(from seedValue: String) -> MetadataFillSeriesConfig {
        let trimmed = seedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return MetadataFillSeriesConfig()
        }
        var digitStart = trimmed.endIndex
        while digitStart > trimmed.startIndex {
            let prev = trimmed.index(before: digitStart)
            if trimmed[prev].isNumber {
                digitStart = prev
            } else {
                break
            }
        }
        if digitStart < trimmed.endIndex {
            let prefix = String(trimmed[..<digitStart])
            let digits = String(trimmed[digitStart...])
            let start = Int(digits) ?? 1
            let pad = digits.hasPrefix("0") && digits.count > 1 ? digits.count : 0
            return MetadataFillSeriesConfig(template: "\(prefix){n}", startNumber: start, step: 1, zeroPadWidth: pad)
        }
        return MetadataFillSeriesConfig(template: "\(trimmed) {n}", startNumber: 1, step: 1, zeroPadWidth: 0)
    }
}

struct TSVPastePreviewCell: Identifiable, Equatable, Sendable {
    let id: String
    let columnKey: String
    let columnName: String
    let sampleIndex: Int
    let oldValue: String
    let newValue: String
    let isLocked: Bool
    let validationError: String?

    var isFlagged: Bool {
        !isLocked && validationError != nil
    }
}

struct TSVPastePreview: Equatable, Sendable {
    let cells: [TSVPastePreviewCell]
    let truncatedRowCount: Int
    let truncatedColumnCount: Int

    var editableCellCount: Int {
        cells.filter { !$0.isLocked }.count
    }

    var flaggedCellCount: Int {
        cells.filter(\.isFlagged).count
    }

    var validEditableCellCount: Int {
        cells.filter { !$0.isLocked && $0.validationError == nil }.count
    }

    var skippedLockedCount: Int {
        cells.filter(\.isLocked).count
    }

    func patches(includeFlagged: Bool) -> [MetadataColumnPatch] {
        var order: [String] = []
        var beforeByColumn: [String: [MetadataSampleCellChange]] = [:]
        var afterByColumn: [String: [MetadataSampleCellChange]] = [:]

        for cell in cells {
            if cell.isLocked { continue }
            if !includeFlagged && cell.validationError != nil { continue }
            if beforeByColumn[cell.columnKey] == nil {
                order.append(cell.columnKey)
                beforeByColumn[cell.columnKey] = []
                afterByColumn[cell.columnKey] = []
            }
            beforeByColumn[cell.columnKey]?.append(MetadataSampleCellChange(sampleIndex: cell.sampleIndex, value: cell.oldValue))
            afterByColumn[cell.columnKey]?.append(MetadataSampleCellChange(sampleIndex: cell.sampleIndex, value: cell.newValue))
        }

        return order.compactMap { colKey in
            let before = beforeByColumn[colKey] ?? []
            let after = afterByColumn[colKey] ?? []
            let patch = MetadataColumnPatch(columnKey: colKey, before: before, after: after)
            return patch.hasChanges ? patch : nil
        }
    }
}

enum MetadataFindReplaceScope: String, CaseIterable, Identifiable, Sendable {
    case currentColumn = "Current Column"
    case wholeTable = "Whole Table"

    var id: String { rawValue }
}

struct MetadataFindReplaceMatch: Identifiable, Equatable, Sendable {
    let id: String
    let columnKey: String
    let columnName: String
    let sampleIndex: Int
    let oldValue: String
    let newValue: String
}

struct MetadataFindReplacePreview: Equatable, Sendable {
    let matches: [MetadataFindReplaceMatch]
    let skippedLockedCount: Int

    var affectedColumnCount: Int {
        Set(matches.map(\.columnKey)).count
    }

    func patches() -> [MetadataColumnPatch] {
        var order: [String] = []
        var beforeByColumn: [String: [MetadataSampleCellChange]] = [:]
        var afterByColumn: [String: [MetadataSampleCellChange]] = [:]

        for match in matches {
            if beforeByColumn[match.columnKey] == nil {
                order.append(match.columnKey)
                beforeByColumn[match.columnKey] = []
                afterByColumn[match.columnKey] = []
            }
            beforeByColumn[match.columnKey]?.append(MetadataSampleCellChange(sampleIndex: match.sampleIndex, value: match.oldValue))
            afterByColumn[match.columnKey]?.append(MetadataSampleCellChange(sampleIndex: match.sampleIndex, value: match.newValue))
        }

        return order.compactMap { colKey in
            let before = beforeByColumn[colKey] ?? []
            let after = afterByColumn[colKey] ?? []
            let patch = MetadataColumnPatch(columnKey: colKey, before: before, after: after)
            return patch.hasChanges ? patch : nil
        }
    }
}

enum MetadataKeyboardDirection: Equatable, Sendable {
    case up
    case down
    case left
    case right
    case tabForward
    case tabBackward
}

enum MetadataSpreadsheetEngine {
    static func parseSampleRangeText(_ raw: String) -> [Int] {
        var indices: [Int] = []
        var seen = Set<Int>()
        for part in raw.split(separator: ",") {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if let dashIdx = trimmed.firstIndex(of: "-") {
                let lhs = trimmed[..<dashIdx].trimmingCharacters(in: .whitespaces)
                let rhs = trimmed[trimmed.index(after: dashIdx)...].trimmingCharacters(in: .whitespaces)
                if let start = Int(lhs), let end = Int(rhs), start <= end {
                    for idx in start...end where seen.insert(idx).inserted {
                        indices.append(idx)
                    }
                }
            } else if let idx = Int(trimmed), seen.insert(idx).inserted {
                indices.append(idx)
            }
        }
        return indices
    }

    static func remapRange<ID: Hashable>(_ range: MetadataCellRange?, from oldIDs: [ID], to newIDs: [ID]) -> MetadataCellRange? {
        guard let range, oldIDs != newIDs else { return range }
        func remap(_ coord: MetadataCellCoord) -> MetadataCellCoord? {
            guard oldIDs.indices.contains(coord.columnIndex),
                  let newIndex = newIDs.firstIndex(of: oldIDs[coord.columnIndex]) else { return nil }
            return MetadataCellCoord(columnIndex: newIndex, sampleIndex: coord.sampleIndex)
        }
        guard let anchor = remap(range.anchor), let focus = remap(range.focus) else { return nil }
        let oldSpan = range.columnRange.count
        let newRange = MetadataCellRange(anchor: anchor, focus: focus)
        return newRange.columnRange.count == oldSpan ? newRange : nil
    }

    static func compactSampleRangeText(_ indices: [Int]) -> String {
        let sorted = Array(Set(indices)).sorted()
        guard !sorted.isEmpty else { return "" }
        var segments: [String] = []
        var start = sorted[0]
        var prev = sorted[0]
        for current in sorted.dropFirst() {
            if current == prev + 1 {
                prev = current
            } else {
                segments.append(start == prev ? "\(start)" : "\(start)-\(prev)")
                start = current
                prev = current
            }
        }
        segments.append(start == prev ? "\(start)" : "\(start)-\(prev)")
        return segments.joined(separator: ",")
    }

    static func applyChangesToModifiers(
        existing: [MetadataEditableModifier],
        changes: [MetadataSampleCellChange]
    ) -> [MetadataEditableModifier] {
        let targetSet = Set(changes.map(\.sampleIndex))
        var byValue: [String: [Int]] = [:]
        var orderedValues: [String] = []

        for modifier in existing {
            let remaining = parseSampleRangeText(modifier.samples).filter { !targetSet.contains($0) }
            if !remaining.isEmpty {
                if byValue[modifier.value] == nil {
                    orderedValues.append(modifier.value)
                    byValue[modifier.value] = []
                }
                byValue[modifier.value]?.append(contentsOf: remaining)
            }
        }

        for change in changes {
            if byValue[change.value] == nil {
                orderedValues.append(change.value)
                byValue[change.value] = []
            }
            byValue[change.value]?.append(change.sampleIndex)
        }

        return orderedValues.compactMap { val in
            guard let indices = byValue[val], !indices.isEmpty else { return nil }
            return MetadataEditableModifier(samples: compactSampleRangeText(indices), value: val)
        }
    }

    static func moveSelection(
        current: MetadataCellRange?,
        direction: MetadataKeyboardDirection,
        extendSelection: BooleanLiteralType,
        columnCount: Int,
        sampleCount: Int
    ) -> MetadataCellRange? {
        guard columnCount > 0, sampleCount > 0 else { return nil }
        let start = current ?? MetadataCellRange(
            anchor: MetadataCellCoord(columnIndex: 0, sampleIndex: 1),
            focus: MetadataCellCoord(columnIndex: 0, sampleIndex: 1)
        )
        let f = start.focus
        let next: MetadataCellCoord
        switch direction {
        case .up:
            next = MetadataCellCoord(columnIndex: f.columnIndex, sampleIndex: max(1, f.sampleIndex - 1))
        case .down:
            next = MetadataCellCoord(columnIndex: f.columnIndex, sampleIndex: min(sampleCount, f.sampleIndex + 1))
        case .left:
            next = MetadataCellCoord(columnIndex: max(0, f.columnIndex - 1), sampleIndex: f.sampleIndex)
        case .right:
            next = MetadataCellCoord(columnIndex: min(columnCount - 1, f.columnIndex + 1), sampleIndex: f.sampleIndex)
        case .tabForward:
            if f.columnIndex + 1 < columnCount {
                next = MetadataCellCoord(columnIndex: f.columnIndex + 1, sampleIndex: f.sampleIndex)
            } else if f.sampleIndex + 1 <= sampleCount {
                next = MetadataCellCoord(columnIndex: 0, sampleIndex: f.sampleIndex + 1)
            } else {
                next = f
            }
        case .tabBackward:
            if f.columnIndex > 0 {
                next = MetadataCellCoord(columnIndex: f.columnIndex - 1, sampleIndex: f.sampleIndex)
            } else if f.sampleIndex > 1 {
                next = MetadataCellCoord(columnIndex: columnCount - 1, sampleIndex: f.sampleIndex - 1)
            } else {
                next = f
            }
        }
        if extendSelection && direction != .tabForward && direction != .tabBackward {
            return MetadataCellRange(anchor: start.anchor, focus: next)
        }
        return MetadataCellRange(anchor: next, focus: next)
    }

    static func computeFillDown(
        columns: [MetadataEditableColumn],
        sampleCount: Int,
        range: MetadataCellRange
    ) -> [MetadataColumnPatch] {
        guard sampleCount > 0 else { return [] }
        let startSample = max(1, min(range.sampleRange.lowerBound, sampleCount))
        let endSample = max(startSample, min(range.sampleRange.upperBound, sampleCount))
        let isSingleRow = startSample == endSample
        if isSingleRow && startSample <= 1 {
            return []
        }

        var patches: [MetadataColumnPatch] = []
        for colIdx in range.columnRange {
            guard columns.indices.contains(colIdx) else { continue }
            let column = columns[colIdx]
            guard column.canEdit else { continue }
            let resolved = column.resolvedValues(sampleCount: sampleCount)
            var before: [MetadataSampleCellChange] = []
            var after: [MetadataSampleCellChange] = []
            if isSingleRow {
                let sourceVal = resolved[startSample - 1] ?? ""
                let oldVal = resolved[startSample] ?? ""
                if oldVal != sourceVal {
                    before.append(MetadataSampleCellChange(sampleIndex: startSample, value: oldVal))
                    after.append(MetadataSampleCellChange(sampleIndex: startSample, value: sourceVal))
                }
            } else {
                let seed = resolved[startSample] ?? ""
                for sampleIdx in (startSample + 1)...endSample {
                    let oldVal = resolved[sampleIdx] ?? ""
                    if oldVal != seed {
                        before.append(MetadataSampleCellChange(sampleIndex: sampleIdx, value: oldVal))
                        after.append(MetadataSampleCellChange(sampleIndex: sampleIdx, value: seed))
                    }
                }
            }
            if !after.isEmpty {
                patches.append(MetadataColumnPatch(columnKey: column.id, before: before, after: after))
            }
        }
        return patches
    }

    static func computeFillSeries(
        columns: [MetadataEditableColumn],
        sampleCount: Int,
        range: MetadataCellRange,
        config: MetadataFillSeriesConfig
    ) -> [MetadataColumnPatch] {
        guard sampleCount > 0 else { return [] }
        let startSample = max(1, min(range.sampleRange.lowerBound, sampleCount))
        let endSample = range.sampleRange.lowerBound == range.sampleRange.upperBound
            ? sampleCount
            : max(startSample, min(range.sampleRange.upperBound, sampleCount))

        var patches: [MetadataColumnPatch] = []
        for colIdx in range.columnRange {
            guard columns.indices.contains(colIdx) else { continue }
            let column = columns[colIdx]
            guard column.canEdit else { continue }
            let resolved = column.resolvedValues(sampleCount: sampleCount)
            var before: [MetadataSampleCellChange] = []
            var after: [MetadataSampleCellChange] = []
            var offset = 0
            for sampleIdx in startSample...endSample {
                let newVal = config.value(atOffset: offset)
                offset += 1
                let oldVal = resolved[sampleIdx] ?? ""
                if oldVal != newVal {
                    before.append(MetadataSampleCellChange(sampleIndex: sampleIdx, value: oldVal))
                    after.append(MetadataSampleCellChange(sampleIndex: sampleIdx, value: newVal))
                }
            }
            if !after.isEmpty {
                patches.append(MetadataColumnPatch(columnKey: column.id, before: before, after: after))
            }
        }
        return patches
    }

    static func computeClearRange(
        columns: [MetadataEditableColumn],
        sampleCount: Int,
        range: MetadataCellRange
    ) -> [MetadataColumnPatch] {
        guard sampleCount > 0 else { return [] }
        let startSample = max(1, min(range.sampleRange.lowerBound, sampleCount))
        let endSample = max(startSample, min(range.sampleRange.upperBound, sampleCount))

        var patches: [MetadataColumnPatch] = []
        for colIdx in range.columnRange {
            guard columns.indices.contains(colIdx) else { continue }
            let column = columns[colIdx]
            guard column.canEdit else { continue }
            let resolved = column.resolvedValues(sampleCount: sampleCount)
            var before: [MetadataSampleCellChange] = []
            var after: [MetadataSampleCellChange] = []
            for sampleIdx in startSample...endSample {
                let oldVal = resolved[sampleIdx] ?? ""
                if !oldVal.isEmpty {
                    before.append(MetadataSampleCellChange(sampleIndex: sampleIdx, value: oldVal))
                    after.append(MetadataSampleCellChange(sampleIndex: sampleIdx, value: ""))
                }
            }
            if !after.isEmpty {
                patches.append(MetadataColumnPatch(columnKey: column.id, before: before, after: after))
            }
        }
        return patches
    }

    static func exportTSV(
        columns: [MetadataEditableColumn],
        sampleCount: Int,
        range: MetadataCellRange
    ) -> String {
        guard sampleCount > 0, !columns.isEmpty else { return "" }
        let colIndices = range.columnRange.filter { columns.indices.contains($0) }
        guard !colIndices.isEmpty else { return "" }
        let startSample = max(1, min(range.sampleRange.lowerBound, sampleCount))
        let endSample = max(startSample, min(range.sampleRange.upperBound, sampleCount))

        let resolvedByCol = Dictionary(
            uniqueKeysWithValues: colIndices.map { idx in
                (idx, columns[idx].resolvedValues(sampleCount: sampleCount))
            }
        )

        var lines: [String] = []
        for sampleIdx in startSample...endSample {
            let fields = colIndices.map { colIdx -> String in
                let raw = resolvedByCol[colIdx]?[sampleIdx] ?? ""
                return escapeTSVField(raw)
            }
            lines.append(fields.joined(separator: "\t"))
        }
        return lines.joined(separator: "\n")
    }

    static func parseTSV(_ raw: String) -> [[String]] {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if normalized.isEmpty { return [] }
        var rows: [[String]] = []
        var currentRow: [String] = []
        var field = ""
        var inQuotes = false
        let chars = Array(normalized)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(ch)
                }
            } else {
                if ch == "\"" && field.isEmpty {
                    inQuotes = true
                } else if ch == "\t" {
                    currentRow.append(field)
                    field = ""
                } else if ch == "\n" {
                    currentRow.append(field)
                    rows.append(currentRow)
                    currentRow = []
                    field = ""
                } else {
                    field.append(ch)
                }
            }
            i += 1
        }
        if !field.isEmpty || !currentRow.isEmpty {
            currentRow.append(field)
            rows.append(currentRow)
        }
        return rows
    }

    static func previewTSVPaste(
        rawTSV: String,
        columns: [MetadataEditableColumn],
        sampleCount: Int,
        startCoord: MetadataCellCoord,
        ontologyLookup: ((String, [String]) -> Bool)? = nil
    ) -> TSVPastePreview {
        let matrix = parseTSV(rawTSV)
        guard !matrix.isEmpty, sampleCount > 0, !columns.isEmpty else {
            return TSVPastePreview(cells: [], truncatedRowCount: 0, truncatedColumnCount: 0)
        }

        let maxCols = matrix.map(\.count).max() ?? 0
        let truncatedRows = max(0, (startCoord.sampleIndex + matrix.count - 1) - sampleCount)
        let truncatedCols = max(0, (startCoord.columnIndex + maxCols) - columns.count)

        let resolvedCache = Dictionary(
            uniqueKeysWithValues: columns.map { ($0.id, $0.resolvedValues(sampleCount: sampleCount)) }
        )

        var cells: [TSVPastePreviewCell] = []
        for (rowOffset, row) in matrix.enumerated() {
            let targetSample = startCoord.sampleIndex + rowOffset
            guard targetSample >= 1 && targetSample <= sampleCount else { continue }
            for (colOffset, newValue) in row.enumerated() {
                let targetColIdx = startCoord.columnIndex + colOffset
                guard columns.indices.contains(targetColIdx) else { continue }
                let column = columns[targetColIdx]
                let oldValue = resolvedCache[column.id]?[targetSample] ?? ""
                let validationError = column.canEdit
                    ? MetadataEditorEngine.validateValue(newValue, rules: column.rules, ontologyLookup: ontologyLookup)
                    : nil
                cells.append(TSVPastePreviewCell(
                    id: "\(column.id)_\(targetSample)",
                    columnKey: column.id,
                    columnName: column.title,
                    sampleIndex: targetSample,
                    oldValue: oldValue,
                    newValue: newValue,
                    isLocked: !column.canEdit,
                    validationError: validationError
                ))
            }
        }

        return TSVPastePreview(
            cells: cells,
            truncatedRowCount: truncatedRows,
            truncatedColumnCount: truncatedCols
        )
    }

    static func previewFindReplace(
        columns: [MetadataEditableColumn],
        sampleCount: Int,
        scope: MetadataFindReplaceScope,
        currentColumnKey: String?,
        findText: String,
        replaceText: String,
        caseSensitive: Bool,
        wholeCell: Bool
    ) -> MetadataFindReplacePreview {
        guard !findText.isEmpty, sampleCount > 0 else {
            return MetadataFindReplacePreview(matches: [], skippedLockedCount: 0)
        }

        let targetColumns: [MetadataEditableColumn]
        switch scope {
        case .currentColumn:
            if let currentColumnKey {
                targetColumns = columns.filter { $0.id == currentColumnKey }
            } else {
                targetColumns = []
            }
        case .wholeTable:
            targetColumns = columns
        }

        var matches: [MetadataFindReplaceMatch] = []
        var skippedLocked = 0

        for column in targetColumns {
            let resolved = column.resolvedValues(sampleCount: sampleCount)
            for sampleIdx in 1...sampleCount {
                let oldVal = resolved[sampleIdx] ?? ""
                let newVal: String?
                if wholeCell {
                    let matched = caseSensitive
                        ? (oldVal == findText)
                        : (oldVal.caseInsensitiveCompare(findText) == .orderedSame)
                    newVal = matched ? replaceText : nil
                } else {
                    let options: String.CompareOptions = caseSensitive ? [] : [.caseInsensitive]
                    if oldVal.range(of: findText, options: options) != nil {
                        newVal = oldVal.replacingOccurrences(of: findText, with: replaceText, options: options)
                    } else {
                        newVal = nil
                    }
                }
                if let newVal, newVal != oldVal {
                    if column.canEdit {
                        matches.append(MetadataFindReplaceMatch(
                            id: "\(column.id)_\(sampleIdx)",
                            columnKey: column.id,
                            columnName: column.title,
                            sampleIndex: sampleIdx,
                            oldValue: oldVal,
                            newValue: newVal
                        ))
                    } else {
                        skippedLocked += 1
                    }
                }
            }
        }

        return MetadataFindReplacePreview(matches: matches, skippedLockedCount: skippedLocked)
    }

    private static func escapeTSVField(_ value: String) -> String {
        if value.contains("\t") || value.contains("\n") || value.contains("\r") || value.contains("\"") {
            let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }
        return value
    }
}
