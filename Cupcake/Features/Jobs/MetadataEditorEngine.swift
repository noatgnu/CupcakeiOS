import CupcakeModels
import CupcakeOntology
import Foundation

struct MetadataValidatorSpec: Equatable, Sendable {
    let type: String
    let values: [String]
    let units: [String]
    let pattern: String?
    let format: String?
    let specialValues: [String]
    let ontologies: [String]
    var prefix: String? = nil
}

struct MetadataEditorColumnRules: Equatable, Sendable {
    let ontologyType: String?
    let ontologyOptions: [String]
    let inputType: String?
    let units: [String]
    let possibleDefaultValues: [String]
    let validators: [MetadataValidatorSpec]
    let customPattern: String?
    let customAccessionFormat: String?
    let customSpecialValues: [String]

    init(
        ontologyType: String? = nil,
        ontologyOptions: [String] = [],
        inputType: String? = nil,
        units: [String] = [],
        possibleDefaultValues: [String] = [],
        validators: [MetadataValidatorSpec] = [],
        customPattern: String? = nil,
        customAccessionFormat: String? = nil,
        customSpecialValues: [String] = []
    ) {
        self.ontologyType = ontologyType
        self.ontologyOptions = ontologyOptions
        self.inputType = inputType
        self.units = units
        self.possibleDefaultValues = possibleDefaultValues
        self.validators = validators
        self.customPattern = customPattern
        self.customAccessionFormat = customAccessionFormat
        self.customSpecialValues = customSpecialValues
    }

    var isOntologyColumn: Bool {
        if let ontologyType, !ontologyType.isEmpty { return true }
        if !ontologyOptions.isEmpty { return true }
        if inputType == "ontology" { return true }
        return validators.contains(where: { $0.type == "ontology" })
    }

    var effectiveAllowedValues: [String] {
        for validator in validators where validator.type == "values" && !validator.values.isEmpty {
            return validator.values
        }
        if inputType == "select", !possibleDefaultValues.isEmpty {
            return possibleDefaultValues
        }
        return []
    }

    var effectiveUnits: [String] {
        for validator in validators where validator.type == "number_with_unit" && !validator.units.isEmpty {
            return validator.units
        }
        return units
    }

    var effectivePattern: String? {
        for validator in validators where validator.type == "pattern" {
            if let pattern = validator.pattern, !pattern.isEmpty {
                return pattern
            }
        }
        if let customPattern, !customPattern.isEmpty {
            return customPattern
        }
        return nil
    }

    var effectiveAccessionFormat: String? {
        for validator in validators where validator.type == "accession" {
            if let format = validator.format, !format.isEmpty {
                return format
            }
        }
        if let customAccessionFormat, !customAccessionFormat.isEmpty {
            return customAccessionFormat
        }
        return nil
    }

    var effectiveSpecialValues: [String] {
        customSpecialValues + validators.flatMap(\.specialValues)
    }

    var accessionPrefix: String? {
        validators.first { $0.type == "accession" && !($0.prefix ?? "").isEmpty }?.prefix
    }

    var semverPrefix: String? {
        validators.first { $0.type == "semver" && !($0.prefix ?? "").isEmpty }?.prefix
    }

    var effectiveOntologyKeys: [String] {
        var keys: [String] = []
        if let ontologyType, !ontologyType.isEmpty {
            keys.append(ontologyType)
        }
        for option in ontologyOptions where !option.isEmpty && !keys.contains(option) {
            keys.append(option)
        }
        for validator in validators where validator.type == "ontology" {
            for item in validator.ontologies where !item.isEmpty && !keys.contains(item) {
                keys.append(item)
            }
        }
        return keys
    }

    static func from(
        column: CachedMetadataColumn,
        offlineTemplate: CachedColumnTemplate? = nil
    ) -> MetadataEditorColumnRules {
        let parsedValidators = parseValidators(json: column.validatorsJSON)
        let customRules = parseObject(json: column.customValidationRulesJSON)
        let templateOntologyOptions = parseStringArray(json: offlineTemplate?.ontologyOptions)
        let templateUnits = parseStringArray(json: offlineTemplate?.units)
        let templateDefaults = parseStringArray(json: offlineTemplate?.possibleDefaultValues)

        return MetadataEditorColumnRules(
            ontologyType: column.ontologyType ?? offlineTemplate?.ontologyType,
            ontologyOptions: column.ontologyOptions.isEmpty ? templateOntologyOptions : column.ontologyOptions,
            inputType: column.inputType ?? offlineTemplate?.inputType,
            units: column.units.isEmpty ? templateUnits : column.units,
            possibleDefaultValues: column.possibleDefaultValues.isEmpty ? templateDefaults : column.possibleDefaultValues,
            validators: parsedValidators,
            customPattern: customRules["pattern"] as? String,
            customAccessionFormat: customRules["accession_format"] as? String,
            customSpecialValues: (customRules["special_values"] as? [String]) ?? []
        )
    }

