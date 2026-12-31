import CupcakeModels
import CupcakeNetworking
import Foundation

struct LocalSDRFBundledTemplateColumn: Codable, Equatable, Sendable, Identifiable {
    let name: String
    let displayName: String?
    let type: String
    let columnPosition: Int
    let mandatory: Bool
    let ontologyType: String?
    let ontologyOptions: [String]?
    let possibleDefaultValues: [String]?
    let validatorsJSON: String?
    let inputType: String?
    let units: String?
    let defaultValue: String?

    var id: String { "\(columnPosition)_\(name)" }
}

struct LocalSDRFBundledTemplate: Codable, Equatable, Sendable, Identifiable {
    let id: String
    let name: String
    let schemaNames: [String]
    let description: String
    let columns: [LocalSDRFBundledTemplateColumn]
}

struct LocalSDRFBundledTemplateFile: Codable, Sendable {
    let version: Int
    let templates: [LocalSDRFBundledTemplate]
}

enum LocalSDRFTemplateCatalog {
    static func loadBundledTemplates(from data: Data? = nil) -> [LocalSDRFBundledTemplate] {
        let rawData: Data?
        if let data {
            rawData = data
        } else if let url = Bundle.main.url(forResource: "sdrf_bundled_templates", withExtension: "json") {
            rawData = try? Data(contentsOf: url)
        } else {
            rawData = nil
        }
        guard let rawData,
              let decoded = try? JSONDecoder().decode(LocalSDRFBundledTemplateFile.self, from: rawData) else {
            return []
        }
        return decoded.templates
    }

