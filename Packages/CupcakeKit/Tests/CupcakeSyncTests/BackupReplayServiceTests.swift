import CupcakeNetworking
import CupcakeSync
import Foundation
import Testing

extension SyncServiceTests {
    private func replayService(token: String? = "test-token") -> BackupReplayService {
        let client = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        return BackupReplayService(apiClient: client, deviceToken: { token })
    }

    private func jsonResponse(_ request: URLRequest, status: Int = 200, _ body: String) -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
    }

    @Test("Replay policy defaults to blocked when the server does not report it")
    func replayPolicyDefaultsToBlocked() async throws {
        StubURLProtocol.handler = { request in
            #expect(request.url?.path.hasSuffix("/site-config/public") == true)
            return self.jsonResponse(request, #"{"site_name": "CUPCAKE"}"#)
        }
        #expect(try await replayService().policy() == .blocked)

        StubURLProtocol.handler = { request in
            self.jsonResponse(request, #"{"backup_cross_account_replay": "admin_approval"}"#)
        }
        #expect(try await replayService().policy() == .adminApproval)
    }

    @Test("Creating a replay request keeps operation type names unchanged")
    func createReplayRequestSendsRawSummary() async throws {
        let captured = CapturedBody()
        StubURLProtocol.handler = { request in
            captured.data = request.httpBody ?? request.httpBodyStream?.readAllData()
            #expect(request.value(forHTTPHeaderField: "Authorization") == "DeviceToken test-token")
            return self.jsonResponse(request, status: 201, #"{"id": 4, "status": "pending", "operation_ids": ["a"], "source_username": "john.doe", "decision_note": "", "decided_by_username": null, "expires_at": null}"#)
        }

        let created = try await replayService().createRequest(
            sourceUsername: "john.doe",
            backupCreatedAt: Date(timeIntervalSince1970: 0),
            operationIDs: ["a"],
            operationSummary: ["createTextAnnotation": 1],
            reason: "Restoring offline notes"
        )

        #expect(created.id == 4)
        #expect(created.replayStatus == .pending)
        let body = try #require(captured.data.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        #expect((body["operation_summary"] as? [String: Int]) == ["createTextAnnotation": 1])
        #expect(body["source_username"] as? String == "john.doe")
        #expect(body["backup_created_at"] as? String == "1970-01-01T00:00:00Z")
    }

    @Test("Marking a stale approval used reports that it is no longer valid")
    func markUsedConflictIsReported() async throws {
        StubURLProtocol.handler = { request in
            self.jsonResponse(request, status: 409, #"{"status": "Only an approved, unexpired request can be used."}"#)
        }

        await #expect(throws: BackupReplayServiceError.approvalNoLongerValid) {
            _ = try await replayService().markUsed(id: 4)
        }
    }

    @Test("Deleted resource lookup parses who deleted what and when")
    func deletedResourceLookupParsesResults() async throws {
        StubURLProtocol.handler = { request in
            self.jsonResponse(request, #"{"results": [{"type": "session", "id": 7, "deleted_at": "2026-12-15T10:00:00.123456Z", "deleted_by": "jane.doe"}]}"#)
        }

        let rows = try await replayService().lookupDeletedResources([(type: "session", id: 7)])

        #expect(rows.count == 1)
        #expect(rows.first?.deletedBy == "jane.doe")
        #expect(rows.first?.deletedDate != nil)
        await #expect(throws: BackupReplayServiceError.noDeviceToken) {
            _ = try await replayService(token: nil).lookupDeletedResources([(type: "session", id: 7)])
        }
    }

    @Test("Availability check removes duplicates, sends at most 200 per request and parses every result")
    func availabilityCheckBatchesAndParses() async throws {
        let batches = CapturedBatches()
        StubURLProtocol.handler = { request in
            let body = request.httpBody ?? request.httpBodyStream.map { stream -> Data in
                stream.open()
                defer { stream.close() }
                var data = Data()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    if count <= 0 { break }
                    data.append(buffer, count: count)
                }
                return data
            } ?? Data()
            let items = ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])?["items"] as? [[String: Any]] ?? []
            batches.sizes.append(items.count)
            let rows = items.map { item -> String in
                let id = item["id"] as? Int ?? 0
                return id == 1
                    ? #"{"type": "session", "id": 1, "status": "deleted", "can_change": false, "deleted_at": "2026-12-15T10:00:00Z", "deleted_by": "jane.doe", "owner_id": 42}"#
                    : #"{"type": "session", "id": \#(id), "status": "available", "can_change": true, "deleted_at": null, "deleted_by": null}"#
            }
            return self.jsonResponse(request, #"{"results": ["# + rows.joined(separator: ",") + "]}")
        }
        let items = (1...250).map { (type: "session", id: Int64($0)) } + [(type: "session", id: 1)]

        let rows = try await replayService().checkAvailability(items)

        #expect(batches.sizes == [200, 50])
        #expect(rows.count == 250)
        #expect(rows.first { $0.id == 1 }?.isDeleted == true)
        #expect(rows.first { $0.id == 1 }?.deletedDate != nil)
        #expect(rows.first { $0.id == 1 }?.ownerId == 42)
        #expect(rows.first { $0.id == 2 }?.ownerId == nil)
        #expect(rows.first { $0.id == 2 }?.isAvailable == true)
        #expect(rows.first { $0.id == 2 }?.canChange == true)
    }
}

private final class CapturedBatches: @unchecked Sendable {
    var sizes: [Int] = []
}

private final class CapturedBody: @unchecked Sendable {
    var data: Data?
}
