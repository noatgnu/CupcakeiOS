import Foundation

public struct ValidationSchemaDTO: Decodable, Sendable, Identifiable, Hashable {
    public let name: String
    public let displayName: String?
    public let description: String?
    public let columnCount: Int?
    public let usableAlone: Bool?

    public var id: String { name }

    public var title: String {
        if let displayName, !displayName.isEmpty { return displayName }
        return name.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    public init(name: String, displayName: String? = nil, description: String? = nil, columnCount: Int? = nil, usableAlone: Bool? = nil) {
        self.name = name
        self.displayName = displayName
        self.description = description
        self.columnCount = columnCount
        self.usableAlone = usableAlone
    }
}

public struct TableValidationRequest: Encodable, Sendable {
    public let metadataTableId: Int64
    public let schemaNames: [String]
    public let skipOntology: Bool
    public let includePools: Bool
    public let validateSdrfFormat: Bool

    public init(metadataTableId: Int64, schemaNames: [String], skipOntology: Bool, includePools: Bool, validateSdrfFormat: Bool) {
        self.metadataTableId = metadataTableId
        self.schemaNames = schemaNames
        self.skipOntology = skipOntology
        self.includePools = includePools
        self.validateSdrfFormat = validateSdrfFormat
    }
}

public struct TaskQueuedResponse: Decodable, Sendable {
    public let taskId: String?
    public let message: String?
}

public struct ValidationSummaryDTO: Decodable, Sendable {
    public let totalSchemas: Int?
    public let passedSchemas: Int?
    public let failedSchemas: Int?
}

public struct SchemaValidationResultDTO: Decodable, Sendable {
    public let schemaName: String
    public let success: Bool?
    public let errors: [String]?
    public let warnings: [String]?
}

public struct TableValidationResultDTO: Decodable, Sendable {
    public let success: Bool?
    public let summary: ValidationSummaryDTO?
    public let errors: [String]?
    public let warnings: [String]?
    public let schemaResults: [SchemaValidationResultDTO]?
    public let metadataTableName: String?
    public let validationTimestamp: String?
}

public struct TableValidationTaskDTO: Decodable, Sendable {
    public let id: String
    public let taskType: String?
    public let status: String
    public let progressPercentage: Double?
    public let progressDescription: String?
    public let errorMessage: String?
    public let result: TableValidationResultDTO?

    private enum CodingKeys: String, CodingKey {
        case id, taskType, status, progressPercentage, progressDescription, errorMessage, result
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        taskType = try container.decodeIfPresent(String.self, forKey: .taskType)
        status = try container.decode(String.self, forKey: .status)
        progressPercentage = try container.decodeIfPresent(Double.self, forKey: .progressPercentage)
        progressDescription = try container.decodeIfPresent(String.self, forKey: .progressDescription)
        errorMessage = try container.decodeIfPresent(String.self, forKey: .errorMessage)
        result = try? container.decodeIfPresent(TableValidationResultDTO.self, forKey: .result)
    }

    public var isFinished: Bool {
        ["SUCCESS", "FAILURE", "CANCELLED"].contains(status.uppercased())
    }
}

public struct ValidationIssue: Sendable, Hashable, Identifiable {
    public let id: Int
    public let schema: String?
    public let row: Int?
    public let column: String?
    public let value: String?
    public let message: String
    public let code: String?
    public let level: String?
    public let suggestion: String?

    public var location: String? {
        switch (row, column) {
        case let (row?, column?): return "Row \(row), \(column)"
        case let (nil, column?): return column
        case let (row?, nil): return "Row \(row)"
        default: return nil
        }
    }

