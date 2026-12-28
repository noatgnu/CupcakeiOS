import Foundation

@MainActor
final class LocalSDRFSpreadsheetBackend: MetadataSpreadsheetEditBackend {
    private let getDocument: () -> LocalSDRFDocument
    private let setDocument: (LocalSDRFDocument) -> Void
    private let visibleColumnIDs: () -> [String]
    private let store: LocalSDRFDocumentStore
    private let onDocumentSaved: ((LocalSDRFDocument) async -> Void)?

    init(
        getDocument: @escaping () -> LocalSDRFDocument,
        setDocument: @escaping (LocalSDRFDocument) -> Void,
        visibleColumnIDs: @escaping () -> [String],
        store: LocalSDRFDocumentStore,
        onDocumentSaved: ((LocalSDRFDocument) async -> Void)? = nil
    ) {
        self.getDocument = getDocument
        self.setDocument = setDocument
        self.visibleColumnIDs = visibleColumnIDs
        self.store = store
        self.onDocumentSaved = onDocumentSaved
    }

    var sampleCount: Int {
        getDocument().sampleCount
    }

    func loadColumns() -> [MetadataEditableColumn] {
        let doc = getDocument()
        let byID = Dictionary(uniqueKeysWithValues: doc.columns.map { ($0.id, $0) })
        return visibleColumnIDs().compactMap { byID[$0]?.asEditableColumn() }
    }

    func applySampleChanges(
        toColumnKey columnKey: String,
        changes: [MetadataSampleCellChange]
    ) async -> MetadataColumnApplyOutcome {
        var doc = getDocument()
        guard let idx = doc.columns.firstIndex(where: { $0.id == columnKey }) else {
            return .failed(message: "Column not found.")
        }
        var column = doc.columns[idx]
        guard !column.readonly && !column.hidden else {
            return .failed(message: "Column is read-only.")
        }

        let resolvedBefore = column.resolvedValues(sampleCount: doc.sampleCount)
        var merged = resolvedBefore
        for change in changes {
            merged[change.sampleIndex] = change.value
        }

        var frequency: [String: Int] = [:]
        var firstOrder: [String] = []
        for sampleIdx in 1...max(1, doc.sampleCount) {
            let val = merged[sampleIdx] ?? ""
            if frequency[val] == nil { firstOrder.append(val) }
            frequency[val, default: 0] += 1
        }
        let dominant = firstOrder.max { (frequency[$0] ?? 0) < (frequency[$1] ?? 0) } ?? ""

        if frequency.count == 1 && dominant.lowercased() == "not applicable" {
            column.notApplicable = true
            column.notAvailable = false
            column.value = nil
            column.modifiers = []
        } else if frequency.count == 1 && dominant.lowercased() == "not available" {
            column.notApplicable = false
            column.notAvailable = true
            column.value = nil
            column.modifiers = []
        } else {
            column.notApplicable = false
            column.notAvailable = false
            column.value = dominant.isEmpty ? nil : dominant
            var nonDefault: [MetadataSampleCellChange] = []
            for sampleIdx in 1...max(1, doc.sampleCount) {
                let val = merged[sampleIdx] ?? ""
                if val != dominant {
                    nonDefault.append(MetadataSampleCellChange(sampleIndex: sampleIdx, value: val))
                }
            }
            column.modifiers = MetadataSpreadsheetEngine.applyChangesToModifiers(existing: [], changes: nonDefault)
        }

        doc.columns[idx] = column
        setDocument(doc)
        return .applied(queuedOffline: false)
    }

    func save() async -> String? {
        do {
            let saved = try store.save(getDocument(), bumpVersion: true, writeExternal: true)
            setDocument(saved)
            if let onDocumentSaved {
                await onDocumentSaved(saved)
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