    static func parseStringArray(json: String?) -> [String] {
        guard let json, let data = json.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            return []
        }
        return raw.compactMap { $0 as? String }
    }

    static func parseObject(json: String?) -> [String: Any] {
        guard let json, let data = json.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return raw
    }

    static func parseValidators(json: String?) -> [MetadataValidatorSpec] {
        guard let json, let data = json.data(using: .utf8),
              let rawArray = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return rawArray.compactMap { dict in
            guard let type = dict["type"] as? String else { return nil }
            let params = (dict["params"] as? [String: Any]) ?? [:]
            return MetadataValidatorSpec(
                type: type,
                values: (params["values"] as? [String]) ?? [],
                units: (params["units"] as? [String]) ?? [],
                pattern: params["pattern"] as? String,
                format: params["format"] as? String,
                specialValues: (params["special_values"] as? [String]) ?? [],
                ontologies: (params["ontologies"] as? [String]) ?? [],
                prefix: params["prefix"] as? String
            )
        }
    }
}

enum MetadataPendingColumnScope: Equatable, Sendable {
    case allSamples
    case samples(Set<Int>)

    func isPending(sampleIndex: Int) -> Bool {
        switch self {
        case .allSamples:
            return true
        case .samples(let indices):
            return indices.contains(sampleIndex)
        }
    }

    func merged(with other: MetadataPendingColumnScope) -> MetadataPendingColumnScope {
        switch (self, other) {
        case (.allSamples, _), (_, .allSamples):
            return .allSamples
        case (.samples(let a), .samples(let b)):
            return .samples(a.union(b))
        }
    }
}

enum MetadataCellVisualState: String, Equatable, Sendable {
    case filled
    case emptyOptional
    case emptyRequired
    case invalid
    case notApplicable
    case locked
    case waitingToSync
    case syncConflict
}

struct MetadataCellEvaluation: Equatable, Sendable {
    let value: String
    let state: MetadataCellVisualState
    let validationError: String?
    let isLocked: Bool
    let isPendingSync: Bool
    let hasSyncConflict: Bool

    var needsAttention: Bool {
        state == .emptyRequired || validationError != nil || hasSyncConflict
    }
}

struct MetadataValueGroup: Identifiable, Equatable, Sendable {
    let id: String
    let value: String
    let sampleIndices: [Int]
    let rangeLabel: String
    let state: MetadataCellVisualState
    let validationError: String?
    let needsAttention: Bool

    var displayValue: String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "(Empty)" : value
    }

    var summaryLine: String {
        "\(displayValue), \(rangeLabel)"
    }
}

struct MetadataColumnGroupsSummary: Equatable, Sendable {
    let columnServerID: Int64
    let groups: [MetadataValueGroup]
    let isCollapsedUniquePerSample: Bool
    let collapsedLabel: String
    let filledCount: Int
    let emptyRequiredCount: Int
    let invalidCount: Int
    let notApplicableCount: Int
    let lockedCount: Int
    let waitingToSyncCount: Int
    let syncConflictCount: Int
    let needsAttention: Bool

    func accessibilitySummary(columnTitle: String, sampleCount: Int) -> String {
        var parts = ["\(columnTitle): \(sampleCount) samples", "\(filledCount) filled"]
        if emptyRequiredCount > 0 { parts.append("\(emptyRequiredCount) required empty") }
        if invalidCount > 0 { parts.append("\(invalidCount) invalid") }
        if notApplicableCount > 0 { parts.append("\(notApplicableCount) not applicable") }
        if lockedCount > 0 { parts.append("\(lockedCount) locked") }
        if waitingToSyncCount > 0 { parts.append("\(waitingToSyncCount) waiting to sync") }
        if syncConflictCount > 0 { parts.append("\(syncConflictCount) sync conflict") }
        return parts.joined(separator: ", ")
    }
}

enum MetadataEditorEngine {
    private static let regexCache = NSCache<NSString, NSRegularExpression>()

    private static let namedAccessionPatterns: [String: String] = [
        "biosample": #"^SAM[NED][A-Z]?\d+$"#,
        "cellosaurus": #"^CVCL_[A-Z0-9]{4}$"#,
    ]

