import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData

public struct CachedFavouriteOptionSnapshot: Sendable, Identifiable, Hashable {
    public let clientID: UUID
    public let serverID: Int64?
    public let name: String
    public let type: String
    public let value: String?
    public let displayValue: String?
    public let userID: Int64?
    public let userUsername: String?
    public let labGroupID: Int64?
    public let labGroupName: String?
    public let isGlobal: Bool

    public var id: UUID { clientID }

    public init(
        clientID: UUID,
        serverID: Int64?,
        name: String,
        type: String,
        value: String?,
        displayValue: String?,
        userID: Int64?,
        userUsername: String?,
        labGroupID: Int64?,
        labGroupName: String?,
        isGlobal: Bool
    ) {
        self.clientID = clientID
        self.serverID = serverID
        self.name = name
        self.type = type
        self.value = value
        self.displayValue = displayValue
        self.userID = userID
        self.userUsername = userUsername
        self.labGroupID = labGroupID
        self.labGroupName = labGroupName
        self.isGlobal = isGlobal
    }
}

public actor FavouriteMetadataOptionSyncService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?
    private let store: FavouriteMetadataOptionStore?

    public init(
        modelContainer: ModelContainer? = nil,
        apiClient: APIClient,
        deviceToken: @escaping @Sendable () -> String?
    ) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
        self.store = modelContainer.map { FavouriteMetadataOptionStore(modelContainer: $0) }
    }

    public func fetchPersonalFavourites(columnName: String? = nil, userID: Int64, limit: Int = 10) async throws -> [FavouriteMetadataOptionDTO] {
        do {
            let results = try await fetch(columnName: columnName, query: [URLQueryItem(name: "user_id", value: String(userID))], limit: limit)
            try? await store?.replaceScope(results, columnName: columnName, userID: userID, labGroupID: nil, isGlobal: false)
            return results
        } catch let error as APIError {
            if case .transport = error, let store {
                return (try? await store.fetchSnapshots(columnName: columnName, userID: userID, labGroupID: nil, isGlobal: false))?.map(Self.toDTO) ?? []
            }
            throw error
        }
    }

    public func fetchLabGroupFavourites(columnName: String? = nil, labGroupID: Int64, limit: Int = 10) async throws -> [FavouriteMetadataOptionDTO] {
        do {
            let results = try await fetch(columnName: columnName, query: [URLQueryItem(name: "lab_group_id", value: String(labGroupID))], limit: limit)
            try? await store?.replaceScope(results, columnName: columnName, userID: nil, labGroupID: labGroupID, isGlobal: false)
            return results
        } catch let error as APIError {
            if case .transport = error, let store {
                return (try? await store.fetchSnapshots(columnName: columnName, userID: nil, labGroupID: labGroupID, isGlobal: false))?.map(Self.toDTO) ?? []
            }
            throw error
        }
    }

    public func fetchGlobalFavourites(columnName: String? = nil, limit: Int = 10) async throws -> [FavouriteMetadataOptionDTO] {
        do {
            let results = try await fetch(columnName: columnName, query: [URLQueryItem(name: "is_global", value: "true")], limit: limit)
            try? await store?.replaceScope(results, columnName: columnName, userID: nil, labGroupID: nil, isGlobal: true)
            return results
        } catch let error as APIError {
            if case .transport = error, let store {
                return (try? await store.fetchSnapshots(columnName: columnName, userID: nil, labGroupID: nil, isGlobal: true))?.map(Self.toDTO) ?? []
            }
            throw error
        }
    }

    public func fetchPersonalFavouritesCached(columnName: String? = nil, userID: Int64, limit: Int = 10) async -> [CachedFavouriteOptionSnapshot] {
        if let results = try? await fetch(columnName: columnName, query: [URLQueryItem(name: "user_id", value: String(userID))], limit: limit) {
            try? await store?.replaceScope(results, columnName: columnName, userID: userID, labGroupID: nil, isGlobal: false)
        }
        if let store {
            return (try? await store.fetchSnapshots(columnName: columnName, userID: userID, labGroupID: nil, isGlobal: false)) ?? []
        }
        return []
    }

    public func fetchLabGroupFavouritesCached(columnName: String? = nil, labGroupID: Int64, limit: Int = 10) async -> [CachedFavouriteOptionSnapshot] {
        if let results = try? await fetch(columnName: columnName, query: [URLQueryItem(name: "lab_group_id", value: String(labGroupID))], limit: limit) {
            try? await store?.replaceScope(results, columnName: columnName, userID: nil, labGroupID: labGroupID, isGlobal: false)
        }
        if let store {
            return (try? await store.fetchSnapshots(columnName: columnName, userID: nil, labGroupID: labGroupID, isGlobal: false)) ?? []
        }
        return []
    }

    public func fetchGlobalFavouritesCached(columnName: String? = nil, limit: Int = 10) async -> [CachedFavouriteOptionSnapshot] {
        if let results = try? await fetch(columnName: columnName, query: [URLQueryItem(name: "is_global", value: "true")], limit: limit) {
            try? await store?.replaceScope(results, columnName: columnName, userID: nil, labGroupID: nil, isGlobal: true)
        }
        if let store {
            return (try? await store.fetchSnapshots(columnName: columnName, userID: nil, labGroupID: nil, isGlobal: true)) ?? []
        }
        return []
    }

    private func fetch(columnName: String?, query: [URLQueryItem], limit: Int) async throws -> [FavouriteMetadataOptionDTO] {
        guard let token = deviceToken() else {
            throw FavouriteMetadataOptionSyncError.noDeviceToken
        }
        var fullQuery = query + [URLQueryItem(name: "limit", value: String(limit))]
        if let columnName {
            fullQuery.append(URLQueryItem(name: "name", value: columnName))
        }
        let page: PaginatedResponse<FavouriteMetadataOptionDTO> = try await apiClient.get(
            "favourite-options/",
            query: fullQuery,
            authorizationHeader: "DeviceToken \(token)"
        )
        return page.results
    }

    @discardableResult
    public func createFavourite(_ request: CreateFavouriteMetadataOptionRequest) async throws -> FavouriteMetadataOptionDTO {
        guard let token = deviceToken() else {
            throw FavouriteMetadataOptionSyncError.noDeviceToken
        }
        let dto: FavouriteMetadataOptionDTO = try await apiClient.send(
            "favourite-options/",
            method: .post,
            body: request,
            authorizationHeader: "DeviceToken \(token)"
        )
        try? await store?.upsertDTO(dto, userID: request.user, labGroupID: request.labGroup)
        return dto
    }

    public func createLocalFavourite(
        _ request: CreateFavouriteMetadataOptionRequest,
        labGroupName: String? = nil
    ) async throws -> UUID {
        guard let store else {
            throw FavouriteMetadataOptionSyncError.storeUnavailable
        }
        return try await store.insertLocal(request, labGroupName: labGroupName)
    }

    public func syncLocallyCreatedFavourite(clientID: UUID) async throws {
        guard let store else {
            throw FavouriteMetadataOptionSyncError.storeUnavailable
        }
        guard let snapshot = try await store.snapshot(clientID: clientID) else {
            return
        }
        if snapshot.serverID != nil || snapshot.pendingDeletion {
            return
        }
        guard let token = deviceToken() else {
            throw FavouriteMetadataOptionSyncError.noDeviceToken
        }
        let request = CreateFavouriteMetadataOptionRequest(
            name: snapshot.name,
            type: snapshot.type,
            value: snapshot.value ?? "",
            displayValue: snapshot.displayValue,
            user: snapshot.userID,
            labGroup: snapshot.labGroupID,
            isGlobal: snapshot.isGlobal
        )
        let dto: FavouriteMetadataOptionDTO = try await apiClient.send(
            "favourite-options/",
            method: .post,
            body: request,
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.attachServerDTO(clientID: clientID, dto: dto)
    }

    public func markDeletedLocally(clientID: UUID) async throws -> Int64? {
        guard let store else {
            throw FavouriteMetadataOptionSyncError.storeUnavailable
        }
        return try await store.markDeleted(clientID: clientID)
    }

    public func deleteFavourite(id: Int64) async throws {
        guard let token = deviceToken() else {
            throw FavouriteMetadataOptionSyncError.noDeviceToken
        }
        do {
            try await apiClient.sendNoContent(
                "favourite-options/\(id)/",
                method: .delete,
                authorizationHeader: "DeviceToken \(token)"
            )
        } catch let error as APIError {
            if case .http(status: 404, _) = error {
            } else {
                throw error
            }
        }
        try? await store?.deleteByServerID(id)
    }

    private static func toDTO(_ snapshot: CachedFavouriteOptionSnapshot) -> FavouriteMetadataOptionDTO {
        let syntheticID = snapshot.serverID ?? -Int64(abs(snapshot.clientID.hashValue))
        return FavouriteMetadataOptionDTO(
            id: syntheticID,
            name: snapshot.name,
            type: snapshot.type,
            value: snapshot.value,
            displayValue: snapshot.displayValue,
            userUsername: snapshot.userUsername,
            labGroupName: snapshot.labGroupName,
            isGlobal: snapshot.isGlobal
        )
    }
}

