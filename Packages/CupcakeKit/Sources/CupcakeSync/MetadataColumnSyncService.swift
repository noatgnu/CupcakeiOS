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
        valueType: ColumnValueUpdateType = .default,
        expectedUpdatedAt: String? = nil
    ) async throws -> MetadataColumnDTO {
        guard let token = deviceToken() else {
            throw MetadataColumnSyncError.noDeviceToken
        }
        let response: UpdateColumnValueResponse = try await apiClient.send(
            "metadata-columns/\(columnServerID)/update_column_value/",
            method: .post,
            body: UpdateColumnValueRequest(
                value: value,
                sampleIndices: sampleIndices,
                valueType: valueType,
                expectedUpdatedAt: expectedUpdatedAt
            ),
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

    public func applyLocalBulkSampleValueUpdates(
        columnServerID: Int64,
        updates: [BulkSampleValueUpdate]
    ) async throws {
        try await store.applyLocalBulkSampleValueUpdates(
            columnServerID: columnServerID,
            updates: updates
        )
    }

    @discardableResult
    public func syncQueuedColumnValueUpdate(payload: UpdateMetadataColumnValuePayload) async throws -> String? {
        if payload.columnServerID < 0 {
            throw SyncDependencyError.parentNotSynced
        }
        let valueType = ColumnValueUpdateType(rawValue: payload.valueType) ?? .default
        return try await updateColumnValue(
            columnServerID: payload.columnServerID,
            value: payload.value,
            sampleIndices: payload.sampleIndices,
            valueType: valueType,
            expectedUpdatedAt: payload.expectedUpdatedAt
        ).updatedAt
    }

    @discardableResult
    public func syncQueuedBulkColumnValues(payload: BulkUpdateMetadataColumnValuesPayload) async throws -> String? {
        if payload.columnServerID < 0 {
            throw SyncDependencyError.parentNotSynced
        }
        let entries = payload.updates.map { BulkUpdateSampleValueEntry(sampleIndex: $0.sampleIndex, value: $0.value) }
        return try await bulkUpdateSampleValues(
            columnServerID: payload.columnServerID,
            updates: entries,
            expectedUpdatedAt: payload.expectedUpdatedAt
        ).column.updatedAt
    }

    public func refreshTableColumnsFromServer(tableServerID: Int64) async throws {
        guard let token = deviceToken() else {
            throw MetadataColumnSyncError.noDeviceToken
        }
        let detail: MetadataTableDTO = try await apiClient.get(
            "metadata-tables/\(tableServerID)/",
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.replaceTableColumns(tableServerID: tableServerID, columns: detail.columns)
    }

    public func refreshColumnFromServer(columnServerID: Int64) async throws -> MetadataColumnDTO {
        guard let token = deviceToken() else {
            throw MetadataColumnSyncError.noDeviceToken
        }
        let dto: MetadataColumnDTO = try await apiClient.get(
            "metadata-columns/\(columnServerID)/",
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.updateSingle(dto)
        return dto
    }

    public func cachedTableServerID(forColumnServerID columnServerID: Int64) async throws -> Int64? {
        try await store.tableServerID(forColumnServerID: columnServerID)
    }

    public func cachedUpdatedAt(forColumnServerID columnServerID: Int64) async throws -> String? {
        try await store.updatedAt(forColumnServerID: columnServerID)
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
    public func bulkUpdateSampleValues(
        columnServerID: Int64,
        updates: [BulkUpdateSampleValueEntry],
        expectedUpdatedAt: String? = nil
    ) async throws -> BulkUpdateSampleValuesResponse {
        guard let token = deviceToken() else {
            throw MetadataColumnSyncError.noDeviceToken
        }
        let response: BulkUpdateSampleValuesResponse = try await apiClient.send(
            "metadata-columns/\(columnServerID)/bulk_update_sample_values/",
            method: .post,
            body: BulkUpdateSampleValuesRequest(updates: updates, expectedUpdatedAt: expectedUpdatedAt),
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.updateSingle(response.column)
        return response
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
        column.updatedAt = dto.updatedAt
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
            existing.ontologyOptions = dto.ontologyOptions
            existing.possibleDefaultValues = dto.possibleDefaultValues
            existing.validatorsJSON = dto.validatorsJSON
            existing.inputType = dto.inputType
            existing.units = dto.units
            existing.customValidationRulesJSON = dto.customValidationRulesJSON
            existing.staffOnly = dto.staffOnly
            existing.modifiers = dto.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) }
            existing.updatedAt = dto.updatedAt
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
                modifiers: dto.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) },
                updatedAt: dto.updatedAt,
                ontologyOptions: dto.ontologyOptions,
                possibleDefaultValues: dto.possibleDefaultValues,
                validatorsJSON: dto.validatorsJSON,
                inputType: dto.inputType,
                units: dto.units,
                customValidationRulesJSON: dto.customValidationRulesJSON
            ))
        }
        try modelContext.save()
    }

    func replaceTableColumns(tableServerID: Int64, columns: [MetadataColumnDTO]) throws {
        let serverIDs = Set(columns.map(\.id))
        let existing = try modelContext.fetch(
            FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.metadataTableServerID == tableServerID })
        )
        for column in existing where column.serverID > 0 && !serverIDs.contains(column.serverID) {
            modelContext.delete(column)
        }
        for dto in columns {
            try upsertSingle(dto, tableServerID: tableServerID)
        }
        try modelContext.save()
    }

    func tableServerID(forColumnServerID columnServerID: Int64) throws -> Int64? {
        try modelContext.fetch(
            FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.serverID == columnServerID })
        ).first?.metadataTableServerID
    }

    func updatedAt(forColumnServerID columnServerID: Int64) throws -> String? {
        try modelContext.fetch(
            FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.serverID == columnServerID })
        ).first?.updatedAt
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
            let updates = sampleIndices.map { BulkSampleValueUpdate(sampleIndex: $0, value: value) }
            column.modifiers = Self.applyingSampleUpdates(updates, to: column.modifiers)
        } else {
            column.value = value
            if valueType == .replaceAll {
                column.modifiers = []
            }
            let lower = value.lowercased()
            column.notApplicable = lower == "not applicable"
            column.notAvailable = lower == "not available"
        }
        try modelContext.save()
    }

    func applyLocalBulkSampleValueUpdates(
        columnServerID: Int64,
        updates: [BulkSampleValueUpdate]
    ) throws {
        guard !updates.isEmpty,
              let column = try modelContext.fetch(
                  FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.serverID == columnServerID })
              ).first else { return }
        column.modifiers = Self.applyingSampleUpdates(updates, to: column.modifiers)
        try modelContext.save()
    }

    static func applyingSampleUpdates(
        _ updates: [BulkSampleValueUpdate],
        to existingModifiers: [MetadataColumnModifier]
    ) -> [MetadataColumnModifier] {
        var latestBySample: [Int: String] = [:]
        var orderedValues: [String] = []
        for modifier in existingModifiers {
            for sample in parseSampleIndices(modifier.samples) {
                latestBySample[sample] = modifier.value
            }
            if !orderedValues.contains(modifier.value) {
                orderedValues.append(modifier.value)
            }
        }
        for update in updates {
            latestBySample[update.sampleIndex] = update.value
            if !orderedValues.contains(update.value) {
                orderedValues.append(update.value)
            }
        }
        var grouped: [String: [Int]] = [:]
        for (sample, val) in latestBySample {
            grouped[val, default: []].append(sample)
        }
        var result: [MetadataColumnModifier] = []
        for val in orderedValues {
            guard let samples = grouped[val], !samples.isEmpty else { continue }
            result.append(MetadataColumnModifier(
                samples: formatSampleIndices(samples),
                value: val
            ))
        }
        return result
    }

    private static func formatSampleIndices(_ indices: [Int]) -> String {
        let sorted = Array(Set(indices)).sorted()
        guard !sorted.isEmpty else { return "" }
        var segments: [String] = []
        var rangeStart = sorted[0]
        var rangeEnd = sorted[0]
        for value in sorted.dropFirst() {
            if value == rangeEnd + 1 {
                rangeEnd = value
            } else {
                segments.append(rangeStart == rangeEnd ? "\(rangeStart)" : "\(rangeStart)-\(rangeEnd)")
                rangeStart = value
                rangeEnd = value
            }
        }
        segments.append(rangeStart == rangeEnd ? "\(rangeStart)" : "\(rangeStart)-\(rangeEnd)")
        return segments.joined(separator: ",")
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