    public static func parse(_ raw: String, schema: String? = nil, id: Int = 0) -> ValidationIssue {
        let pieces = raw.components(separatedBy: "→ Suggestion:")
        var text = pieces[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let suggestion = pieces.count > 1
            ? pieces.dropFirst().joined(separator: "→ Suggestion:").trimmingCharacters(in: .whitespacesAndNewlines)
            : nil
        var resolvedSchema = schema
        if resolvedSchema == nil, let match = text.firstMatch(of: #/^\[([a-z0-9][a-z0-9_-]*)\]\s+/#) {
            resolvedSchema = String(match.1)
            text = String(text[match.range.upperBound...])
        }
        var row: Int?
        var column: String?
        if let match = text.firstMatch(of: #/^\[Row (\d+), Column '(.*?)'\]\s*/#) {
            row = Int(match.1)
            column = String(match.2)
            text = String(text[match.range.upperBound...])
        } else if let match = text.firstMatch(of: #/^\[Column '(.*?)'\]\s*/#) {
            column = String(match.1)
            text = String(text[match.range.upperBound...])
        } else if let match = text.firstMatch(of: #/^\[Row (\d+)\]\s*/#) {
            row = Int(match.1)
            text = String(text[match.range.upperBound...])
        }
        var value: String?
        if let match = text.firstMatch(of: #/^Value: "(.*?)"\s+/#) {
            value = String(match.1)
            text = String(text[match.range.upperBound...])
        }
        var level: String?
        if let match = text.firstMatch(of: #/\s*\[(ERROR|WARNING|INFO|CRITICAL|DEBUG)\]$/#) {
            level = String(match.1)
            text = String(text[..<match.range.lowerBound])
        }
        var code: String?
        if let match = text.firstMatch(of: #/\s*\(([A-Z][A-Z0-9_]+)\)$/#) {
            code = String(match.1)
            text = String(text[..<match.range.lowerBound])
        }
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return ValidationIssue(
            id: id, schema: resolvedSchema, row: row, column: column, value: value,
            message: message.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : message,
            code: code, level: level, suggestion: suggestion?.isEmpty == true ? nil : suggestion
        )
    }
}

public struct SchemaValidationResult: Sendable, Identifiable {
    public let schemaName: String
    public let success: Bool
    public let errors: [ValidationIssue]
    public let warnings: [ValidationIssue]

    public var id: String { schemaName }
}

public struct TableValidationReport: Sendable {
    public let success: Bool
    public let totalSchemas: Int
    public let passedSchemas: Int
    public let failedSchemas: Int
    public let schemas: [SchemaValidationResult]
    public let generalErrors: [ValidationIssue]
    public let generalWarnings: [ValidationIssue]
    public let tableName: String?
    public let timestamp: String?

    public var errorCount: Int { schemas.reduce(generalErrors.count) { $0 + $1.errors.count } }
    public var warningCount: Int { schemas.reduce(generalWarnings.count) { $0 + $1.warnings.count } }

    public init?(result: TableValidationResultDTO?) {
        guard let result else { return nil }
        let schemas = (result.schemaResults ?? []).map { entry in
            SchemaValidationResult(
                schemaName: entry.schemaName,
                success: entry.success ?? false,
                errors: (entry.errors ?? []).enumerated().map { ValidationIssue.parse($1, schema: entry.schemaName, id: $0) },
                warnings: (entry.warnings ?? []).enumerated().map { ValidationIssue.parse($1, schema: entry.schemaName, id: $0) }
            )
        }
        self.schemas = schemas
        generalErrors = schemas.isEmpty ? (result.errors ?? []).enumerated().map { ValidationIssue.parse($1, id: $0) } : []
        generalWarnings = schemas.isEmpty ? (result.warnings ?? []).enumerated().map { ValidationIssue.parse($1, id: $0) } : []
        success = result.success ?? (!schemas.isEmpty && schemas.allSatisfy(\.success))
        totalSchemas = result.summary?.totalSchemas ?? schemas.count
        passedSchemas = result.summary?.passedSchemas ?? schemas.filter(\.success).count
        failedSchemas = result.summary?.failedSchemas ?? schemas.filter { !$0.success }.count
        tableName = result.metadataTableName
        timestamp = result.validationTimestamp
    }
}

public struct ServerSchemaDTO: Decodable, Sendable, Identifiable, Hashable {
    public let id: Int64
    public let name: String
    public let displayName: String?
    public let usableAlone: Bool?

    public var title: String { displayName?.isEmpty == false ? displayName! : name }
}

public struct ReorderBySchemaRequest: Encodable, Sendable {
    public let schemaIds: [Int64]

    public init(schemaIds: [Int64]) {
        self.schemaIds = schemaIds
    }
}

public struct ColumnOverrideFileHeader: Decodable, Sendable, Hashable {
    public let fileColIndex: Int
    public let header: String
}

public struct ColumnOverrideTableColumn: Decodable, Sendable, Hashable, Identifiable {
    public let columnId: Int64
    public let columnName: String
    public let columnPosition: Int?

    public var id: Int64 { columnId }
}

public struct ColumnOverrideMappingEntry: Decodable, Sendable, Hashable {
    public let fileColIndex: Int
    public let columnId: Int64?
}

public struct ColumnOverrideSuggestion: Decodable, Sendable {
    public let fileHeaders: [ColumnOverrideFileHeader]
    public let tableColumns: [ColumnOverrideTableColumn]
    public let suggestedMapping: [ColumnOverrideMappingEntry]
    public let fileRowCount: Int?
    public let tableSampleCount: Int?
}

public struct ColumnOverrideModifier: Decodable, Sendable, Hashable {
    public let samples: String?
    public let value: String?
}

public struct ColumnOverrideMatchedColumn: Decodable, Sendable, Hashable {
    public let columnName: String?
    public let fileHeader: String?
    public let currentValue: String?
    public let newValue: String?
    public let newModifiers: [ColumnOverrideModifier]?
}

public struct ColumnOverrideNewColumn: Decodable, Sendable, Hashable {
    public let fileHeader: String?
    public let newValue: String?
    public let newModifiers: [ColumnOverrideModifier]?
    public let warning: String?
}

public struct ColumnOverridePreview: Decodable, Sendable {
    public let columnsMatched: [ColumnOverrideMatchedColumn]
    public let columnsToAdd: [ColumnOverrideNewColumn]
    public let warnings: [String]
    public let sampleCountMismatch: Bool?
    public let fileRowCount: Int?