    static func matchingTemplate(
        forSchemaHint hint: String?,
        in templates: [LocalSDRFBundledTemplate]
    ) -> LocalSDRFBundledTemplate? {
        guard let hint = hint?.trimmingCharacters(in: .whitespacesAndNewlines), !hint.isEmpty else {
            return nil
        }
        let lower = hint.lowercased()
        if let exact = templates.first(where: { $0.id.lowercased() == lower || $0.name.lowercased() == lower }) {
            return exact
        }
        let tokens = lower
            .replacingOccurrences(of: "nt=", with: "")
            .split(whereSeparator: { $0 == "," || $0 == ";" || $0 == " " })
            .map(String.init)
            .filter { !$0.isEmpty && !$0.hasPrefix("vv=") && $0.range(of: #"^v?\d+(\.\d+)*$"#, options: .regularExpression) == nil }
        let tokenSet = Set(tokens)
        if !tokenSet.isEmpty {
            let scored = templates.compactMap { tpl -> (LocalSDRFBundledTemplate, Int)? in
                let schemaSet = Set(tpl.schemaNames.map { $0.lowercased() })
                let overlap = schemaSet.intersection(tokenSet).count
                guard overlap > 0 else { return nil }
                let exactBonus = schemaSet == tokenSet ? 100 : 0
                return (tpl, exactBonus + overlap * 10 - abs(schemaSet.count - tokenSet.count))
            }
            if let best = scored.max(by: { $0.1 < $1.1 })?.0 {
                return best
            }
        }
        return templates.first(where: { $0.id == "ms-proteomics" })
    }
}

extension LocalSDRFDocument {
    func repairingDoubledChEBIAccessions() -> LocalSDRFDocument? {
        let doubled = "AC=chebi:CHEBI:"
        var repaired = self
        var changed = false
        for idx in repaired.columns.indices {
            if let value = repaired.columns[idx].value, value.contains(doubled) {
                repaired.columns[idx].value = value.replacingOccurrences(of: doubled, with: "AC=CHEBI:")
                changed = true
            }
            if repaired.columns[idx].modifiers.contains(where: { $0.value.contains(doubled) }) {
                repaired.columns[idx].modifiers = repaired.columns[idx].modifiers.map {
                    MetadataEditableModifier(samples: $0.samples, value: $0.value.replacingOccurrences(of: doubled, with: "AC=CHEBI:"))
                }
                changed = true
            }
        }
        return changed ? repaired : nil
    }

    func resizingSamples(to newCount: Int) -> LocalSDRFDocument {
        var resized = self
        let oldCount = sampleCount
        resized.sampleCount = max(1, newCount)
        guard resized.sampleCount > oldCount else { return resized }
        for idx in resized.columns.indices {
            let prefix: String
            switch resized.columns[idx].name.lowercased() {
            case "source name": prefix = "sample"
            case "assay name": prefix = "run"
            default: continue
            }
            let column = resized.columns[idx]
            var used = Set(column.resolvedValues(sampleCount: oldCount).values.map { $0.lowercased() })
            var changes: [MetadataSampleCellChange] = []
            var number = oldCount
            for sampleIndex in (oldCount + 1)...resized.sampleCount {
                number = max(number + 1, sampleIndex)
                while used.contains("\(prefix) \(number)") { number += 1 }
                used.insert("\(prefix) \(number)")
                changes.append(MetadataSampleCellChange(sampleIndex: sampleIndex, value: "\(prefix) \(number)"))
            }
            resized.columns[idx].modifiers = MetadataSpreadsheetEngine.applyChangesToModifiers(existing: column.modifiers, changes: changes)
        }
        return resized
    }
}

struct LocalSDRFColumn: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var displayName: String?
    var type: String
    var columnPosition: Int
    var value: String?
    var notApplicable: Bool
    var notAvailable: Bool
    var mandatory: Bool
    var readonly: Bool
    var hidden: Bool
    var ontologyType: String?
    var ontologyOptions: [String]
    var possibleDefaultValues: [String]
    var validatorsJSON: String?
    var inputType: String?
    var units: [String]
    var customValidationRulesJSON: String?
    var modifiers: [MetadataEditableModifier]

    init(
        id: String = UUID().uuidString,
        name: String,
        displayName: String? = nil,
        type: String,
        columnPosition: Int = 0,
        value: String? = nil,
        notApplicable: Bool = false,
        notAvailable: Bool = false,
        mandatory: Bool = false,
        readonly: Bool = false,
        hidden: Bool = false,
        ontologyType: String? = nil,
        ontologyOptions: [String] = [],
        possibleDefaultValues: [String] = [],
        validatorsJSON: String? = nil,
        inputType: String? = nil,
        units: [String] = [],
        customValidationRulesJSON: String? = nil,
        modifiers: [MetadataEditableModifier] = []
    ) {
        self.id = id
        self.name = name
        self.displayName = displayName
        self.type = type
        self.columnPosition = columnPosition
        self.value = value
        self.notApplicable = notApplicable
        self.notAvailable = notAvailable
        self.mandatory = mandatory
        self.readonly = readonly
        self.hidden = hidden
        self.ontologyType = ontologyType
        self.ontologyOptions = ontologyOptions
        self.possibleDefaultValues = possibleDefaultValues
        self.validatorsJSON = validatorsJSON
        self.inputType = inputType
        self.units = units
        self.customValidationRulesJSON = customValidationRulesJSON
        self.modifiers = modifiers
    }

    var rules: MetadataEditorColumnRules {
        MetadataEditorColumnRules.from(column: asViewColumn(syntheticID: 0))
    }

    func resolvedValues(sampleCount: Int) -> [Int: String] {
        asEditableColumn().resolvedValues(sampleCount: sampleCount)
    }

    func asEditableColumn() -> MetadataEditableColumn {
        let canEdit = !readonly && !hidden
        return MetadataEditableColumn(
            id: id,
            name: name,
            displayName: displayName,
            type: type,
            value: value,
            notApplicable: notApplicable,
            notAvailable: notAvailable,
            modifiers: modifiers,
            mandatory: mandatory,
            canEdit: canEdit,
            rules: rules
        )
    }

    func asViewColumn(syntheticID: Int64) -> CachedMetadataColumn {
        CachedMetadataColumn(
            serverID: syntheticID,
            metadataTableServerID: -1,
            name: name,
            displayName: displayName,
            type: type,
            columnPosition: columnPosition,
            value: value,
            notApplicable: notApplicable,
            notAvailable: notAvailable,
            mandatory: mandatory,
            hidden: hidden,
            readonly: readonly,
            ontologyType: ontologyType,
            staffOnly: false,
            modifiers: modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) },
            updatedAt: nil,
            ontologyOptions: ontologyOptions,
            possibleDefaultValues: possibleDefaultValues,
            validatorsJSON: validatorsJSON,
            inputType: inputType,
            units: units,
            customValidationRulesJSON: customValidationRulesJSON
        )
    }
}

enum LocalSDRFAttachmentState: Codable, Equatable, Sendable {
    case detached
    case waitingToAttach(
        jobClientID: UUID,
        jobName: String,
        outboxEntryID: UUID,
        snapshotVersion: Int
    )
    case attached(
        jobClientID: UUID,
        jobServerID: Int64?,
        jobName: String,
        tableServerID: Int64
    )

    var badgeText: String? {
        switch self {
        case .detached:
            return nil
        case .waitingToAttach(_, let jobName, _, _):
            return "Waiting to attach to \(jobName)"
        case .attached(_, _, let jobName, _):
            return "Attached to \(jobName)"
        }
    }

