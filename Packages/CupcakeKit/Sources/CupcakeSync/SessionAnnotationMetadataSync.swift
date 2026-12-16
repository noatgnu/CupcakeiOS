import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData

public enum SessionAnnotationMetadata {
    public static let benchValuesTitle = "Bench values"

    public static func normalizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

extension SessionAnnotationSyncService {
    @discardableResult
    public func createLocalTextAnnotation(sessionClientID: UUID, text: String) async throws -> UUID {
        try await store.insertLocalText(sessionClientID: sessionClientID, text: text)
    }

    @discardableResult
    public func syncLocallyCreatedTextAnnotation(clientID: UUID) async throws -> Int64 {
        guard let token = deviceToken() else {
            throw SessionAnnotationSyncError.noDeviceToken
        }
        if let existing = try await store.serverID(clientID: clientID) {
            return existing
        }
        let fields = try await store.textAnnotationFields(clientID: clientID)
        guard let sessionServerID = fields.sessionServerID else {
            throw SyncDependencyError.parentNotSynced
        }
        let dto: SessionAnnotationDTO = try await apiClient.send(
            "session-annotations/",
            method: .post,
            body: CreateSessionTextAnnotationRequest(session: sessionServerID, text: fields.text, order: fields.order),
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.attachFileServerID(clientID: clientID, serverID: dto.id)
        return dto.id
    }

    public func recordMetadataValueLocally(annotationClientID: UUID, columnName: String, value: String) async throws {
        try await store.recordLocalMetadataValue(annotationClientID: annotationClientID, columnName: columnName, value: value)
    }

    public func pushMetadataValue(annotationClientID: UUID, columnName: String, value: String) async throws {
        guard let token = deviceToken() else {
            throw SessionAnnotationSyncError.noDeviceToken
        }
        guard let annotationServerID = try await store.serverID(clientID: annotationClientID) else {
            throw SyncDependencyError.parentNotSynced
        }
        let authorization = "DeviceToken \(token)"
        var columnServerID = try await store.serverColumnID(annotationClientID: annotationClientID, columnName: columnName)
        if columnServerID == nil {
            try await refreshMetadataTable(annotationServerID: annotationServerID)
            columnServerID = try await store.serverColumnID(annotationClientID: annotationClientID, columnName: columnName)
        }
        if let columnServerID {
            let _: SessionAnnotationMessageResponse = try await apiClient.send(
                "session-annotations/\(annotationServerID)/update_column_value/\(columnServerID)/",
                method: .patch,
                body: SessionAnnotationColumnValueRequest(value: value),
                authorizationHeader: authorization
            )
            try await store.setServerColumnValue(columnServerID: columnServerID, value: value)
        } else {
            let _: SessionAnnotationColumnAddedResponse = try await apiClient.send(
                "session-annotations/\(annotationServerID)/add_metadata_column/",
                method: .post,
                body: AddSessionAnnotationColumnRequest(name: columnName, value: value),
                authorizationHeader: authorization
            )
            try await refreshMetadataTable(annotationServerID: annotationServerID)
        }
    }

    public func syncQueuedMetadataValue(annotationClientID: UUID, payload: SetSessionAnnotationMetadataValuePayload) async throws {
        try await pushMetadataValue(annotationClientID: annotationClientID, columnName: payload.columnName, value: payload.value)
    }

    public func refreshMetadataTable(annotationServerID: Int64) async throws {
        guard let token = deviceToken() else { return }
        guard let annotationClientID = try await store.clientID(serverID: annotationServerID) else { return }
        do {
            let dto: MetadataTableDTO = try await apiClient.get(
                "session-annotations/\(annotationServerID)/metadata_table/",
                authorizationHeader: "DeviceToken \(token)"
            )
            try await store.adoptServerTable(annotationClientID: annotationClientID, dto: dto)
        } catch let error as APIError {
            if case let .http(status, _) = error, status == 404 { return }
            throw error
        }
    }
}

extension SessionAnnotationStore {
    func insertLocalText(sessionClientID: UUID, text: String) throws -> UUID {
        let existing = try modelContext.fetch(
            FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.sessionClientID == sessionClientID })
        )
        let annotation = CachedSessionAnnotation(
            sessionClientID: sessionClientID,
            annotationText: text,
            annotationType: "text",
            order: (existing.map(\.order).max() ?? -1) + 1
        )
        modelContext.insert(annotation)
        try modelContext.save()
        return annotation.clientID
    }

