import Foundation

public enum AnyJSONValue: Codable, Sendable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([AnyJSONValue])
    case object([String: AnyJSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let boolValue = try? container.decode(Bool.self) {
            self = .bool(boolValue)
        } else if let doubleValue = try? container.decode(Double.self) {
            self = .number(doubleValue)
        } else if let stringValue = try? container.decode(String.self) {
            self = .string(stringValue)
        } else if let arrayValue = try? container.decode([AnyJSONValue].self) {
            self = .array(arrayValue)
        } else if let objectValue = try? container.decode([String: AnyJSONValue].self) {
            self = .object(objectValue)
        } else {
            self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let v): try container.encode(v)
        case .number(let v): try container.encode(v)
        case .bool(let v): try container.encode(v)
        case .array(let v): try container.encode(v)
        case .object(let v): try container.encode(v)
        case .null: try container.encodeNil()
        }
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }
}

public struct MetadataColumnModifierDTO: Codable, Sendable {
    public let samples: String
    public let value: String

    public init(samples: String, value: String) {
        self.samples = samples
        self.value = value
    }
}

public struct MetadataColumnDTO: Decodable, Sendable, Identifiable {
    public let id: Int64
    public let name: String
    public let displayName: String?
    public let type: String
    public let columnPosition: Int?
    public let value: String?
    public let notApplicable: Bool
    public let notAvailable: Bool
    public let mandatory: Bool
    public let hidden: Bool
    public let readonly: Bool
    public let ontologyType: String?
    public let ontologyOptions: [String]
    public let possibleDefaultValues: [String]
    public let validatorsJSON: String?
    public let inputType: String?
    public let units: [String]
    public let customValidationRulesJSON: String?
    public let staffOnly: Bool
    public let modifiers: [MetadataColumnModifierDTO]
    public let updatedAt: String?

    public init(
        id: Int64,
        name: String,
        displayName: String?,
        type: String,
        columnPosition: Int?,
        value: String?,
        notApplicable: Bool,
        notAvailable: Bool,
        mandatory: Bool,
        hidden: Bool,
        readonly: Bool,
        ontologyType: String?,
        staffOnly: Bool,
        modifiers: [MetadataColumnModifierDTO],
        updatedAt: String? = nil,
        ontologyOptions: [String] = [],
        possibleDefaultValues: [String] = [],
        validatorsJSON: String? = nil,
        inputType: String? = nil,
        units: [String] = [],
        customValidationRulesJSON: String? = nil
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
        self.hidden = hidden
        self.readonly = readonly
        self.ontologyType = ontologyType
        self.ontologyOptions = ontologyOptions
        self.possibleDefaultValues = possibleDefaultValues
        self.validatorsJSON = validatorsJSON
        self.inputType = inputType
        self.units = units
        self.customValidationRulesJSON = customValidationRulesJSON
        self.staffOnly = staffOnly
        self.modifiers = modifiers
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int64.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
        type = try container.decode(String.self, forKey: .type)
        columnPosition = try container.decodeIfPresent(Int.self, forKey: .columnPosition)
        value = try container.decodeIfPresent(String.self, forKey: .value)
        notApplicable = try container.decode(Bool.self, forKey: .notApplicable)
        notAvailable = try container.decode(Bool.self, forKey: .notAvailable)
        mandatory = try container.decode(Bool.self, forKey: .mandatory)
        hidden = try container.decode(Bool.self, forKey: .hidden)
        readonly = try container.decode(Bool.self, forKey: .readonly)
        ontologyType = try container.decodeIfPresent(String.self, forKey: .ontologyType)
        ontologyOptions = (try? container.decodeIfPresent([String].self, forKey: .ontologyOptions)) ?? []
        if let strings = try? container.decodeIfPresent([String].self, forKey: .possibleDefaultValues) {
            possibleDefaultValues = strings
        } else if let rawValues = try? container.decodeIfPresent([AnyJSONValue].self, forKey: .possibleDefaultValues) {
            possibleDefaultValues = rawValues.compactMap(\.stringValue)
        } else {
            possibleDefaultValues = []
        }
        if let rawValidators = try? container.decodeIfPresent([AnyJSONValue].self, forKey: .validators),
           !rawValidators.isEmpty,
           let encoded = try? JSONEncoder().encode(rawValidators) {
            validatorsJSON = String(data: encoded, encoding: .utf8)
        } else {
            validatorsJSON = nil
        }
        inputType = try container.decodeIfPresent(String.self, forKey: .inputType)
        units = (try? container.decodeIfPresent([String].self, forKey: .units)) ?? []
        if let rawRules = try? container.decodeIfPresent([String: AnyJSONValue].self, forKey: .customValidationRules),
           !rawRules.isEmpty,
           let encoded = try? JSONEncoder().encode(rawRules) {
            customValidationRulesJSON = String(data: encoded, encoding: .utf8)
        } else {
            customValidationRulesJSON = nil
        }
        staffOnly = try container.decode(Bool.self, forKey: .staffOnly)
        modifiers = try container.decodeIfPresent([MetadataColumnModifierDTO].self, forKey: .modifiers) ?? []
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, displayName, type, columnPosition, value, notApplicable, notAvailable
        case mandatory, hidden, readonly, ontologyType, ontologyOptions, possibleDefaultValues
        case validators, inputType, units, customValidationRules, staffOnly, modifiers, updatedAt
    }
}

