import CupcakeNetworking
import Foundation

public actor MetadataTableSyncService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?

    public init(apiClient: APIClient, deviceToken: @escaping @Sendable () -> String?) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
    }

    public struct SearchFilters: Sendable {
        public var search: String = ""
        public var labGroupServerID: Int64?
        public var isPublished: Bool?
        public var isLocked: Bool?
        public var showShared: Bool = false
        public var adminView: Bool = false
        public var columnName: String = ""
        public var columnValue: String = ""
        public var columnType: String = ""
        public var exactColumnMatch: Bool = false

        public init() {}
    }

    public func search(filters: SearchFilters, limit: Int = 25, offset: Int = 0) async throws -> (count: Int, results: [MetadataTableDTO]) {
        guard let token = deviceToken() else { return (0, []) }
        var query: [URLQueryItem] = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        if !filters.search.isEmpty { query.append(URLQueryItem(name: "search", value: filters.search)) }
        if let labGroupServerID = filters.labGroupServerID {
            query.append(URLQueryItem(name: "lab_group_id", value: String(labGroupServerID)))
        }
        if let isPublished = filters.isPublished {
            query.append(URLQueryItem(name: "is_published", value: isPublished ? "true" : "false"))
        }
        if let isLocked = filters.isLocked {
            query.append(URLQueryItem(name: "is_locked", value: isLocked ? "true" : "false"))
        }
        if filters.showShared { query.append(URLQueryItem(name: "show_shared", value: "true")) }
        if filters.adminView { query.append(URLQueryItem(name: "admin_view", value: "true")) }
        if !filters.columnName.isEmpty { query.append(URLQueryItem(name: "column_name", value: filters.columnName)) }
        if !filters.columnValue.isEmpty { query.append(URLQueryItem(name: "column_value", value: filters.columnValue)) }
        if !filters.columnType.isEmpty { query.append(URLQueryItem(name: "column_type", value: filters.columnType)) }
        if !filters.columnName.isEmpty || !filters.columnValue.isEmpty || !filters.columnType.isEmpty {
            query.append(URLQueryItem(name: "column_match", value: filters.exactColumnMatch ? "exact" : "contains"))
        }
        let page: PaginatedResponse<MetadataTableDTO> = try await apiClient.get(
            "metadata-tables/",
            query: query,
            authorizationHeader: "DeviceToken \(token)"
        )
        return (page.count, page.results)
    }

    public func fetchDetail(tableServerID: Int64) async throws -> MetadataTableDTO {
        guard let token = deviceToken() else {
            throw MetadataTableSyncError.noDeviceToken
        }
        return try await apiClient.get(
            "metadata-tables/\(tableServerID)/",
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    @discardableResult
    public func create(name: String, sampleCount: Int) async throws -> MetadataTableDTO {
        guard let token = deviceToken() else {
            throw MetadataTableSyncError.noDeviceToken
        }
        return try await apiClient.send(
            "metadata-tables/",
            method: .post,
            body: CreateMetadataTableBody(name: name, sampleCount: max(1, sampleCount)),
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    @discardableResult
    public func importSDRFFileSync(
        metadataTableServerID: Int64,
        fileData: Data,
        fileName: String,
        replaceExisting: Bool = true,
        createPools: Bool = true,
        importType: String = "user_metadata",
        overrideSampleCount: Bool = false
    ) async throws -> SDRFImportSyncResponse {
        guard let token = deviceToken() else {
            throw MetadataTableSyncError.noDeviceToken
        }
        var form = MultipartFormBuilder()
        form.addField(name: "metadata_table_id", value: String(metadataTableServerID))
        form.addField(name: "replace_existing", value: replaceExisting ? "true" : "false")
        form.addField(name: "create_pools", value: createPools ? "true" : "false")
        form.addField(name: "import_type", value: importType)
        form.addField(name: "override_sample_count", value: overrideSampleCount ? "true" : "false")
        form.addField(name: "async_processing", value: "false")
        form.addFile(name: "file", filename: fileName, mimeType: "text/tab-separated-values", data: fileData)
        return try await apiClient.sendMultipart(
            "metadata-management/import_sdrf_file/",
            body: form,
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    @discardableResult
    public func update(tableServerID: Int64, request: UpdateMetadataTableRequest) async throws -> MetadataTableDTO {
        guard let token = deviceToken() else {
            throw MetadataTableSyncError.noDeviceToken
        }
        return try await apiClient.send(
            "metadata-tables/\(tableServerID)/",
            method: .patch,
            body: request,
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    public func delete(tableServerID: Int64) async throws {
        guard let token = deviceToken() else {
            throw MetadataTableSyncError.noDeviceToken
        }
        try await apiClient.sendNoContent(
            "metadata-tables/\(tableServerID)/",
            method: .delete,
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    @discardableResult
    public func generateShareToken(tableServerID: Int64) async throws -> String {
        guard let token = deviceToken() else {
            throw MetadataTableSyncError.noDeviceToken
        }
        let response: ShareTokenResponse = try await apiClient.send(
            "metadata-tables/\(tableServerID)/generate_share_token/",
            method: .post,
            body: EmptyEncodable(),
            authorizationHeader: "DeviceToken \(token)"
        )
        return response.shareToken
    }

    @discardableResult
    public func removeSamples(tableServerID: Int64, sampleIndices: [Int]) async throws -> SamplesRemovedResponse {
        guard let token = deviceToken() else {
            throw MetadataTableSyncError.noDeviceToken
        }
        return try await apiClient.send(
            "metadata-tables/\(tableServerID)/remove_samples/",
            method: .post,
            body: RemoveSamplesRequest(sampleIndices: sampleIndices),
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    public func revokeShareToken(tableServerID: Int64) async throws {
        guard let token = deviceToken() else {
            throw MetadataTableSyncError.noDeviceToken
        }
        try await apiClient.sendNoContent(
            "metadata-tables/\(tableServerID)/revoke_share_token/",
            method: .delete,
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    @discardableResult
    public func advancedAutofill(tableServerID: Int64, request: AdvancedAutofillRequest) async throws -> AdvancedAutofillResponse {
        guard let token = deviceToken() else {
            throw MetadataTableSyncError.noDeviceToken
        }
        return try await apiClient.sendRawJSON(
            "metadata-tables/\(tableServerID)/advanced_autofill/",
            method: .post,
            json: request.rawJSON,
            authorizationHeader: "DeviceToken \(token)"
        )
    }
}

public enum MetadataTableSyncError: Error {
    case noDeviceToken
}

public struct SDRFImportSyncResponse: Decodable, Sendable {
    public let message: String?
    public let createdColumns: Int?
    public let createdPools: Int?
    public let sampleRows: Int?
}

private struct CreateMetadataTableBody: Encodable, Sendable {
    let name: String
    let sampleCount: Int
}

private struct EmptyEncodable: Encodable, Sendable {}
