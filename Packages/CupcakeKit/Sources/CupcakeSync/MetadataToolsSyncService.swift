import CupcakeNetworking
import Foundation

public enum MetadataToolsSyncError: Error, LocalizedError {
    case noDeviceToken
    case taskNotQueued
    case taskFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noDeviceToken: return "Sign in to use this."
        case .taskNotQueued: return "The server did not start the task."
        case .taskFailed(let message): return message
        }
    }
}

public actor MetadataToolsSyncService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?

    public init(apiClient: APIClient, deviceToken: @escaping @Sendable () -> String?) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
    }

    private func auth() throws -> String {
        guard let token = deviceToken() else { throw MetadataToolsSyncError.noDeviceToken }
        return "DeviceToken \(token)"
    }

    public func availableValidationSchemas() async throws -> [ValidationSchemaDTO] {
        try await apiClient.get("async-validation/available_schemas/", authorizationHeader: try auth())
    }

    public func queueValidation(_ request: TableValidationRequest) async throws -> String {
        let response: TaskQueuedResponse = try await apiClient.send(
            "async-validation/metadata_table/", method: .post, body: request, authorizationHeader: try auth()
        )
        guard let taskID = response.taskId else { throw MetadataToolsSyncError.taskNotQueued }
        return taskID
    }

    public func validationTask(id: String) async throws -> TableValidationTaskDTO {
        try await apiClient.get("async-tasks/\(id)/", authorizationHeader: try auth())
    }

    public func serverSchemas() async throws -> [ServerSchemaDTO] {
        let page: PaginatedResponse<ServerSchemaDTO> = try await apiClient.get(
            "schemas/",
            query: [URLQueryItem(name: "limit", value: "200"), URLQueryItem(name: "is_active", value: "true")],
            authorizationHeader: try auth()
        )
        return page.results
    }

    public func reorderTableColumns(tableServerID: Int64, schemaIDs: [Int64]) async throws {
        try await reorder(path: "metadata-tables/\(tableServerID)/reorder_columns_by_schema_async/", schemaIDs: schemaIDs)
    }

    public func reorderTemplateColumns(templateServerID: Int64, schemaIDs: [Int64]) async throws {
        try await reorder(path: "metadata-table-templates/\(templateServerID)/reorder_columns_by_schema_async/", schemaIDs: schemaIDs)
    }

    private func reorder(path: String, schemaIDs: [Int64]) async throws {
        let response: TaskQueuedResponse = try await apiClient.send(
            path, method: .post, body: ReorderBySchemaRequest(schemaIds: schemaIDs), authorizationHeader: try auth()
        )
        guard let taskID = response.taskId else { throw MetadataToolsSyncError.taskNotQueued }
        while true {
            let task = try await validationTask(id: taskID)
            if task.isFinished {
                if task.status.uppercased() != "SUCCESS" {
                    throw MetadataToolsSyncError.taskFailed(task.errorMessage?.isEmpty == false ? task.errorMessage! : "Reordering failed.")
                }
                return
            }
            try await Task.sleep(for: .seconds(1))
        }
    }

    public func suggestColumnMapping(
        tableServerID: Int64, fileName: String, fileData: Data, algorithm: ColumnOverrideAlgorithm
    ) async throws -> ColumnOverrideSuggestion {
        var form = MultipartFormBuilder()
        form.addFile(name: "file", filename: fileName, mimeType: Self.mimeType(for: fileName), data: fileData)
        form.addField(name: "algorithm", value: algorithm.rawValue)
        return try await apiClient.sendMultipart(
            "metadata-tables/\(tableServerID)/suggest_column_mapping/", body: form, authorizationHeader: try auth()
        )
    }

    public func previewColumnOverride(
        tableServerID: Int64, fileName: String, fileData: Data, mapping: ColumnOverrideMapping, options: ColumnOverrideOptions
    ) async throws -> ColumnOverridePreview {
        let form = Self.overrideForm(fileName: fileName, fileData: fileData, mapping: mapping, options: options, normalize: false)
        return try await apiClient.sendMultipart(
            "metadata-tables/\(tableServerID)/preview_column_override/", body: form, authorizationHeader: try auth()
        )
    }

    public func commitColumnOverride(
        tableServerID: Int64, fileName: String, fileData: Data, mapping: ColumnOverrideMapping, options: ColumnOverrideOptions
    ) async throws -> ColumnOverrideCommitResult {
        let form = Self.overrideForm(
            fileName: fileName, fileData: fileData, mapping: mapping, options: options, normalize: options.normalizeOntology
        )
        return try await apiClient.sendMultipart(
            "metadata-tables/\(tableServerID)/commit_column_override/", body: form, authorizationHeader: try auth()
        )
    }

    private static func overrideForm(
        fileName: String, fileData: Data, mapping: ColumnOverrideMapping, options: ColumnOverrideOptions, normalize: Bool
    ) -> MultipartFormBuilder {
        var form = MultipartFormBuilder()
        form.addFile(name: "file", filename: fileName, mimeType: Self.mimeType(for: fileName), data: fileData)
        form.addField(name: "column_mapping", value: mapping.wireJSON())
        form.addField(name: "update_value", value: options.updateValue ? "true" : "false")
        form.addField(name: "update_modifiers", value: options.updateModifiers ? "true" : "false")
        form.addField(name: "normalize_ontology", value: normalize ? "true" : "false")
        return form
    }

    static func mimeType(for fileName: String) -> String {
        switch (fileName as NSString).pathExtension.lowercased() {
        case "csv": return "text/csv"
        case "xlsx": return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        case "xls": return "application/vnd.ms-excel"
        default: return "text/tab-separated-values"
        }
    }
}