    var shortStatusText: String {
        switch self {
        case .detached:
            return "Local SDRF"
        case .waitingToAttach:
            return "Waiting to attach"
        case .attached(_, _, let jobName, _):
            return "Attached to \(jobName)"
        }
    }

    var isWaitingToAttach: Bool {
        if case .waitingToAttach = self { return true }
        return false
    }
}

struct LocalSDRFDocument: Codable, Equatable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var templateName: String?
    var sampleCount: Int
    var columns: [LocalSDRFColumn]
    var attachmentState: LocalSDRFAttachmentState
    var localVersion: Int
    var externalBookmarkData: Data?
    var externalPathDisplay: String?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        templateName: String? = nil,
        sampleCount: Int,
        columns: [LocalSDRFColumn],
        attachmentState: LocalSDRFAttachmentState = .detached,
        localVersion: Int = 1,
        externalBookmarkData: Data? = nil,
        externalPathDisplay: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.templateName = templateName
        self.sampleCount = sampleCount
        self.columns = columns
        self.attachmentState = attachmentState
        self.localVersion = localVersion
        self.externalBookmarkData = externalBookmarkData
        self.externalPathDisplay = externalPathDisplay
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var suggestedFileName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "metadata" : trimmed
        let lower = base.lowercased()
        if lower.hasSuffix(".sdrf.tsv") || lower.hasSuffix(".tsv") {
            return base
        }
        return "\(base).sdrf.tsv"
    }

    var requiredEmptyCellCount: Int {
        guard sampleCount > 0 else { return 0 }
        var empty = 0
        for col in columns where col.mandatory {
            let resolved = col.resolvedValues(sampleCount: sampleCount)
            for idx in 1...sampleCount {
                let raw = (resolved[idx] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if raw.isEmpty {
                    empty += 1
                }
            }
        }
        return empty
    }
}

struct LocalSDRFColumnDiff: Equatable, Sendable {
    let columnIndex: Int
    let columnName: String
    var occurrence: Int = 1
    let changes: [MetadataSampleCellChange]
}

enum LocalSDRFTSVCodec {
    static func inferColumnType(from header: String) -> String {
        let lower = header.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("characteristics[") { return "characteristics" }
        if lower.hasPrefix("comment[") { return "comment" }
        if lower.hasPrefix("factor value[") { return "factor value" }
        return "special"
    }

    static func inferDisplayName(from header: String) -> String {
        let trimmed = header.trimmingCharacters(in: .whitespacesAndNewlines)
        if let open = trimmed.firstIndex(of: "["), trimmed.hasSuffix("]") {
            let inner = String(trimmed[trimmed.index(after: open)..<trimmed.index(before: trimmed.endIndex)])
            if !inner.isEmpty { return inner }
        }
        return trimmed
    }