    static func regex(_ pattern: String) -> NSRegularExpression? {
        if let cached = regexCache.object(forKey: pattern as NSString) {
            return cached
        }
        guard let compiled = try? NSRegularExpression(pattern: pattern) else { return nil }
        regexCache.setObject(compiled, forKey: pattern as NSString)
        return compiled
    }

    static func matches(_ text: String, pattern: String) -> Bool? {
        guard let compiled = regex(pattern) else { return nil }
        return compiled.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func accessionPattern(rules: MetadataEditorColumnRules) -> String? {
        if let format = rules.effectiveAccessionFormat {
            if let named = namedAccessionPatterns[format.lowercased()] {
                return named
            }
            if format.hasPrefix("^") || format.hasSuffix("$") {
                return format
            }
            return nil
        }
        if let prefix = rules.accessionPrefix {
            return "^(?:\(prefix))\\d+$"
        }
        return nil
    }

    private static let specialSentinels: Set<String> = [
        "not applicable",
        "not available",
        "anonymized",
        "pooled"
    ]

    static func canEditCell(
        tableCanEdit: Bool,
        tableIsLocked: Bool,
        contextEditable: Bool,
        readonly: Bool,
        hidden: Bool,
        staffOnly: Bool,
        canEditStaffOnlyColumns: Bool
    ) -> Bool {
        guard contextEditable, tableCanEdit, !tableIsLocked, !readonly, !hidden else {
            return false
        }
        return !staffOnly || canEditStaffOnlyColumns
    }

    static func resolvedValues(
        for column: CachedMetadataColumn,
        sampleCount: Int
    ) -> [Int: String] {
        guard sampleCount > 0 else { return [:] }
        let defaultValue: String
        if let raw = column.value, !raw.isEmpty {
            defaultValue = raw
        } else if column.notApplicable {
            defaultValue = "not applicable"
        } else if column.notAvailable {
            defaultValue = "not available"
        } else {
            defaultValue = ""
        }
        var overrides: [Int: String] = [:]
        for modifier in column.modifiers {
            for index in SampleIndexTextParser.parse(modifier.samples) where overrides[index] == nil {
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

    static func validateValue(
        _ rawValue: String,
        rules: MetadataEditorColumnRules,
        ontologyLookup: ((String, [String]) -> Bool)? = nil
    ) -> String? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return nil
        }
        let lowered = trimmed.lowercased()
        if specialSentinels.contains(lowered) {
            return nil
        }
        if rules.effectiveSpecialValues.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return nil
        }

        let allowedValues = rules.effectiveAllowedValues
        if !allowedValues.isEmpty {
            let match = allowedValues.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
            if !match {
                return "Must be one of: \(allowedValues.prefix(5).joined(separator: ", "))"
            }
        }

        let isNumberWithUnit = rules.inputType == "number_with_unit"
            || rules.validators.contains(where: { $0.type == "number_with_unit" })
        if isNumberWithUnit {
            let pattern = #"^-?\d+(?:\.\d+)?\s*([A-Za-z%/µμ°][A-Za-z0-9%/µμ°._-]*)?$"#
            guard let regex = regex(pattern),
                  let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) else {
                return "Expected a numeric value"
            }
            let validUnits = rules.effectiveUnits
            if !validUnits.isEmpty {
                let unitRange = match.range(at: 1)
                guard unitRange.location != NSNotFound,
                      let swiftRange = Range(unitRange, in: trimmed) else {
                    return "Expected a unit (\(validUnits.joined(separator: ", ")))"
                }
                let unit = String(trimmed[swiftRange])
                if !validUnits.contains(where: { $0.caseInsensitiveCompare(unit) == .orderedSame }) {
                    return "Unit must be one of: \(validUnits.joined(separator: ", "))"
                }
            }
        }

        if let pattern = rules.effectivePattern, matches(trimmed, pattern: pattern) == false {
            return "Does not match required pattern"
        }

        let isSemver = rules.inputType == "semver" || rules.validators.contains(where: { $0.type == "semver" })
        if isSemver {
            let prefix = rules.semverPrefix.map { "(?:" + NSRegularExpression.escapedPattern(for: $0) + ")?" } ?? ""
            let semverPattern = "^" + prefix + #"\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$"#
            if matches(trimmed, pattern: semverPattern) == false {
                return "Expected semantic version (e.g. 1.0.0)"
            }
        }

        let isAccession = rules.inputType == "accession" || rules.validators.contains(where: { $0.type == "accession" })
        if isAccession, let pattern = accessionPattern(rules: rules), matches(trimmed, pattern: pattern) == false {
            return "Expected accession format"
        }

        if rules.isOntologyColumn {
            if trimmed.contains("NT=") || trimmed.contains("AC=") {
                let pairs = trimmed.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
                let hasNT = pairs.contains { $0.hasPrefix("NT=") && $0.count > 3 }
                if !hasNT {
                    return "Missing ontology term name (NT=...)"
                }
            } else if let ontologyLookup {
                let keys = rules.effectiveOntologyKeys
                if !keys.isEmpty, !ontologyLookup(trimmed, keys) {
                    return "Not found in \(keys.joined(separator: "/")) ontology"
                }
            }
        }

        return nil
    }