public struct UpdateMetadataColumnRequest: Encodable, Sendable {
    public var name: String?
    public var type: String?
    public var columnPosition: Int?
    public var mandatory: Bool?
    public var hidden: Bool?
    public var readonly: Bool?
    public var staffOnly: Bool?
    public var ontologyType: String?

    public init(
        name: String? = nil,
        type: String? = nil,
        columnPosition: Int? = nil,
        mandatory: Bool? = nil,
        hidden: Bool? = nil,
        readonly: Bool? = nil,
        staffOnly: Bool? = nil,
        ontologyType: String? = nil
    ) {
        self.name = name
        self.type = type
        self.columnPosition = columnPosition
        self.mandatory = mandatory
        self.hidden = hidden
        self.readonly = readonly
        self.staffOnly = staffOnly
        self.ontologyType = ontologyType
    }
}

public struct MetadataTableDTO: Decodable, Sendable, Identifiable {
    public let id: Int64
    public let name: String
    public let description: String?
    public let sampleCount: Int
    public let version: String
    public let owner: Int64?
    public let ownerUsername: String?
    public let labGroup: Int64?
    public let labGroupName: String?
    public let isPublished: Bool
    public let isLocked: Bool
    public let columnCount: Int
    public let sampleRange: String?
    public let canEdit: Bool
    public let columns: [MetadataColumnDTO]
    public let shareToken: String?

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int64.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        sampleCount = try container.decode(Int.self, forKey: .sampleCount)
        version = try container.decode(String.self, forKey: .version)
        owner = try container.decodeIfPresent(Int64.self, forKey: .owner)
        ownerUsername = try container.decodeIfPresent(String.self, forKey: .ownerUsername)
        labGroup = try container.decodeIfPresent(Int64.self, forKey: .labGroup)
        labGroupName = try container.decodeIfPresent(String.self, forKey: .labGroupName)
        isPublished = try container.decode(Bool.self, forKey: .isPublished)
        isLocked = try container.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        columnCount = try container.decodeIfPresent(Int.self, forKey: .columnCount) ?? 0
        sampleRange = try container.decodeIfPresent(String.self, forKey: .sampleRange)
        canEdit = try container.decode(Bool.self, forKey: .canEdit)
        columns = try container.decode([MetadataColumnDTO].self, forKey: .columns)
        shareToken = try container.decodeIfPresent(String.self, forKey: .shareToken)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, description, sampleCount, version, owner, ownerUsername
        case labGroup, labGroupName, isPublished, isLocked, columnCount, sampleRange, canEdit, columns, shareToken
    }
}

public struct CreateMetadataFromTemplateResponse: Decodable, Sendable {
    public let message: String
    public let metadataTable: MetadataTableDTO
    public let jobId: Int64
}

public struct UpdateMetadataTableRequest: Encodable, Sendable {
    public var name: String?
    public var description: String?
    public var sampleCount: Int?
    public var sampleCountConfirmed: Bool?
    public var labGroup: Int64?
    public var isPublished: Bool?
    public var isLocked: Bool?

