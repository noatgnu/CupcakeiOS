import Foundation

public struct InstrumentJobDTO: Decodable, Sendable {
    public let id: Int64
    public let jobName: String?
    public let jobType: String
    public let status: String
    public let project: Int64?
    public let instrument: Int64?
    public let submittedAt: String?
    public let completedAt: String?
    public let metadataTable: Int64?
    public let labGroup: Int64?
    public let staff: [Int64]
    public let staffUsernames: [String]
    public let canEditStaffOnlyColumns: Bool
    public let funder: String?
    public let costCenter: String?
    public let createdAt: String?
    public let updatedAt: String?
    public let user: Int64?
    public let userUsername: String?

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int64.self, forKey: .id)
        jobName = try container.decodeIfPresent(String.self, forKey: .jobName)
        jobType = try container.decode(String.self, forKey: .jobType)
        status = try container.decode(String.self, forKey: .status)
        project = try container.decodeIfPresent(Int64.self, forKey: .project)
        instrument = try container.decodeIfPresent(Int64.self, forKey: .instrument)
        submittedAt = try container.decodeIfPresent(String.self, forKey: .submittedAt)
        completedAt = try container.decodeIfPresent(String.self, forKey: .completedAt)
        metadataTable = try container.decodeIfPresent(Int64.self, forKey: .metadataTable)
        labGroup = try container.decodeIfPresent(Int64.self, forKey: .labGroup)
        staff = try container.decodeIfPresent([Int64].self, forKey: .staff) ?? []
        staffUsernames = try container.decodeIfPresent([String].self, forKey: .staffUsernames) ?? []
        canEditStaffOnlyColumns = try container.decodeIfPresent(Bool.self, forKey: .canEditStaffOnlyColumns) ?? false
        funder = try container.decodeIfPresent(String.self, forKey: .funder)
        costCenter = try container.decodeIfPresent(String.self, forKey: .costCenter)
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
        user = try container.decodeIfPresent(Int64.self, forKey: .user)
        userUsername = try container.decodeIfPresent(String.self, forKey: .userUsername)
    }

    private enum CodingKeys: String, CodingKey {
        case id, jobName, jobType, status, project, instrument, submittedAt, completedAt
        case metadataTable, labGroup, staff, staffUsernames, canEditStaffOnlyColumns
        case funder, costCenter, createdAt, updatedAt, user, userUsername
    }
}

public struct UpdateInstrumentJobFunderCostCenterRequest: Encodable, Sendable {
    public var funder: String?
    public var costCenter: String?

    public init(funder: String?, costCenter: String?) {
        self.funder = funder
        self.costCenter = costCenter
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(funder, forKey: .funder)
        try container.encode(costCenter, forKey: .costCenter)
    }

    private enum CodingKeys: String, CodingKey {
        case funder, costCenter
    }
}

public struct UpdateInstrumentJobProjectRequest: Encodable, Sendable {
    public let project: Int64?

    public init(project: Int64?) {
        self.project = project
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(project, forKey: .project)
    }

    private enum CodingKeys: String, CodingKey {
        case project
    }
}

public struct UpdateInstrumentJobLabGroupRequest: Encodable, Sendable {
    public var labGroup: Int64

    public init(labGroup: Int64) {
        self.labGroup = labGroup
    }
}

public struct UpdateInstrumentJobInstrumentRequest: Encodable, Sendable {
    public var instrument: Int64

    public init(instrument: Int64) {
        self.instrument = instrument
    }
}

public struct UpdateInstrumentJobStaffRequest: Encodable, Sendable {
    public var staff: [Int64]

    public init(staff: [Int64]) {
        self.staff = staff
    }
}

public struct CreateInstrumentJobRequest: Encodable, Sendable {
    public var jobType: String
    public var jobName: String?
    public var project: Int64?

    public init(jobType: String = "analysis", jobName: String?, project: Int64?) {
        self.jobType = jobType
        self.jobName = jobName
        self.project = project
    }
}

public struct ProjectColumnValuesResponse: Decodable, Sendable {
    public let values: [String]
    public let sessionAnnotationValues: [String]?

    public init(values: [String], sessionAnnotationValues: [String]? = nil) {
        self.values = values
        self.sessionAnnotationValues = sessionAnnotationValues
    }
}

public struct InstrumentJobDetailsDTO: Decodable, Sendable {
    public let id: Int64
    public let jobName: String?
    public let sampleNumber: Int?
    public let searchEngine: String?
    public let searchEngineVersion: String?
    public let method: String?
    public let location: String?
    public let canEdit: Bool

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int64.self, forKey: .id)
        jobName = try container.decodeIfPresent(String.self, forKey: .jobName)
        sampleNumber = try container.decodeIfPresent(Int.self, forKey: .sampleNumber)
        searchEngine = try container.decodeIfPresent(String.self, forKey: .searchEngine)
        searchEngineVersion = try container.decodeIfPresent(String.self, forKey: .searchEngineVersion)
        method = try container.decodeIfPresent(String.self, forKey: .method)
        location = try container.decodeIfPresent(String.self, forKey: .location)
        canEdit = try container.decodeIfPresent(Bool.self, forKey: .canEdit) ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case id, jobName, sampleNumber, searchEngine, searchEngineVersion, method, location, canEdit
    }
}

public struct UpdateInstrumentJobDetailsRequest: Encodable, Sendable, Equatable {
    public var jobName: String
    public var sampleNumber: Int
    public var searchEngine: String?
    public var searchEngineVersion: String?
    public var method: String?
    public var location: String?

    public init(jobName: String, sampleNumber: Int, searchEngine: String?, searchEngineVersion: String?, method: String?, location: String?) {
        self.jobName = jobName
        self.sampleNumber = sampleNumber
        self.searchEngine = searchEngine
        self.searchEngineVersion = searchEngineVersion
        self.method = method
        self.location = location
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(jobName, forKey: .jobName)
        try container.encode(sampleNumber, forKey: .sampleNumber)
        try container.encode(searchEngine, forKey: .searchEngine)
        try container.encode(searchEngineVersion, forKey: .searchEngineVersion)
        try container.encode(method, forKey: .method)
        try container.encode(location, forKey: .location)
    }

    private enum CodingKeys: String, CodingKey {
        case jobName, sampleNumber, searchEngine, searchEngineVersion, method, location
    }
}

public struct JobAutocompleteFields: Sendable, Equatable {
    public let funders: [String]
    public let costCenters: [String]
    public let searchEngines: [String: [String]]

    public init(funders: [String] = [], costCenters: [String] = [], searchEngines: [String: [String]] = [:]) {
        self.funders = funders
        self.costCenters = costCenters
        self.searchEngines = searchEngines
    }

    public static func decode(from data: Data) throws -> JobAutocompleteFields {
        let raw = try JSONDecoder().decode(Raw.self, from: data)
        return JobAutocompleteFields(
            funders: raw.funders ?? [],
            costCenters: raw.costCenters ?? [],
            searchEngines: raw.searchEngines ?? [:]
        )
    }

    public var searchEngineNames: [String] {
        searchEngines.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public func versions(for searchEngine: String) -> [String] {
        let trimmed = searchEngine.trimmingCharacters(in: .whitespacesAndNewlines)
        return searchEngines.first { $0.key.caseInsensitiveCompare(trimmed) == .orderedSame }?.value ?? []
    }

    private struct Raw: Decodable {
        let funders: [String]?
        let costCenters: [String]?
        let searchEngines: [String: [String]]?

        enum CodingKeys: String, CodingKey {
            case funders
            case costCenters = "cost_centers"
            case searchEngines = "search_engines"
        }
    }
}