    private enum CodingKeys: String, CodingKey {
        case columnsMatched, columnsToAdd, warnings, sampleCountMismatch, fileRowCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        columnsMatched = try container.decodeIfPresent([ColumnOverrideMatchedColumn].self, forKey: .columnsMatched) ?? []
        columnsToAdd = try container.decodeIfPresent([ColumnOverrideNewColumn].self, forKey: .columnsToAdd) ?? []
        warnings = try container.decodeIfPresent([String].self, forKey: .warnings) ?? []
        sampleCountMismatch = try container.decodeIfPresent(Bool.self, forKey: .sampleCountMismatch)
        fileRowCount = try container.decodeIfPresent(Int.self, forKey: .fileRowCount)
    }
}

public struct ColumnOverrideCommitResult: Decodable, Sendable {
    public let message: String?
    public let columnsUpdated: Int?
    public let columnsAdded: Int?
    public let warnings: [String]?
}

public enum ColumnOverrideAlgorithm: String, CaseIterable, Sendable, Identifiable {
    case name
    case position
    case none

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .name: return "Match by column name"
        case .position: return "Match by position"
        case .none: return "Map nothing (choose each column)"
        }
    }
}

public enum ColumnOverrideChoice: Hashable, Sendable {
    case existing(Int64)
    case createNew
    case ignore
}

public struct ColumnOverrideMapping: Sendable {
    public let headers: [ColumnOverrideFileHeader]
    public let tableColumns: [ColumnOverrideTableColumn]
    public private(set) var choices: [Int: ColumnOverrideChoice]

    public init(headers: [ColumnOverrideFileHeader], tableColumns: [ColumnOverrideTableColumn], choices: [Int: ColumnOverrideChoice]) {
        self.headers = headers
        self.tableColumns = tableColumns
        self.choices = choices
    }

    public init(suggestion: ColumnOverrideSuggestion) {
        let known = Set(suggestion.tableColumns.map(\.columnId))
        var choices: [Int: ColumnOverrideChoice] = [:]
        for header in suggestion.fileHeaders {
            guard let entry = suggestion.suggestedMapping.first(where: { $0.fileColIndex == header.fileColIndex }) else {
                choices[header.fileColIndex] = .ignore
                continue
            }
            if let columnId = entry.columnId {
                choices[header.fileColIndex] = known.contains(columnId) ? .existing(columnId) : .ignore
            } else {
                choices[header.fileColIndex] = .createNew
            }
        }
        self.init(headers: suggestion.fileHeaders, tableColumns: suggestion.tableColumns, choices: choices)
    }

    public func choice(for fileColIndex: Int) -> ColumnOverrideChoice {
        choices[fileColIndex] ?? .ignore
    }

    public var mappedCount: Int { choices.values.filter { $0 != .ignore }.count }

    public var newColumnCount: Int { choices.values.filter { $0 == .createNew }.count }

    public func with(_ fileColIndex: Int, _ choice: ColumnOverrideChoice) -> ColumnOverrideMapping {
        var copy = self
        if case .existing = choice {
            for (index, existing) in copy.choices where existing == choice && index != fileColIndex {
                copy.choices[index] = .ignore
            }
        }
        copy.choices[fileColIndex] = choice
        return copy
    }

    public func label(for choice: ColumnOverrideChoice) -> String {
        switch choice {
        case .existing(let columnId): return tableColumns.first { $0.columnId == columnId }?.columnName ?? "Column \(columnId)"
        case .createNew: return "Create new column"
        case .ignore: return "Ignore"
        }
    }

    public func wireJSON() -> String {
        let entries: [String] = headers.compactMap { header in
            switch choice(for: header.fileColIndex) {
            case .existing(let columnId): return "{\"fileColIndex\":\(header.fileColIndex),\"columnId\":\(columnId)}"
            case .createNew: return "{\"fileColIndex\":\(header.fileColIndex),\"columnId\":null}"
            case .ignore: return nil
            }
        }
        return "[" + entries.joined(separator: ",") + "]"
    }
}

public struct ColumnOverrideOptions: Sendable, Equatable {
    public var updateValue = true
    public var updateModifiers = true
    public var normalizeOntology = true

    public init() {}
}
