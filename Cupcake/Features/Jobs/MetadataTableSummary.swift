import CupcakeModels
import Foundation

struct MetadataTableSummary: Equatable {
    let tableName: String
    let sampleCount: Int
    let columnCount: Int
    let emptyRequiredCells: Int
    let staffOnlyCount: Int

    static func compute(
        tableName: String,
        sampleCount: Int,
        columns: [CachedMetadataColumn]
    ) -> MetadataTableSummary {
        let emptyRequired = columns
            .filter { $0.mandatory && !$0.hidden }
            .reduce(0) { partial, column in
                if column.notApplicable || column.notAvailable {
                    return partial
                }
                let defaultValue = (column.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard sampleCount > 0 else {
                    return partial + (defaultValue.isEmpty ? 1 : 0)
                }
                var overrides: [Int: String] = [:]
                for modifier in column.modifiers {
                    for index in SampleIndexTextParser.parse(modifier.samples) where overrides[index] == nil {
                        overrides[index] = modifier.value
                    }
                }
                var missing = 0
                for sampleIndex in 1...sampleCount {
                    let resolved = (overrides[sampleIndex] ?? defaultValue)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if resolved.isEmpty {
                        missing += 1
                    }
                }
                return partial + missing
            }

        return MetadataTableSummary(
            tableName: tableName,
            sampleCount: sampleCount,
            columnCount: columns.count,
            emptyRequiredCells: emptyRequired,
            staffOnlyCount: columns.filter(\.staffOnly).count
        )
    }
}