    public init(
        name: String? = nil,
        description: String? = nil,
        sampleCount: Int? = nil,
        sampleCountConfirmed: Bool? = nil,
        labGroup: Int64? = nil,
        isPublished: Bool? = nil,
        isLocked: Bool? = nil
    ) {
        self.name = name
        self.description = description
        self.sampleCount = sampleCount
        self.sampleCountConfirmed = sampleCountConfirmed
        self.labGroup = labGroup
        self.isPublished = isPublished
        self.isLocked = isLocked
    }
}

public struct CreateMetadataFromTemplateRequest: Encodable, Sendable {
    public var templateId: Int64
    public var sampleCount: Int?
    public var labGroupId: Int64?

    public init(templateId: Int64, sampleCount: Int? = nil, labGroupId: Int64? = nil) {
        self.templateId = templateId
        self.sampleCount = sampleCount
        self.labGroupId = labGroupId
    }
}

public enum ColumnValueUpdateType: String, Encodable, Sendable {
    case `default`
    case sampleSpecific = "sample_specific"
    case replaceAll = "replace_all"
}

public struct UpdateColumnValueRequest: Encodable, Sendable {
    public var value: String
    public var sampleIndices: [Int]?
    public var valueType: ColumnValueUpdateType
    public var expectedUpdatedAt: String?

    public init(
        value: String,
        sampleIndices: [Int]? = nil,
        valueType: ColumnValueUpdateType = .default,
        expectedUpdatedAt: String? = nil
    ) {
        self.value = value
        self.sampleIndices = sampleIndices
        self.valueType = valueType
        self.expectedUpdatedAt = expectedUpdatedAt
    }
}

public struct UpdateColumnValueResponse: Decodable, Sendable {
    public let column: MetadataColumnDTO
}

public struct UnimodFullData: Decodable, Sendable {
    public let accession: String?
    public let name: String?
    public let definition: String?
    public let deltaMonoMass: String?
    public let deltaComposition: String?
    public let specifications: [String: [String: String]]

    private enum CodingKeys: String, CodingKey {
        case accession, name, definition, deltaMonoMass, deltaComposition, specifications
    }

    public init(
        accession: String? = nil,
        name: String? = nil,
        definition: String? = nil,
        deltaMonoMass: String? = nil,
        deltaComposition: String? = nil,
        specifications: [String: [String: String]] = [:]
    ) {
        self.accession = accession
        self.name = name
        self.definition = definition
        self.deltaMonoMass = deltaMonoMass
        self.deltaComposition = deltaComposition
        self.specifications = specifications
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        accession = try container.decodeIfPresent(String.self, forKey: .accession)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        definition = try container.decodeIfPresent(String.self, forKey: .definition)
        deltaMonoMass = try container.decodeIfPresent(String.self, forKey: .deltaMonoMass)
        deltaComposition = try container.decodeIfPresent(String.self, forKey: .deltaComposition)
        specifications = try container.decodeIfPresent([String: [String: String]].self, forKey: .specifications) ?? [:]
    }
}

public struct TaxonomyFullData: Decodable, Sendable {
    public let taxId: Int?
    public let scientificName: String?
    public let commonName: String?
    public let synonyms: String?
    public let rank: String?
}

public struct SpeciesFullData: Decodable, Sendable {
    public let code: String?
    public let taxon: Int?
    public let officialName: String?
    public let commonName: String?
    public let synonym: String?
}

public struct ChEBIFullData: Decodable, Sendable {
    public let identifier: String?
    public let name: String?
    public let definition: String?
    public let synonyms: String?
    public let formula: String?
    public let mass: Double?
    public let charge: Int?
    public let inchi: String?
    public let smiles: String?
    public let parentTerms: String?
    public let roles: String?
}

public struct SubcellularLocationFullData: Decodable, Sendable {
    public let locationIdentifier: String?
    public let topologyIdentifier: String?
    public let orientationIdentifier: String?
    public let accession: String?
    public let definition: String?
    public let synonyms: String?
}

public struct OntologySuggestionDTO: Decodable, Sendable, Identifiable {
    public let id: String
    public let value: String
    public let displayName: String
    public let description: String?
    public let ontologyType: String
    public let fullData: UnimodFullData?
    public let taxonomyFullData: TaxonomyFullData?
    public let speciesFullData: SpeciesFullData?
    public let chebiFullData: ChEBIFullData?
    public let subcellularLocationFullData: SubcellularLocationFullData?