    func textAnnotationFields(clientID: UUID) throws -> (sessionServerID: Int64?, text: String, order: Int) {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else {
            throw SessionAnnotationSyncError.annotationNotCached
        }
        let sessionClientID = annotation.sessionClientID
        let session = try modelContext.fetch(
            FetchDescriptor<CachedSession>(predicate: #Predicate { $0.clientID == sessionClientID })
        ).first
        return (session?.serverID, annotation.annotationText, annotation.order)
    }

    func annotationServerIDsWithServerTables() throws -> [Int64] {
        let linked = Set(try modelContext.fetch(FetchDescriptor<CachedSessionAnnotationMetadataLink>())
            .filter { $0.metadataTableServerID > 0 }
            .map(\.sessionAnnotationClientID))
        guard !linked.isEmpty else { return [] }
        return try modelContext.fetch(FetchDescriptor<CachedSessionAnnotation>())
            .filter { linked.contains($0.clientID) }
            .compactMap(\.serverID)
    }

    func clientID(serverID: Int64) throws -> UUID? {
        try modelContext.fetch(
            FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.serverID == serverID })
        ).first?.clientID
    }

    func link(annotationClientID: UUID) throws -> CachedSessionAnnotationMetadataLink? {
        try modelContext.fetch(
            FetchDescriptor<CachedSessionAnnotationMetadataLink>(predicate: #Predicate { $0.sessionAnnotationClientID == annotationClientID })
        ).first
    }

    func columns(tableServerID: Int64) throws -> [CachedMetadataColumn] {
        try modelContext.fetch(
            FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.metadataTableServerID == tableServerID })
        )
    }

    func table(serverID: Int64) throws -> CachedMetadataTable? {
        try modelContext.fetch(
            FetchDescriptor<CachedMetadataTable>(predicate: #Predicate { $0.serverID == serverID })
        ).first
    }

    func linkMetadataTable(annotationClientID: UUID, tableServerID: Int64, tableName: String?) {
        guard let existing = try? link(annotationClientID: annotationClientID) else {
            modelContext.insert(CachedSessionAnnotationMetadataLink(sessionAnnotationClientID: annotationClientID, metadataTableServerID: tableServerID))
            return
        }
        guard existing.metadataTableServerID != tableServerID else { return }
        if existing.metadataTableServerID < 0 {
            let localID = existing.metadataTableServerID
            for column in (try? columns(tableServerID: localID)) ?? [] {
                column.metadataTableServerID = tableServerID
            }
            if let localTable = try? table(serverID: localID) {
                if (try? table(serverID: tableServerID)) == nil {
                    modelContext.insert(CachedMetadataTable(
                        serverID: tableServerID,
                        name: tableName ?? localTable.name,
                        canEdit: true
                    ))
                }
                modelContext.delete(localTable)
            }
        }
        existing.metadataTableServerID = tableServerID
    }

    func recordLocalMetadataValue(annotationClientID: UUID, columnName: String, value: String) throws {
        let name = columnName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let tableServerID: Int64
        if let existing = try link(annotationClientID: annotationClientID) {
            tableServerID = existing.metadataTableServerID
        } else {
            let annotation = try modelContext.fetch(
                FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.clientID == annotationClientID })
            ).first
            let lowestTable = try modelContext.fetch(FetchDescriptor<CachedMetadataTable>()).map(\.serverID).min() ?? 0
            tableServerID = min(lowestTable, 0) - 1
            modelContext.insert(CachedMetadataTable(
                serverID: tableServerID,
                name: annotation?.annotationText ?? SessionAnnotationMetadata.benchValuesTitle,
                canEdit: true
            ))
            modelContext.insert(CachedSessionAnnotationMetadataLink(sessionAnnotationClientID: annotationClientID, metadataTableServerID: tableServerID))
        }
        let tableColumns = try columns(tableServerID: tableServerID)
        let key = SessionAnnotationMetadata.normalizedName(name)
        if let column = tableColumns.first(where: { SessionAnnotationMetadata.normalizedName($0.name) == key }) {
            column.value = value
        } else {
            let lowestColumn = try modelContext.fetch(FetchDescriptor<CachedMetadataColumn>()).map(\.serverID).min() ?? 0
            modelContext.insert(CachedMetadataColumn(
                serverID: min(lowestColumn, 0) - 1,
                metadataTableServerID: tableServerID,
                name: name,
                displayName: name,
                type: "characteristics",
                columnPosition: (tableColumns.map(\.columnPosition).max() ?? -1) + 1,
                value: value
            ))
        }
        try modelContext.save()
    }

    func serverColumnID(annotationClientID: UUID, columnName: String) throws -> Int64? {
        guard let existing = try link(annotationClientID: annotationClientID), existing.metadataTableServerID > 0 else { return nil }
        let key = SessionAnnotationMetadata.normalizedName(columnName)
        return try columns(tableServerID: existing.metadataTableServerID)
            .filter { $0.serverID > 0 && SessionAnnotationMetadata.normalizedName($0.name) == key }
            .map(\.serverID)
            .min()
    }

    func setServerColumnValue(columnServerID: Int64, value: String) throws {
        guard let column = try modelContext.fetch(
            FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.serverID == columnServerID })
        ).first else { return }
        column.value = value
        try modelContext.save()
    }

    func adoptServerTable(annotationClientID: UUID, dto: MetadataTableDTO) throws {
        linkMetadataTable(annotationClientID: annotationClientID, tableServerID: dto.id, tableName: dto.name)
        let tableID = dto.id
        let table = try table(serverID: tableID) ?? {
            let created = CachedMetadataTable(serverID: tableID, name: dto.name)
            modelContext.insert(created)
            return created
        }()
        table.name = dto.name
        table.tableDescription = dto.description
        table.sampleCount = dto.sampleCount
        table.version = dto.version
        table.ownerUsername = dto.ownerUsername
        table.labGroupName = dto.labGroupName
        table.isPublished = dto.isPublished
        table.canEdit = dto.canEdit

        let cached = try columns(tableServerID: tableID)
        var pendingLocal = Dictionary(
            cached.filter { $0.serverID < 0 }.map { (SessionAnnotationMetadata.normalizedName($0.name), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let serverIDs = Set(dto.columns.map(\.id))
        for column in cached where column.serverID > 0 && !serverIDs.contains(column.serverID) {
            modelContext.delete(column)
        }
        for columnDTO in dto.columns {
            let columnID = columnDTO.id
            let unpushed = pendingLocal.removeValue(forKey: SessionAnnotationMetadata.normalizedName(columnDTO.name))
            let unpushedValue = unpushed?.value
            if let unpushed {
                modelContext.delete(unpushed)
            }
            let column = try modelContext.fetch(
                FetchDescriptor<CachedMetadataColumn>(predicate: #Predicate { $0.serverID == columnID })
            ).first ?? {
                let created = CachedMetadataColumn(serverID: columnID, metadataTableServerID: tableID, name: columnDTO.name, type: columnDTO.type)
                modelContext.insert(created)
                return created
            }()
            column.metadataTableServerID = tableID
            column.name = columnDTO.name
            column.displayName = columnDTO.displayName
            column.type = columnDTO.type
            column.columnPosition = columnDTO.columnPosition ?? column.columnPosition
            column.value = unpushedValue ?? columnDTO.value
            column.notApplicable = columnDTO.notApplicable
            column.notAvailable = columnDTO.notAvailable
            column.mandatory = columnDTO.mandatory
            column.hidden = columnDTO.hidden
            column.readonly = columnDTO.readonly
            column.ontologyType = columnDTO.ontologyType
            column.staffOnly = columnDTO.staffOnly
            column.modifiers = columnDTO.modifiers.map { MetadataColumnModifier(samples: $0.samples, value: $0.value) }
        }
        try modelContext.save()
    }
}