    static func parse(
        tsv: String,
        name: String,
        templateName: String? = nil,
        templates: [LocalSDRFBundledTemplate] = []
    ) -> LocalSDRFDocument {
        let cleaned = tsv.hasPrefix("\u{FEFF}") ? String(tsv.dropFirst()) : tsv
        let matrix = parseRawMatrix(cleaned)
        guard let headerRow = matrix.first, !headerRow.isEmpty else {
            return LocalSDRFDocument(name: name, templateName: templateName, sampleCount: 0, columns: [])
        }
        let dataRows = Array(matrix.dropFirst()).filter { row in
            row.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        let sampleCount = dataRows.count

        var detectedTemplateHint = templateName
        if detectedTemplateHint == nil {
            if let tplColIdx = headerRow.firstIndex(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "comment[sdrf template]" }) {
                for row in dataRows {
                    if tplColIdx < row.count {
                        let candidate = row[tplColIdx].trimmingCharacters(in: .whitespacesAndNewlines)
                        if !candidate.isEmpty {
                            detectedTemplateHint = candidate
                            break
                        }
                    }
                }
            }
        }

        let matchedTemplate = LocalSDRFTemplateCatalog.matchingTemplate(forSchemaHint: detectedTemplateHint, in: templates)
        var templateRulesByName: [String: LocalSDRFBundledTemplateColumn] = [:]
        if let matchedTemplate {
            for tplCol in matchedTemplate.columns {
                let key = tplCol.name.lowercased()
                if templateRulesByName[key] == nil {
                    templateRulesByName[key] = tplCol
                }
            }
        }

        var columns: [LocalSDRFColumn] = []
        columns.reserveCapacity(headerRow.count)

        for (colIdx, rawHeader) in headerRow.enumerated() {
            let header = rawHeader.trimmingCharacters(in: .whitespacesAndNewlines)
            var valuesBySample: [Int: String] = [:]
            valuesBySample.reserveCapacity(sampleCount)
            var frequency: [String: Int] = [:]
            var firstOrder: [String] = []

            for (rowOffset, row) in dataRows.enumerated() {
                let sampleIndex = rowOffset + 1
                let val = colIdx < row.count ? row[colIdx] : ""
                valuesBySample[sampleIndex] = val
                if frequency[val] == nil {
                    firstOrder.append(val)
                }
                frequency[val, default: 0] += 1
            }

            let dominantValue: String = firstOrder.max { lhs, rhs in
                let lf = frequency[lhs] ?? 0
                let rf = frequency[rhs] ?? 0
                if lf != rf { return lf < rf }
                return false
            } ?? ""

            var notApplicable = false
            var notAvailable = false
            var storedDefault: String? = dominantValue.isEmpty ? nil : dominantValue
            var modifiers: [MetadataEditableModifier] = []

            if sampleCount > 0 {
                let allSame = frequency.count == 1
                if allSame && dominantValue.lowercased() == "not applicable" {
                    notApplicable = true
                    storedDefault = nil
                } else if allSame && dominantValue.lowercased() == "not available" {
                    notAvailable = true
                    storedDefault = nil
                } else {
                    var nonDefaultChanges: [MetadataSampleCellChange] = []
                    for sampleIndex in 1...sampleCount {
                        let val = valuesBySample[sampleIndex] ?? ""
                        if val != dominantValue {
                            nonDefaultChanges.append(MetadataSampleCellChange(sampleIndex: sampleIndex, value: val))
                        }
                    }
                    modifiers = MetadataSpreadsheetEngine.applyChangesToModifiers(
                        existing: [],
                        changes: nonDefaultChanges
                    )
                }
            }

            let tplRule = templateRulesByName[header.lowercased()]
            let unitList = (tplRule?.units ?? "")
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            columns.append(LocalSDRFColumn(
                name: header,
                displayName: tplRule?.displayName ?? inferDisplayName(from: header),
                type: tplRule?.type ?? inferColumnType(from: header),
                columnPosition: colIdx,
                value: storedDefault,
                notApplicable: notApplicable,
                notAvailable: notAvailable,
                mandatory: tplRule?.mandatory ?? false,
                readonly: false,
                hidden: false,
                ontologyType: tplRule?.ontologyType,
                ontologyOptions: tplRule?.ontologyOptions ?? [],
                possibleDefaultValues: tplRule?.possibleDefaultValues ?? [],
                validatorsJSON: tplRule?.validatorsJSON,
                inputType: tplRule?.inputType,
                units: unitList,
                modifiers: modifiers
            ))
        }

        return LocalSDRFDocument(
            name: name,
            templateName: matchedTemplate?.name ?? detectedTemplateHint,
            sampleCount: sampleCount,
            columns: columns
        )
    }

    static func write(document: LocalSDRFDocument, annotationTool: String? = nil) -> String {
        let ordered = document.columns.sorted { $0.columnPosition < $1.columnPosition }
        guard !ordered.isEmpty else { return "" }
        var rows: [[String]] = []
        rows.reserveCapacity(document.sampleCount + 1)
        rows.append(ordered.map(\.name))
        if document.sampleCount > 0 {
            let resolvedColumns = ordered.map { $0.resolvedValues(sampleCount: document.sampleCount) }
            for sampleIdx in 1...document.sampleCount {
                rows.append(resolvedColumns.map { $0[sampleIdx] ?? "" })
            }
        }
        if let annotationTool {
            rows = SDRFAnnotationTool.applied(annotationTool, to: rows)
        }
        return rows.map { $0.map(escapeField).joined(separator: "\t") }.joined(separator: "\n") + "\n"
    }

