import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData

actor SeenServerIDs {
    private(set) var values = Set<Int64>()

    func insert(_ ids: [Int64]) {
        values.formUnion(ids)
    }
}

enum MissingResourceSweep {
    static func confirmMissing<DTO: Decodable & Sendable>(
        candidates: [Int64],
        path: String,
        apiClient: APIClient,
        authorizationHeader: String,
        refresh: @Sendable ([DTO]) async throws -> Void
    ) async throws -> Set<Int64> {
        var missing = Set<Int64>()
        for serverID in candidates {
            do {
                let dto: DTO = try await apiClient.get("\(path)\(serverID)/", authorizationHeader: authorizationHeader)
                try await refresh([dto])
            } catch APIError.http(status: 404, body: _) {
                missing.insert(serverID)
            } catch APIError.transport {
                break
            } catch {
                continue
            }
        }
        return missing
    }
}

extension ModelActor {
    func unseenServerIDs<Model: MissingResourceTracking>(_ type: Model.Type, seen: Set<Int64>) throws -> [Int64] {
        try modelContext.fetch(FetchDescriptor<Model>())
            .compactMap(\.trackedServerID)
            .filter { !seen.contains($0) }
    }

    func markMissing<Model: MissingResourceTracking>(_ type: Model.Type, serverIDs: Set<Int64>, at date: Date = Date()) throws {
        guard !serverIDs.isEmpty else { return }
        for model in try modelContext.fetch(FetchDescriptor<Model>()) where model.missingSince == nil {
            if let serverID = model.trackedServerID, serverIDs.contains(serverID) {
                model.missingSince = date
            }
        }
        try modelContext.save()
    }
}
