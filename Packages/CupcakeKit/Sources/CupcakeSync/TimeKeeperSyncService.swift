import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData

public actor TimeKeeperSyncService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?
    private let store: TimeKeeperStore

    public init(
        modelContainer: ModelContainer,
        apiClient: APIClient,
        deviceToken: @escaping @Sendable () -> String?
    ) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
        self.store = TimeKeeperStore(modelContainer: modelContainer)
    }

    public func refetch(sessionServerID: Int64) async throws {
        try await store.upsert(fetchTimeKeepers(sessionServerID: sessionServerID), sessionClientID: store.sessionClientID(serverID: sessionServerID))
    }

    public func fetchTimeKeepers(sessionServerID: Int64) async throws -> [TimeKeeperDTO] {
        guard let token = deviceToken() else { return [] }
        let page: PaginatedResponse<TimeKeeperDTO> = try await apiClient.get(
            "time-keepers/",
            query: [URLQueryItem(name: "session", value: String(sessionServerID))],
            authorizationHeader: "DeviceToken \(token)"
        )
        return page.results
    }

    @discardableResult
    public func create(sessionServerID: Int64, sessionClientID: UUID, stepServerID: Int64?, stepClientID: UUID?, durationSeconds: Int) async throws -> Int64 {
        guard let token = deviceToken() else {
            throw TimeKeeperSyncError.noDeviceToken
        }
        let dto: TimeKeeperDTO = try await apiClient.send(
            "time-keepers/",
            method: .post,
            body: CreateTimeKeeperRequest(session: sessionServerID, step: stepServerID, currentDuration: durationSeconds, originalDuration: durationSeconds),
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.upsertSingle(dto, sessionClientID: sessionClientID, stepClientID: stepClientID)
        return dto.id
    }

    @discardableResult
    public func startTimer(serverID: Int64) async throws -> TimeKeeperDTO {
        try await performAction(serverID: serverID, action: "start_timer")
    }

    @discardableResult
    public func stopTimer(serverID: Int64) async throws -> TimeKeeperDTO {
        try await performAction(serverID: serverID, action: "stop_timer")
    }

    @discardableResult
    public func resetTimer(serverID: Int64) async throws -> TimeKeeperDTO {
        try await performAction(serverID: serverID, action: "reset")
    }

    public func syncLocalAction(clientID: UUID, action: TimeKeeperActionKind) async throws {
        guard let token = deviceToken() else {
            throw TimeKeeperSyncError.noDeviceToken
        }
        let snapshot = try await store.snapshot(clientID: clientID)
        let resolvedServerID: Int64
        if let existingServerID = snapshot.serverID {
            resolvedServerID = existingServerID
        } else {
            guard let sessionServerID = snapshot.sessionServerID else {
                throw SyncDependencyError.parentNotSynced
            }
            if snapshot.stepClientID != nil, snapshot.stepServerID == nil {
                throw SyncDependencyError.parentNotSynced
            }
            let created: TimeKeeperDTO = try await apiClient.send(
                "time-keepers/",
                method: .post,
                body: CreateTimeKeeperRequest(
                    session: sessionServerID,
                    step: snapshot.stepServerID,
                    currentDuration: snapshot.currentDuration,
                    originalDuration: snapshot.originalDuration
                ),
                authorizationHeader: "DeviceToken \(token)"
            )
            try await store.attachServerID(clientID: clientID, dto: created)
            resolvedServerID = created.id
        }

        let actionPath: String
        switch action {
        case .start: actionPath = "start_timer"
        case .stop: actionPath = "stop_timer"
        case .reset: actionPath = "reset"
        }
        let response: TimeKeeperActionResponse = try await apiClient.send(
            "time-keepers/\(resolvedServerID)/\(actionPath)/",
            method: .post,
            body: EmptyEncodable(),
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.applyServerAction(clientID: clientID, dto: response.timeKeeper)
    }

    private func performAction(serverID: Int64, action: String) async throws -> TimeKeeperDTO {
        guard let token = deviceToken() else {
            throw TimeKeeperSyncError.noDeviceToken
        }
        let response: TimeKeeperActionResponse = try await apiClient.send(
            "time-keepers/\(serverID)/\(action)/",
            method: .post,
            body: EmptyEncodable(),
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.upsertSingle(response.timeKeeper, sessionClientID: store.sessionClientID(serverID: response.timeKeeper.session), stepClientID: nil)
        return response.timeKeeper
    }
}

public enum TimeKeeperSyncError: Error {
    case noDeviceToken
    case timeKeeperNotCached
}

private struct EmptyEncodable: Encodable, Sendable {}

struct LocalTimeKeeperSnapshot: Sendable {
    let clientID: UUID
    let serverID: Int64?
    let sessionServerID: Int64?
    let stepClientID: UUID?
    let stepServerID: Int64?
    let currentDuration: Int
    let originalDuration: Int
}

actor TimeKeeperStore {
    private let modelContext: ModelContext

    init(modelContainer: ModelContainer) {
        self.modelContext = ModelContext(modelContainer)
    }

    func sessionClientID(serverID: Int64) throws -> UUID? {
        try modelContext.fetch(FetchDescriptor<CachedSession>(predicate: #Predicate { $0.serverID == serverID })).first?.clientID
    }

    func snapshot(clientID: UUID) throws -> LocalTimeKeeperSnapshot {
        guard let local = try modelContext.fetch(FetchDescriptor<CachedTimeKeeper>(predicate: #Predicate { $0.clientID == clientID })).first else {
            throw TimeKeeperSyncError.timeKeeperNotCached
        }
        let sessionCID = local.sessionClientID
        let sessionServerID = try modelContext.fetch(FetchDescriptor<CachedSession>(predicate: #Predicate { $0.clientID == sessionCID })).first?.serverID
        var stepServerID: Int64?
        if let stepCID = local.stepClientID {
            stepServerID = try modelContext.fetch(FetchDescriptor<CachedProtocolStep>(predicate: #Predicate { $0.clientID == stepCID })).first?.serverID
        }
        return LocalTimeKeeperSnapshot(
            clientID: local.clientID,
            serverID: local.serverID,
            sessionServerID: sessionServerID,
            stepClientID: local.stepClientID,
            stepServerID: stepServerID,
            currentDuration: local.currentDuration,
            originalDuration: local.originalDuration
        )
    }

    func attachServerID(clientID: UUID, dto: TimeKeeperDTO) throws {
        guard let local = try modelContext.fetch(FetchDescriptor<CachedTimeKeeper>(predicate: #Predicate { $0.clientID == clientID })).first else {
            throw TimeKeeperSyncError.timeKeeperNotCached
        }
        local.serverID = dto.id
        try modelContext.save()
    }

    func applyServerAction(clientID: UUID, dto: TimeKeeperDTO) throws {
        guard let local = try modelContext.fetch(FetchDescriptor<CachedTimeKeeper>(predicate: #Predicate { $0.clientID == clientID })).first else {
            throw TimeKeeperSyncError.timeKeeperNotCached
        }
        local.serverID = dto.id
        local.started = dto.started
        local.startTime = dto.startTime
        local.currentDuration = dto.currentDuration
        local.originalDuration = dto.originalDuration
        try modelContext.save()
    }

    func upsert(_ dtos: [TimeKeeperDTO], sessionClientID: UUID?) throws {
        for dto in dtos {
            try upsertSingle(dto, sessionClientID: sessionClientID, stepClientID: try stepClientID(serverID: dto.step))
        }
    }

    func upsertSingle(_ dto: TimeKeeperDTO, sessionClientID: UUID?, stepClientID: UUID?) throws {
        guard let sessionClientID else { return }
        modelContext.setRecordAuthor(.timeKeeper, serverID: dto.id, authorServerID: dto.user, authorUsername: dto.userUsername)
        let serverID: Int64? = dto.id
        let allForSession = try modelContext.fetch(FetchDescriptor<CachedTimeKeeper>(predicate: #Predicate { $0.sessionClientID == sessionClientID }))
        if let existing = allForSession.first(where: { $0.serverID == serverID })
            ?? allForSession.first(where: { $0.serverID == nil && $0.stepClientID == stepClientID }) {
            existing.serverID = dto.id
            existing.started = dto.started
            existing.startTime = dto.startTime
            existing.currentDuration = dto.currentDuration
            existing.originalDuration = dto.originalDuration
        } else {
            modelContext.insert(CachedTimeKeeper(
                serverID: dto.id,
                sessionClientID: sessionClientID,
                stepClientID: stepClientID,
                started: dto.started,
                startTime: dto.startTime,
                currentDuration: dto.currentDuration,
                originalDuration: dto.originalDuration
            ))
        }
        try modelContext.save()
    }

    private func stepClientID(serverID: Int64?) throws -> UUID? {
        guard let serverID else { return nil }
        return try modelContext.fetch(FetchDescriptor<CachedProtocolStep>(predicate: #Predicate { $0.serverID == serverID })).first?.clientID
    }
}