public enum FavouriteMetadataOptionSyncError: Error {
    case noDeviceToken
    case storeUnavailable
}

struct StoredFavouriteRecord: Sendable {
    let clientID: UUID
    let serverID: Int64?
    let name: String
    let type: String
    let value: String?
    let displayValue: String?
    let userID: Int64?
    let userUsername: String?
    let labGroupID: Int64?
    let labGroupName: String?
    let isGlobal: Bool
    let pendingDeletion: Bool
}

@ModelActor
actor FavouriteMetadataOptionStore {
    func insertLocal(_ request: CreateFavouriteMetadataOptionRequest, labGroupName: String?) throws -> UUID {
        let item = CachedFavouriteMetadataOption(
            name: request.name,
            type: request.type,
            value: request.value,
            displayValue: request.displayValue,
            userID: request.user,
            labGroupID: request.labGroup,
            labGroupName: labGroupName,
            isGlobal: request.isGlobal
        )
        modelContext.insert(item)
        try modelContext.save()
        return item.clientID
    }

    func snapshot(clientID: UUID) throws -> StoredFavouriteRecord? {
        guard let item = try modelContext.fetch(
            FetchDescriptor<CachedFavouriteMetadataOption>(predicate: #Predicate { $0.clientID == clientID })
        ).first else { return nil }
        return StoredFavouriteRecord(
            clientID: item.clientID,
            serverID: item.serverID,
            name: item.name,
            type: item.type,
            value: item.value,
            displayValue: item.displayValue,
            userID: item.userID,
            userUsername: item.userUsername,
            labGroupID: item.labGroupID,
            labGroupName: item.labGroupName,
            isGlobal: item.isGlobal,
            pendingDeletion: item.pendingDeletion
        )
    }

    func attachServerDTO(clientID: UUID, dto: FavouriteMetadataOptionDTO) throws {
        guard let item = try modelContext.fetch(
            FetchDescriptor<CachedFavouriteMetadataOption>(predicate: #Predicate { $0.clientID == clientID })
        ).first else { return }
        item.serverID = dto.id
        item.name = dto.name
        item.type = dto.type
        item.value = dto.value
        item.displayValue = dto.displayValue
        item.userUsername = dto.userUsername
        item.labGroupName = dto.labGroupName
        item.isGlobal = dto.isGlobal
        try modelContext.save()
    }

    func upsertDTO(_ dto: FavouriteMetadataOptionDTO, userID: Int64?, labGroupID: Int64?) throws {
        let targetID: Int64? = dto.id
        if let existing = try modelContext.fetch(
            FetchDescriptor<CachedFavouriteMetadataOption>(predicate: #Predicate { $0.serverID == targetID })
        ).first {
            existing.name = dto.name
            existing.type = dto.type
            existing.value = dto.value
            existing.displayValue = dto.displayValue
            if let userID { existing.userID = userID }
            existing.userUsername = dto.userUsername
            if let labGroupID { existing.labGroupID = labGroupID }
            existing.labGroupName = dto.labGroupName
            existing.isGlobal = dto.isGlobal
        } else {
            modelContext.insert(CachedFavouriteMetadataOption(
                serverID: dto.id,
                name: dto.name,
                type: dto.type,
                value: dto.value,
                displayValue: dto.displayValue,
                userID: userID,
                userUsername: dto.userUsername,
                labGroupID: labGroupID,
                labGroupName: dto.labGroupName,
                isGlobal: dto.isGlobal
            ))
        }
        try modelContext.save()
    }

    func replaceScope(
        _ dtos: [FavouriteMetadataOptionDTO],
        columnName: String?,
        userID: Int64?,
        labGroupID: Int64?,
        isGlobal: Bool
    ) throws {
        let all = try modelContext.fetch(FetchDescriptor<CachedFavouriteMetadataOption>())
        let incomingIDs = Set(dtos.map(\.id))
        for item in all where item.serverID != nil && !item.pendingDeletion && matchesScope(item, columnName: columnName, userID: userID, labGroupID: labGroupID, isGlobal: isGlobal) {
            if let sid = item.serverID, !incomingIDs.contains(sid) {
                modelContext.delete(item)
            }
        }
        for dto in dtos {
            let targetID: Int64? = dto.id
            if let existing = try modelContext.fetch(
                FetchDescriptor<CachedFavouriteMetadataOption>(predicate: #Predicate { $0.serverID == targetID })
            ).first {
                if !existing.pendingDeletion {
                    existing.name = dto.name
                    existing.type = dto.type
                    existing.value = dto.value
                    existing.displayValue = dto.displayValue
                    if let userID { existing.userID = userID }
                    existing.userUsername = dto.userUsername
                    if let labGroupID { existing.labGroupID = labGroupID }
                    existing.labGroupName = dto.labGroupName
                    existing.isGlobal = dto.isGlobal
                }
            } else {
                modelContext.insert(CachedFavouriteMetadataOption(
                    serverID: dto.id,
                    name: dto.name,
                    type: dto.type,
                    value: dto.value,
                    displayValue: dto.displayValue,
                    userID: userID,
                    userUsername: dto.userUsername,
                    labGroupID: labGroupID,
                    labGroupName: dto.labGroupName,
                    isGlobal: dto.isGlobal
                ))
            }
        }
        try modelContext.save()
    }

    func fetchSnapshots(
        columnName: String?,
        userID: Int64?,
        labGroupID: Int64?,
        isGlobal: Bool
    ) throws -> [CachedFavouriteOptionSnapshot] {
        let all = try modelContext.fetch(FetchDescriptor<CachedFavouriteMetadataOption>())
        return all
            .filter { !$0.pendingDeletion && matchesScope($0, columnName: columnName, userID: userID, labGroupID: labGroupID, isGlobal: isGlobal) }
            .sorted { ($0.displayValue ?? $0.value ?? "").localizedCaseInsensitiveCompare($1.displayValue ?? $1.value ?? "") == .orderedAscending }
            .map {
                CachedFavouriteOptionSnapshot(
                    clientID: $0.clientID,
                    serverID: $0.serverID,
                    name: $0.name,
                    type: $0.type,
                    value: $0.value,
                    displayValue: $0.displayValue,
                    userID: $0.userID,
                    userUsername: $0.userUsername,
                    labGroupID: $0.labGroupID,
                    labGroupName: $0.labGroupName,
                    isGlobal: $0.isGlobal
                )
            }
    }

    func markDeleted(clientID: UUID) throws -> Int64? {
        guard let item = try modelContext.fetch(
            FetchDescriptor<CachedFavouriteMetadataOption>(predicate: #Predicate { $0.clientID == clientID })
        ).first else { return nil }
        if let serverID = item.serverID {
            item.pendingDeletion = true
            try modelContext.save()
            return serverID
        }
        modelContext.delete(item)
        try modelContext.save()
        return nil
    }

    func deleteByServerID(_ serverID: Int64) throws {
        let targetID: Int64? = serverID
        let matches = try modelContext.fetch(
            FetchDescriptor<CachedFavouriteMetadataOption>(predicate: #Predicate { $0.serverID == targetID })
        )
        for item in matches {
            modelContext.delete(item)
        }
        try modelContext.save()
    }

    private func matchesScope(
        _ item: CachedFavouriteMetadataOption,
        columnName: String?,
        userID: Int64?,
        labGroupID: Int64?,
        isGlobal: Bool
    ) -> Bool {
        if let columnName, item.name != columnName {
            return false
        }
        if isGlobal {
            return item.isGlobal
        }
        if let userID {
            return item.userID == userID && !item.isGlobal && item.labGroupID == nil
        }
        if let labGroupID {
            return item.labGroupID == labGroupID && !item.isGlobal
        }
        return false
    }
}