    private enum CodingKeys: String, CodingKey {
        case id, value, displayName, description, ontologyType, fullData
    }

    public init(
        id: String,
        value: String,
        displayName: String,
        description: String? = nil,
        ontologyType: String,
        fullData: UnimodFullData? = nil,
        taxonomyFullData: TaxonomyFullData? = nil,
        speciesFullData: SpeciesFullData? = nil,
        chebiFullData: ChEBIFullData? = nil,
        subcellularLocationFullData: SubcellularLocationFullData? = nil
    ) {
        self.id = id
        self.value = value
        self.displayName = displayName
        self.description = description
        self.ontologyType = ontologyType
        self.fullData = fullData
        self.taxonomyFullData = taxonomyFullData
        self.speciesFullData = speciesFullData
        self.chebiFullData = chebiFullData
        self.subcellularLocationFullData = subcellularLocationFullData
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        value = try container.decode(String.self, forKey: .value)
        displayName = try container.decode(String.self, forKey: .displayName)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        ontologyType = try container.decode(String.self, forKey: .ontologyType)
        fullData = try container.decodeIfPresent(UnimodFullData.self, forKey: .fullData)
        taxonomyFullData = try container.decodeIfPresent(TaxonomyFullData.self, forKey: .fullData)
        speciesFullData = try container.decodeIfPresent(SpeciesFullData.self, forKey: .fullData)
        chebiFullData = try container.decodeIfPresent(ChEBIFullData.self, forKey: .fullData)
        subcellularLocationFullData = try container.decodeIfPresent(SubcellularLocationFullData.self, forKey: .fullData)
    }
}

public struct OntologySuggestionsResponse: Decodable, Sendable {
    public let suggestions: [OntologySuggestionDTO]
}

public struct MetadataColumnTemplateDTO: Decodable, Sendable, Identifiable {
    public let id: Int64
    public let name: String
    public let description: String?
    public let columnName: String
    public let columnType: String
    public let ontologyType: String?
    public let defaultValue: String?
    public let defaultPosition: Int?
    public let category: String?
    public let schemaName: String?
    public let isSystemTemplate: Bool
    public let visibility: String
    public let labGroup: Int64?
    public let labGroupName: String?
    public let canEdit: Bool
    public let canDelete: Bool
    public let enableTypeahead: Bool
    public let notAvailable: Bool
    public let excelValidation: Bool
    public let tags: [String]

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int64.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        description = try container.decodeIfPresent(String.self, forKey: .description)
        columnName = try container.decode(String.self, forKey: .columnName)
        columnType = try container.decode(String.self, forKey: .columnType)
        ontologyType = try container.decodeIfPresent(String.self, forKey: .ontologyType)
        defaultValue = try container.decodeIfPresent(String.self, forKey: .defaultValue)
        defaultPosition = try container.decodeIfPresent(Int.self, forKey: .defaultPosition)
        category = try container.decodeIfPresent(String.self, forKey: .category)
        schemaName = try container.decodeIfPresent(String.self, forKey: .schemaName)
        isSystemTemplate = try container.decode(Bool.self, forKey: .isSystemTemplate)
        visibility = try container.decode(String.self, forKey: .visibility)
        labGroup = try container.decodeIfPresent(Int64.self, forKey: .labGroup)
        labGroupName = try container.decodeIfPresent(String.self, forKey: .labGroupName)
        canEdit = try container.decode(Bool.self, forKey: .canEdit)
        canDelete = try container.decode(Bool.self, forKey: .canDelete)
        enableTypeahead = try container.decodeIfPresent(Bool.self, forKey: .enableTypeahead) ?? true
        notAvailable = try container.decodeIfPresent(Bool.self, forKey: .notAvailable) ?? false
        excelValidation = try container.decodeIfPresent(Bool.self, forKey: .excelValidation) ?? true
        tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, description, columnName, columnType, ontologyType, defaultValue, defaultPosition
        case category, schemaName, isSystemTemplate, visibility, labGroup, labGroupName, canEdit, canDelete
        case enableTypeahead, notAvailable, excelValidation, tags
    }
}

