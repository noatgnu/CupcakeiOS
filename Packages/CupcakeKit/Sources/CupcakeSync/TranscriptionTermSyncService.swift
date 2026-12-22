import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData

public enum TranscriptionTermSyncError: Error {
    case noDeviceToken
}

public actor TranscriptionTermSyncService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?
    private let store: TranscriptionTermStore

    public init(
        modelContainer: ModelContainer,
        apiClient: APIClient,
        deviceToken: @escaping @Sendable () -> String?
    ) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
        self.store = TranscriptionTermStore(modelContainer: modelContainer)
    }

    public func refetchAll() async throws {
        guard let token = deviceToken() else { return }
        let collector = TranscriptionTermPageCollector()
        try await apiClient.fetchAllPages(path: "transcription-terms/", authorizationHeader: "DeviceToken \(token)") { (dtos: [TranscriptionTermDTO]) in
            await collector.append(dtos)
        }
        try await store.replaceServerTerms(await collector.all)
    }

    public func syncLocallyCreatedTerm(clientID: UUID) async throws {
        guard let fields = try await store.createFields(clientID: clientID) else { return }
        guard let token = deviceToken() else {
            throw TranscriptionTermSyncError.noDeviceToken
        }
        let dto: TranscriptionTermDTO = try await apiClient.send(
            "transcription-terms/",
            method: .post,
            body: fields,
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.attachServerDTO(clientID: clientID, dto: dto)
    }

    public func syncLocalUpdate(clientID: UUID) async throws {
        guard let (serverID, request) = try await store.updateFields(clientID: clientID) else { return }
        guard let token = deviceToken() else {
            throw TranscriptionTermSyncError.noDeviceToken
        }
        let dto: TranscriptionTermDTO = try await apiClient.send(
            "transcription-terms/\(serverID)/",
            method: .patch,
            body: request,
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.attachServerDTO(clientID: clientID, dto: dto)
    }

    public func deleteTerm(serverID: Int64) async throws {
        guard let token = deviceToken() else {
            throw TranscriptionTermSyncError.noDeviceToken
        }
        do {
            try await apiClient.sendNoContent(
                "transcription-terms/\(serverID)/",
                method: .delete,
                authorizationHeader: "DeviceToken \(token)"
            )
        } catch let error as APIError {
            if case .http(status: 404, _) = error {
            } else {
                throw error
            }
        }
        try await store.deleteByServerID(serverID)
    }
}

actor TranscriptionTermPageCollector {
    private(set) var all: [TranscriptionTermDTO] = []

    func append(_ dtos: [TranscriptionTermDTO]) {
        all.append(contentsOf: dtos)
    }
}

@ModelActor
actor TranscriptionTermStore {
    func replaceServerTerms(_ dtos: [TranscriptionTermDTO]) throws {
        let protocols = try modelContext.fetch(FetchDescriptor<CachedProtocol>())
        let projects = try modelContext.fetch(FetchDescriptor<CachedProject>())
        let protocolClientIDs = Dictionary(protocols.compactMap { p in p.serverID.map { ($0, p.clientID) } }, uniquingKeysWith: { first, _ in first })
        let projectClientIDs = Dictionary(projects.compactMap { p in p.serverID.map { ($0, p.clientID) } }, uniquingKeysWith: { first, _ in first })
        let incomingIDs = Set(dtos.map(\.id))
        let existing = try modelContext.fetch(FetchDescriptor<CachedTranscriptionTerm>())
        var byServerID: [Int64: CachedTranscriptionTerm] = [:]
        for term in existing {
            guard let serverID = term.serverID else { continue }
            if !incomingIDs.contains(serverID), !term.pendingDeletion, !term.pendingUpdate {
                modelContext.delete(term)
            } else {
                byServerID[serverID] = term
            }
        }
        for dto in dtos {
            let scope = TranscriptionTermScope(rawValue: dto.scope) ?? .global
            if let term = byServerID[dto.id] {
                guard !term.pendingDeletion, !term.pendingUpdate else { continue }
                term.text = dto.text
                term.spokenForm = dto.spokenForm ?? ""
                term.scope = scope
                term.projectServerID = dto.project
                term.projectClientID = dto.project.flatMap { projectClientIDs[$0] } ?? term.projectClientID
                term.protocolServerID = dto.protocol
                term.protocolClientID = dto.protocol.flatMap { protocolClientIDs[$0] } ?? term.protocolClientID
                term.canEdit = dto.canEdit ?? true
            } else {
                modelContext.insert(CachedTranscriptionTerm(
                    serverID: dto.id,
                    text: dto.text,
                    spokenForm: dto.spokenForm ?? "",
                    scope: scope,
                    projectClientID: dto.project.flatMap { projectClientIDs[$0] },
                    projectServerID: dto.project,
                    protocolClientID: dto.protocol.flatMap { protocolClientIDs[$0] },
                    protocolServerID: dto.protocol,
                    canEdit: dto.canEdit ?? true,
                    createdAt: Date.parsedISO8601(dto.createdAt)
                ))
            }
        }
        try modelContext.save()
    }

    func createFields(clientID: UUID) throws -> CreateTranscriptionTermRequest? {
        guard let term = try fetch(clientID: clientID), term.serverID == nil, !term.pendingDeletion else { return nil }
        var projectServerID = term.projectServerID
        var protocolServerID = term.protocolServerID
        switch term.scope {
        case .global:
            break
        case .project:
            if projectServerID == nil, let projectClientID = term.projectClientID {
                projectServerID = try modelContext.fetch(FetchDescriptor<CachedProject>(predicate: #Predicate { $0.clientID == projectClientID })).first?.serverID
            }
            guard projectServerID != nil else { throw SyncDependencyError.parentNotSynced }
        case .protocol:
            if protocolServerID == nil, let protocolClientID = term.protocolClientID {
                protocolServerID = try modelContext.fetch(FetchDescriptor<CachedProtocol>(predicate: #Predicate { $0.clientID == protocolClientID })).first?.serverID
            }
            guard protocolServerID != nil else { throw SyncDependencyError.parentNotSynced }
        }
        return CreateTranscriptionTermRequest(
            text: term.text,
            spokenForm: term.spokenForm,
            scope: term.scope.rawValue,
            project: term.scope == .project ? projectServerID : nil,
            protocol: term.scope == .protocol ? protocolServerID : nil
        )
    }

    func updateFields(clientID: UUID) throws -> (Int64, UpdateTranscriptionTermRequest)? {
        guard let term = try fetch(clientID: clientID), let serverID = term.serverID, term.pendingUpdate, !term.pendingDeletion else { return nil }
        return (serverID, UpdateTranscriptionTermRequest(text: term.text, spokenForm: term.spokenForm))
    }

    func attachServerDTO(clientID: UUID, dto: TranscriptionTermDTO) throws {
        guard let term = try fetch(clientID: clientID) else { return }
        term.serverID = dto.id
        term.text = dto.text
        term.spokenForm = dto.spokenForm ?? ""
        term.projectServerID = dto.project
        term.protocolServerID = dto.protocol
        term.canEdit = dto.canEdit ?? true
        term.pendingUpdate = false
        try modelContext.save()
    }

    func deleteByServerID(_ serverID: Int64) throws {
        let target: Int64? = serverID
        for term in try modelContext.fetch(FetchDescriptor<CachedTranscriptionTerm>(predicate: #Predicate { $0.serverID == target })) {
            modelContext.delete(term)
        }
        try modelContext.save()
    }

    private func fetch(clientID: UUID) throws -> CachedTranscriptionTerm? {
        try modelContext.fetch(FetchDescriptor<CachedTranscriptionTerm>(predicate: #Predicate { $0.clientID == clientID })).first
    }
}