    static func createFromTemplate(
        _ template: LocalSDRFBundledTemplate,
        name: String,
        sampleCount: Int
    ) -> LocalSDRFDocument {
        let clampedSamples = max(1, sampleCount)
        let columns: [LocalSDRFColumn] = template.columns.enumerated().map { idx, tplCol in
            let unitList = (tplCol.units ?? "")
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            var defaultValue = tplCol.defaultValue
            var modifiers: [MetadataEditableModifier] = []
            if tplCol.name.lowercased() == "source name" {
                defaultValue = "sample 1"
                if clampedSamples > 1 {
                    let changes = (2...clampedSamples).map { MetadataSampleCellChange(sampleIndex: $0, value: "sample \($0)") }
                    modifiers = MetadataSpreadsheetEngine.applyChangesToModifiers(existing: [], changes: changes)
                }
            } else if tplCol.name.lowercased() == "assay name" {
                defaultValue = "run 1"
                if clampedSamples > 1 {
                    let changes = (2...clampedSamples).map { MetadataSampleCellChange(sampleIndex: $0, value: "run \($0)") }
                    modifiers = MetadataSpreadsheetEngine.applyChangesToModifiers(existing: [], changes: changes)
                }
            }
            return LocalSDRFColumn(
                name: tplCol.name,
                displayName: tplCol.displayName ?? inferDisplayName(from: tplCol.name),
                type: tplCol.type,
                columnPosition: idx,
                value: defaultValue,
                notApplicable: false,
                notAvailable: false,
                mandatory: tplCol.mandatory,
                readonly: false,
                hidden: false,
                ontologyType: tplCol.ontologyType,
                ontologyOptions: tplCol.ontologyOptions ?? [],
                possibleDefaultValues: tplCol.possibleDefaultValues ?? [],
                validatorsJSON: tplCol.validatorsJSON,
                inputType: tplCol.inputType,
                units: unitList,
                modifiers: modifiers
            )
        }
        return LocalSDRFDocument(
            name: name,
            templateName: template.name,
            sampleCount: clampedSamples,
            columns: columns
        )
    }

    static func canCarryOverAsValueChanges(
        uploadedTSV: String,
        currentDocument: LocalSDRFDocument
    ) -> Bool {
        let uploaded = parse(tsv: uploadedTSV, name: currentDocument.name)
        guard uploaded.sampleCount == currentDocument.sampleCount,
              uploaded.columns.count == currentDocument.columns.count else {
            return false
        }
        let uploadedNames = uploaded.columns.sorted { $0.columnPosition < $1.columnPosition }.map { $0.name.lowercased() }
        let currentNames = currentDocument.columns.sorted { $0.columnPosition < $1.columnPosition }.map { $0.name.lowercased() }
        return uploadedNames == currentNames
    }

    static func submitterColumn(for diff: LocalSDRFColumnDiff, in serverColumns: [MetadataColumnDTO]) -> MetadataColumnDTO? {
        let candidates = serverColumns
            .filter { !$0.staffOnly && $0.name.caseInsensitiveCompare(diff.columnName) == .orderedSame }
            .sorted { ($0.columnPosition ?? 0) < ($1.columnPosition ?? 0) }
        let index = diff.occurrence - 1
        return candidates.indices.contains(index) ? candidates[index] : nil
    }

    static func diffChanges(
        uploadedTSV: String,
        currentDocument: LocalSDRFDocument
    ) -> [LocalSDRFColumnDiff] {
        let uploaded = parse(tsv: uploadedTSV, name: currentDocument.name)
        let uploadedCols = uploaded.columns.sorted { $0.columnPosition < $1.columnPosition }
        let currentCols = currentDocument.columns.sorted { $0.columnPosition < $1.columnPosition }
        let sampleCount = min(uploaded.sampleCount, currentDocument.sampleCount)
        guard sampleCount > 0 else { return [] }

        var diffs: [LocalSDRFColumnDiff] = []
        var nameCounts: [String: Int] = [:]
        for idx in 0..<min(uploadedCols.count, currentCols.count) {
            let oldCol = uploadedCols[idx]
            let newCol = currentCols[idx]
            let occurrence = (nameCounts[newCol.name.lowercased()] ?? 0) + 1
            nameCounts[newCol.name.lowercased()] = occurrence
            guard oldCol.name.caseInsensitiveCompare(newCol.name) == .orderedSame else { continue }
            let oldVals = oldCol.resolvedValues(sampleCount: sampleCount)
            let newVals = newCol.resolvedValues(sampleCount: sampleCount)
            var changes: [MetadataSampleCellChange] = []
            for sampleIdx in 1...sampleCount {
                let oldVal = oldVals[sampleIdx] ?? ""
                let newVal = newVals[sampleIdx] ?? ""
                if oldVal != newVal {
                    changes.append(MetadataSampleCellChange(sampleIndex: sampleIdx, value: newVal))
                }
            }
            if !changes.isEmpty {
                diffs.append(LocalSDRFColumnDiff(columnIndex: idx, columnName: newCol.name, occurrence: occurrence, changes: changes))
            }
        }
        return diffs
    }

    private static func parseRawMatrix(_ text: String) -> [[String]] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        guard !normalized.isEmpty else { return [] }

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
                        i += 1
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

    private static func escapeField(_ value: String) -> String {
        if value.contains("\t") || value.contains("\n") || value.contains("\r") || value.contains("\"") {
            let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }
        return value
    }
}