    static func evaluateCell(
        value: String,
        mandatory: Bool,
        hidden: Bool,
        canEdit: Bool,
        isPendingSync: Bool,
        hasSyncConflict: Bool,
        rules: MetadataEditorColumnRules,
        ontologyLookup: ((String, [String]) -> Bool)? = nil
    ) -> MetadataCellEvaluation {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()
        let isNA = lowered == "not applicable" || lowered == "not available"
        let validationError = isNA ? nil : validateValue(trimmed, rules: rules, ontologyLookup: ontologyLookup)
        let isLocked = !canEdit

        let state: MetadataCellVisualState
        if hasSyncConflict {
            state = .syncConflict
        } else if validationError != nil {
            state = .invalid
        } else if trimmed.isEmpty && mandatory && !hidden {
            state = .emptyRequired
        } else if isPendingSync {
            state = .waitingToSync
        } else if isNA {
            state = .notApplicable
        } else if isLocked {
            state = .locked
        } else if trimmed.isEmpty {
            state = .emptyOptional
        } else {
            state = .filled
        }

        return MetadataCellEvaluation(
            value: value,
            state: state,
            validationError: validationError,
            isLocked: isLocked,
            isPendingSync: isPendingSync,
            hasSyncConflict: hasSyncConflict
        )
    }

    static func formatSampleRanges(_ indices: [Int]) -> String {
        let sorted = Array(Set(indices)).sorted()
        guard !sorted.isEmpty else { return "no samples" }
        if sorted.count == 1 {
            return "sample \(sorted[0])"
        }
        var segments: [String] = []
        var rangeStart = sorted[0]
        var previous = sorted[0]
        for current in sorted.dropFirst() {
            if current == previous + 1 {
                previous = current
            } else {
                segments.append(rangeStart == previous ? "\(rangeStart)" : "\(rangeStart) to \(previous)")
                rangeStart = current
                previous = current
            }
        }
        segments.append(rangeStart == previous ? "\(rangeStart)" : "\(rangeStart) to \(previous)")
        return "samples \(segments.joined(separator: ", "))"
    }

    private struct CellEvalCacheKey: Hashable {
        let value: String
        let isPending: Bool
    }