public struct GroupedColumnTemplateDTO: Decodable, Sendable, Identifiable {
    public let columnName: String
    public let columnType: String
    public let schemaCount: Int
    public let schemas: [String]
    public let templateIds: [Int64]
    public let sampleTemplate: MetadataColumnTemplateDTO?

    public var id: String { columnName }
}

public struct CreateColumnTemplateRequest: Encodable, Sendable {
    public var name: String
    public var description: String?
    public var columnName: String
    public var columnType: String
    public var ontologyType: String?
    public var defaultValue: String?
    public var defaultPosition: Int?
    public var visibility: String
    public var labGroup: Int64?
    public var category: String?
    public var enableTypeahead: Bool
    public var notAvailable: Bool
    public var excelValidation: Bool
    public var tags: [String]

    public init(
        name: String,
        description: String? = nil,
        columnName: String,
        columnType: String,
        ontologyType: String? = nil,
        defaultValue: String? = nil,
        defaultPosition: Int? = nil,
        visibility: String = "private",
        labGroup: Int64? = nil,
        category: String? = nil,
        enableTypeahead: Bool = true,
        notAvailable: Bool = false,
        excelValidation: Bool = true,
        tags: [String] = []
    ) {
        self.name = name
        self.description = description
        self.columnName = columnName
        self.columnType = columnType
        self.ontologyType = ontologyType
        self.defaultValue = defaultValue
        self.defaultPosition = defaultPosition
        self.visibility = visibility
        self.labGroup = labGroup
        self.category = category
        self.enableTypeahead = enableTypeahead
        self.notAvailable = notAvailable
        self.excelValidation = excelValidation
        self.tags = tags
    }
}

public struct MetadataColumnTemplateShareDTO: Decodable, Sendable, Identifiable {
    public let id: Int64
    public let template: Int64
    public let user: Int64
    public let userUsername: String
    public let sharedBy: Int64?
    public let sharedByUsername: String?
    public let permissionLevel: String
    public let sharedAt: String?
}

public struct ShareColumnTemplateRequest: Encodable, Sendable {
    public var userId: Int64
    public var permissionLevel: String

    public init(userId: Int64, permissionLevel: String) {
        self.userId = userId
        self.permissionLevel = permissionLevel
    }
}

public struct ShareColumnTemplateResponse: Decodable, Sendable {
    public let message: String
    public let shareId: Int64
    public let user: String
    public let permissionLevel: String
}

public struct UnshareColumnTemplateRequest: Encodable, Sendable {
    public var userId: Int64

    public init(userId: Int64) {
        self.userId = userId
    }
}

public struct UnshareColumnTemplateResponse: Decodable, Sendable {
    public let message: String
}

public struct AddColumnDataRequest: Encodable, Sendable {
    public var name: String
    public var type: String
    public var ontologyType: String?
    public var value: String?

    public init(name: String, type: String, ontologyType: String? = nil, value: String? = nil) {
        self.name = name
        self.type = type
        self.ontologyType = ontologyType
        self.value = value
    }
}

public struct AddColumnWithAutoReorderRequest: Encodable, Sendable {
    public var columnData: AddColumnDataRequest

    public init(columnData: AddColumnDataRequest) {
        self.columnData = columnData
    }
}

public struct AddColumnWithAutoReorderResponse: Decodable, Sendable {
    public let message: String
    public let column: MetadataColumnDTO
}

public struct RemoveColumnRequest: Encodable, Sendable {
    public var columnId: Int64

    public init(columnId: Int64) {
        self.columnId = columnId
    }
}

public struct RemoveColumnResponse: Decodable, Sendable {
    public let message: String
}

public struct BulkUpdateSampleValueEntry: Codable, Equatable, Hashable, Sendable {
    public var sampleIndex: Int
    public var value: String

    public init(sampleIndex: Int, value: String) {
        self.sampleIndex = sampleIndex
        self.value = value
    }
}

public struct BulkUpdateSampleValuesRequest: Encodable, Sendable {
    public var updates: [BulkUpdateSampleValueEntry]
    public var expectedUpdatedAt: String?

    public init(updates: [BulkUpdateSampleValueEntry], expectedUpdatedAt: String? = nil) {
        self.updates = updates
        self.expectedUpdatedAt = expectedUpdatedAt
    }
}

