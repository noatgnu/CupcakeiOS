import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData

public actor MetadataColumnSyncService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?
    private let store: MetadataColumnStore

    public init(
        modelContainer: ModelContainer,
        apiClient: APIClient,
        deviceToken: @escaping @Sendable () -> String?
    ) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
        self.store = MetadataColumnStore(modelContainer: modelContainer)
    }

    @discardableResult
    public func updateColumnValue(
        columnServerID: Int64,
        value: String,
        sampleIndices: [Int]? = nil,
        valueType: ColumnValueUpdateType = .default
    ) async throws -> MetadataColumnDTO {
        guard let token = deviceToken() else {
            throw MetadataColumnSyncError.noDeviceToken
        }
        let response: UpdateColumnValueResponse = try await apiClient.send(
            "metadata-columns/\(columnServerID)/update_column_value/",
            method: .post,
            body: UpdateColumnValueRequest(value: value, sampleIndices: sampleIndices, valueType: valueType),
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.updateSingle(response.column)
        return response.column
    }

    public func applyLocalValueUpdate(
        columnServerID: Int64,
        value: String,
        sampleIndices: [Int]? = nil,
        valueType: ColumnValueUpdateType = .default
    ) async throws {
        try await store.applyLocalValueUpdate(
            columnServerID: columnServerID,
            value: value,
            sampleIndices: sampleIndices,
            valueType: valueType
        )
    }

    public func syncQueuedColumnValueUpdate(payload: UpdateMetadataColumnValuePayload) async throws {
        if payload.columnServerID < 0 {
            throw SyncDependencyError.parentNotSynced
        }
        let valueType = ColumnValueUpdateType(rawValue: payload.valueType) ?? .default
        _ = try await updateColumnValue(
            columnServerID: payload.columnServerID,
            value: payload.value,
            sampleIndices: payload.sampleIndices,
            valueType: valueType
        )
    }

    public func createLocalColumn(tableServerID: Int64, columnData: AddColumnDataRequest) async throws -> Int64 {
        try await store.insertLocalColumn(tableServerID: tableServerID, columnData: columnData)
    }

    public func syncQueuedAddColumn(payload: AddMetadataColumnPayload) async throws -> Int64 {
        let localValue: String?
        if let localColumnServerID = payload.localColumnServerID {
            localValue = try await store.currentValue(columnServerID: localColumnServerID) ?? payload.value
        } else {
            localValue = payload.value
        }
        let dto = try await addColumn(
            tableServerID: payload.tableServerID,
            columnData: AddColumnDataRequest(
                name: payload.name,
                type: payload.type,
                ontologyType: payload.ontologyType,
                value: localValue
            )
        )
        try await store.replaceLocalColumn(localServerID: payload.localColumnServerID, tableServerID: payload.tableServerID, with: dto)
        return dto.id
    }

    public func fetchOntologySuggestions(columnServerID: Int64, search: String, limit: Int = 10, matchType: OntologyMatchType = .contains) async throws -> [OntologySuggestionDTO] {
        guard let token = deviceToken(), search.count >= 2 else { return [] }
        let authorization = "DeviceToken \(token)"
        let searchType = matchType == .contains ? "icontains" : "istartswith"
        let response: OntologySuggestionsResponse = try await apiClient.get(
            "metadata-columns/ontology_suggestions/",
            query: [
                URLQueryItem(name: "column_id", value: String(columnServerID)),
                URLQueryItem(name: "search", value: search),
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "search_type", value: searchType),
            ],
            authorizationHeader: authorization
        )
        return response.suggestions
    }

    public func fetchOntologySuggestions(ontologyType: String, customFilters: [String: [String: String]]?, search: String, limit: Int = 10, match: String = "contains") async throws -> [OntologySuggestionDTO] {
        guard let token = deviceToken(), search.count >= 2 else { return [] }
        let authorization = "DeviceToken \(token)"
        var query = [
            URLQueryItem(name: "q", value: search),
            URLQueryItem(name: "type", value: ontologyType),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "match", value: match),
        ]
        if let customFilters, let data = try? JSONEncoder().encode(customFilters), let json = String(data: data, encoding: .utf8) {
            query.append(URLQueryItem(name: "custom_filters", value: json))
        }
        let response: OntologySuggestionsResponse = try await apiClient.get(
            "ontology/search/suggest/",
            query: query,
            authorizationHeader: authorization
        )
        return response.suggestions
    }

    @discardableResult
    public func addColumn(tableServerID: Int64, columnData: AddColumnDataRequest) async throws -> MetadataColumnDTO {
        guard let token = deviceToken() else {
            throw MetadataColumnSyncError.noDeviceToken
        }
        let response: AddColumnWithAutoReorderResponse = try await apiClient.send(
            "metadata-tables/\(tableServerID)/add_column_with_auto_reorder/",
            method: .post,
            body: AddColumnWithAutoReorderRequest(columnData: columnData),
            authorizationHeader: "DeviceToken \(token)"
        )
        try? await store.upsertSingle(response.column, tableServerID: tableServerID)
        return response.column
    }

    public func removeColumn(tableServerID: Int64, columnServerID: Int64) async throws {
        guard let token = deviceToken() else {
            throw MetadataColumnSyncError.noDeviceToken
        }
        let _: RemoveColumnResponse = try await apiClient.send(
            "metadata-tables/\(tableServerID)/remove_column/",
            method: .post,
            body: RemoveColumnRequest(columnId: columnServerID),
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    @discardableResult
    public func bulkUpdateSampleValues(columnServerID: Int64, updates: [BulkUpdateSampleValueEntry]) async throws -> BulkUpdateSampleValuesResponse {
        guard let token = deviceToken() else {
            throw MetadataColumnSyncError.noDeviceToken
        }
        return try await apiClient.send(
            "metadata-columns/\(columnServerID)/bulk_update_sample_values/",
            method: .post,
            body: BulkUpdateSampleValuesRequest(updates: updates),
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    @discardableResult
    public func replaceValue(columnServerID: Int64, oldValue: String, newValue: String, updatePools: Bool = true) async throws -> ReplaceColumnValueResponse {
        guard let token = deviceToken() else {
            throw MetadataColumnSyncError.noDeviceToken
        }
        return try await apiClient.send(
            "metadata-columns/\(columnServerID)/replace_value/",
            method: .post,
            body: ReplaceColumnValueRequest(oldValue: oldValue, newValue: newValue, updatePools: updatePools),
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    @discardableResult
    public func updateColumn(columnServerID: Int64, request: UpdateMetadataColumnRequest) async throws -> MetadataColumnDTO {
        guard let token = deviceToken() else {
            throw MetadataColumnSyncError.noDeviceToken
        }
        let dto: MetadataColumnDTO = try await apiClient.send(
            "metadata-columns/\(columnServerID)/",
            method: .patch,
            body: request,
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.updateSingle(dto)
        return dto
    }
}

public enum MetadataColumnSyncError: Error {
    case noDeviceToken
}

@ModelActor
actor MetadataColumnStore {
    func updateSingle(_ dto: MetadataColumnDTO) throws {
        let columnServerID = dto.id
        guard let column = try modelContext.fetch(
            FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.serverID == columnServerID })
        ).first else { return }
        column.value = dto.value
        column.notApplicable = dto.notApplicable
        column.notAvailable = dto.notAvailable
        column.modifiers = dto.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) }
        try modelContext.save()
    }

    func upsertSingle(_ dto: MetadataColumnDTO, tableServerID: Int64) throws {
        let columnServerID = dto.id
        if let existing = try modelContext.fetch(
            FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.serverID == columnServerID })
        ).first {
            existing.metadataTableServerID = tableServerID
            existing.name = dto.name
            existing.displayName = dto.displayName
            existing.type = dto.type
            existing.columnPosition = dto.columnPosition ?? existing.columnPosition
            existing.value = dto.value
            existing.notApplicable = dto.notApplicable
            existing.notAvailable = dto.notAvailable
            existing.mandatory = dto.mandatory
            existing.hidden = dto.hidden
            existing.readonly = dto.readonly
            existing.ontologyType = dto.ontologyType
            existing.staffOnly = dto.staffOnly
            existing.modifiers = dto.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) }
        } else {
            modelContext.insert(CachedMetadataColumn(
                serverID: dto.id,
                metadataTableServerID: tableServerID,
                name: dto.name,
                displayName: dto.displayName,
                type: dto.type,
                columnPosition: dto.columnPosition ?? 0,
                value: dto.value,
                notApplicable: dto.notApplicable,
                notAvailable: dto.notAvailable,
                mandatory: dto.mandatory,
                hidden: dto.hidden,
                readonly: dto.readonly,
                ontologyType: dto.ontologyType,
                staffOnly: dto.staffOnly,
                modifiers: dto.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) }
            ))
        }
        try modelContext.save()
    }

    func insertLocalColumn(tableServerID: Int64, columnData: AddColumnDataRequest) throws -> Int64 {
        let allColumns = try modelContext.fetch(FetchDescriptor<CachedMetadataColumn>())
        let minServerID = allColumns.map(\.serverID).min() ?? 0
        let tempServerID = min(minServerID, 0) - 1
        let maxPosition = allColumns
            .filter { $0.metadataTableServerID == tableServerID }
            .map(\.columnPosition)
            .max() ?? -1
        modelContext.insert(CachedMetadataColumn(
            serverID: tempServerID,
            metadataTableServerID: tableServerID,
            name: columnData.name,
            displayName: columnData.name,
            type: columnData.type,
            columnPosition: maxPosition + 1,
            value: columnData.value,
            ontologyType: columnData.ontologyType
        ))
        try modelContext.save()
        return tempServerID
    }

    func currentValue(columnServerID: Int64) throws -> String? {
        try modelContext.fetch(
            FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.serverID == columnServerID })
        ).first?.value
    }

    func replaceLocalColumn(localServerID: Int64?, tableServerID: Int64, with dto: MetadataColumnDTO) throws {
        if let localServerID {
            let matches = try modelContext.fetch(
                FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.serverID == localServerID })
            )
            for match in matches {
                modelContext.delete(match)
            }
        }
        try upsertSingle(dto, tableServerID: tableServerID)
    }

    func applyLocalValueUpdate(
        columnServerID: Int64,
        value: String,
        sampleIndices: [Int]?,
        valueType: ColumnValueUpdateType
    ) throws {
        guard let column = try modelContext.fetch(
            FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.serverID == columnServerID })
        ).first else { return }
        if valueType == .sampleSpecific, let sampleIndices, !sampleIndices.isEmpty {
            let targetSet = Set(sampleIndices)
            var updatedModifiers: [MetadataColumnModifier] = []
            for modifier in column.modifiers {
                let remaining = Self.parseSampleIndices(modifier.samples).filter { !targetSet.contains($0) }
                if !remaining.isEmpty {
                    updatedModifiers.append(MetadataColumnModifier(
                        samples: remaining.map(String.init).joined(separator: ","),
                        value: modifier.value
                    ))
                }
            }
            let sortedTargets = Array(targetSet).sorted()
            updatedModifiers.append(MetadataColumnModifier(
                samples: sortedTargets.map(String.init).joined(separator: ","),
                value: value
            ))
            column.modifiers = updatedModifiers
        } else {
            column.value = value
            let lower = value.lowercased()
            column.notApplicable = lower == "not applicable"
            column.notAvailable = lower == "not available"
        }
        try modelContext.save()
    }

    private static func parseSampleIndices(_ text: String) -> [Int] {
        var result: Set<Int> = []
        for rawPart in text.split(separator: ",") {
            let part = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
            if part.contains("-") {
                let bounds = part.split(separator: "-").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                if bounds.count == 2, let start = Int(bounds[0]), let end = Int(bounds[1]), start <= end {
                    for index in start...end {
                        result.insert(index)
                    }
                }
            } else if let value = Int(part) {
                result.insert(value)
            }
        }
        return result.sorted()
    }
}