    static func buildGroups(
        column: CachedMetadataColumn,
        sampleCount: Int,
        canEdit: Bool,
        isPendingSync: Bool = false,
        pendingScope: MetadataPendingColumnScope? = nil,
        hasSyncConflict: Bool,
        rules: MetadataEditorColumnRules,
        ontologyLookup: ((String, [String]) -> Bool)? = nil
    ) -> MetadataColumnGroupsSummary {
        let effectiveCount = max(sampleCount, 1)
        let valuesBySample = sampleCount > 0
            ? resolvedValues(for: column, sampleCount: sampleCount)
            : [1: column.value ?? ""]

        var orderedKeys: [CellEvalCacheKey] = []
        var indicesByKey: [CellEvalCacheKey: [Int]] = [:]
        var filledCount = 0
        var emptyRequiredCount = 0
        var invalidCount = 0
        var notApplicableCount = 0
        var lockedCount = 0
        var waitingToSyncCount = 0
        var syncConflictCount = 0
        var columnNeedsAttention = hasSyncConflict

        for sampleIndex in 1...effectiveCount {
            let value = valuesBySample[sampleIndex] ?? ""
            let cellPending = pendingScope?.isPending(sampleIndex: sampleIndex) ?? isPendingSync
            let key = CellEvalCacheKey(value: value, isPending: cellPending)
            if indicesByKey[key] == nil {
                orderedKeys.append(key)
                indicesByKey[key] = []
            }
            indicesByKey[key]?.append(sampleIndex)
        }

        var evaluationByKey: [CellEvalCacheKey: MetadataCellEvaluation] = [:]
        for key in orderedKeys {
            let eval = evaluateCell(
                value: key.value,
                mandatory: column.mandatory,
                hidden: column.hidden,
                canEdit: canEdit,
                isPendingSync: key.isPending,
                hasSyncConflict: hasSyncConflict,
                rules: rules,
                ontologyLookup: ontologyLookup
            )
            evaluationByKey[key] = eval
            let count = indicesByKey[key]?.count ?? 0
            if eval.needsAttention { columnNeedsAttention = true }
            switch eval.state {
            case .filled: filledCount += count
            case .emptyOptional: break
            case .emptyRequired: emptyRequiredCount += count
            case .invalid: invalidCount += count
            case .notApplicable: notApplicableCount += count
            case .locked: lockedCount += count
            case .waitingToSync: waitingToSyncCount += count
            case .syncConflict: syncConflictCount += count
            }
        }

        let groups: [MetadataValueGroup] = orderedKeys.enumerated().map { offset, key in
            let indices = indicesByKey[key] ?? []
            let eval = evaluationByKey[key] ?? evaluateCell(
                value: key.value,
                mandatory: column.mandatory,
                hidden: column.hidden,
                canEdit: canEdit,
                isPendingSync: key.isPending,
                hasSyncConflict: hasSyncConflict,
                rules: rules,
                ontologyLookup: ontologyLookup
            )
            return MetadataValueGroup(
                id: "\(column.serverID)_\(offset)_\(indices.first ?? 0)",
                value: key.value,
                sampleIndices: indices,
                rangeLabel: formatSampleRanges(indices),
                state: eval.state,
                validationError: eval.validationError,
                needsAttention: eval.needsAttention
            )
        }

        let isCollapsedUnique = sampleCount > 1 && groups.count == sampleCount
        return MetadataColumnGroupsSummary(
            columnServerID: column.serverID,
            groups: groups,
            isCollapsedUniquePerSample: isCollapsedUnique,
            collapsedLabel: "\(sampleCount) different values",
            filledCount: filledCount,
            emptyRequiredCount: emptyRequiredCount,
            invalidCount: invalidCount,
            notApplicableCount: notApplicableCount,
            lockedCount: lockedCount,
            waitingToSyncCount: waitingToSyncCount,
            syncConflictCount: syncConflictCount,
            needsAttention: columnNeedsAttention
        )
    }

    static func evaluateColumn(
        column: CachedMetadataColumn,
        sampleCount: Int,
        canEdit: Bool,
        isPendingSync: Bool = false,
        pendingScope: MetadataPendingColumnScope? = nil,
        hasSyncConflict: Bool,
        rules: MetadataEditorColumnRules,
        ontologyLookup: ((String, [String]) -> Bool)? = nil
    ) -> [Int: MetadataCellEvaluation] {
        guard sampleCount > 0 else { return [:] }
        let valuesBySample = resolvedValues(for: column, sampleCount: sampleCount)
        var evaluationByKey: [CellEvalCacheKey: MetadataCellEvaluation] = [:]
        var result: [Int: MetadataCellEvaluation] = [:]
        result.reserveCapacity(sampleCount)
        for sampleIndex in 1...sampleCount {
            let value = valuesBySample[sampleIndex] ?? ""
            let cellPending = pendingScope?.isPending(sampleIndex: sampleIndex) ?? isPendingSync
            let key = CellEvalCacheKey(value: value, isPending: cellPending)
            if let cached = evaluationByKey[key] {
                result[sampleIndex] = cached
            } else {
                let eval = evaluateCell(
                    value: value,
                    mandatory: column.mandatory,
                    hidden: column.hidden,
                    canEdit: canEdit,
                    isPendingSync: cellPending,
                    hasSyncConflict: hasSyncConflict,
                    rules: rules,
                    ontologyLookup: ontologyLookup
                )
                evaluationByKey[key] = eval
                result[sampleIndex] = eval
            }
        }
        return result
    }

    static func sampleLabels(
        columns: [CachedMetadataColumn],
        sampleCount: Int
    ) -> [Int: String] {
        guard sampleCount > 0 else { return [:] }
        let sourceCol = columns.first { $0.name.lowercased() == "source name" }
        let sourceValues = sourceCol.map { resolvedValues(for: $0, sampleCount: sampleCount) } ?? [:]
        var labels: [Int: String] = [:]
        labels.reserveCapacity(sampleCount)
        for index in 1...sampleCount {
            let source = (sourceValues[index] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            labels[index] = source.isEmpty ? "Sample \(index)" : "\(index) · \(source)"
        }
        return labels
    }
}