public struct BulkUpdateSampleValuesResponse: Decodable, Sendable {
    public let message: String
    public let updatedCount: Int
    public let failedCount: Int
    public let column: MetadataColumnDTO
}

public struct ReplaceColumnValueRequest: Encodable, Sendable {
    public var oldValue: String
    public var newValue: String
    public var updatePools: Bool

    public init(oldValue: String, newValue: String, updatePools: Bool = true) {
        self.oldValue = oldValue
        self.newValue = newValue
        self.updatePools = updatePools
    }
}

public struct ReplaceColumnValueResponse: Decodable, Sendable {
    public let message: String
    public let oldValue: String
    public let newValue: String
    public let defaultValueUpdated: Bool
    public let modifiersMerged: Int
    public let modifiersDeleted: Int
    public let samplesRevertedToDefault: Int
    public let poolColumnsUpdated: Int
}

public struct AutofillVariationSpec: Encodable, Sendable {
    public var columnId: Int64
    public var type: String
    public var start: Int?
    public var end: Int?
    public var step: Int?
    public var values: [String]?
    public var pattern: String?
    public var count: Int?

    public static func range(columnId: Int64, start: Int, end: Int, step: Int = 1) -> AutofillVariationSpec {
        AutofillVariationSpec(columnId: columnId, type: "range", start: start, end: end, step: step, values: nil, pattern: nil, count: nil)
    }

    public static func list(columnId: Int64, values: [String]) -> AutofillVariationSpec {
        AutofillVariationSpec(columnId: columnId, type: "list", start: nil, end: nil, step: nil, values: values, pattern: nil, count: nil)
    }

    public static func pattern(columnId: Int64, pattern: String, count: Int) -> AutofillVariationSpec {
        AutofillVariationSpec(columnId: columnId, type: "pattern", start: nil, end: nil, step: nil, values: nil, pattern: pattern, count: count)
    }
}

public enum AutofillFillStrategy: String, Sendable, CaseIterable {
    case cartesianProduct = "cartesian_product"
    case sequential
    case interleaved

    public var displayName: String {
        switch self {
        case .cartesianProduct: return "Cartesian Product"
        case .sequential: return "Sequential"
        case .interleaved: return "Interleaved"
        }
    }
}

public struct AdvancedAutofillRequest: Sendable {
    public var templateSamples: [Int]
    public var targetSampleCount: Int
    public var variations: [AutofillVariationSpec]
    public var fillStrategy: AutofillFillStrategy

    public init(templateSamples: [Int], targetSampleCount: Int, variations: [AutofillVariationSpec], fillStrategy: AutofillFillStrategy) {
        self.templateSamples = templateSamples
        self.targetSampleCount = targetSampleCount
        self.variations = variations
        self.fillStrategy = fillStrategy
    }

    public var rawJSON: [String: Any] {
        [
            "template_samples": templateSamples,
            "target_sample_count": targetSampleCount,
            "fill_strategy": fillStrategy.rawValue,
            "variations": variations.map { variation -> [String: Any] in
                var dict: [String: Any] = ["column_id": variation.columnId, "type": variation.type]
                if let start = variation.start { dict["start"] = start }
                if let end = variation.end { dict["end"] = end }
                if let step = variation.step { dict["step"] = step }
                if let values = variation.values { dict["values"] = values }
                if let pattern = variation.pattern { dict["pattern"] = pattern }
                if let count = variation.count { dict["count"] = count }
                return dict
            },
        ]
    }
}

public struct AdvancedAutofillResponse: Decodable, Sendable {
    public let status: String?
    public let samplesModified: Int?
    public let columnsModified: Int?
    public let variationsCombinations: Int?
    public let strategy: String?
}

public struct ShareTokenResponse: Decodable, Sendable {
    public let shareToken: String
}

public struct RemoveSamplesRequest: Encodable, Sendable {
    public let sampleIndices: [Int]

    public init(sampleIndices: [Int]) {
        self.sampleIndices = sampleIndices
    }
}

public struct SamplesRemovedResponse: Decodable, Sendable {
    public let oldSampleCount: Int
    public let newSampleCount: Int
    public let removed: [Int]
}
