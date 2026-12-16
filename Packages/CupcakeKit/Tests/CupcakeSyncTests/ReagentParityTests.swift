import Foundation
import SwiftData
import Testing

@testable import CupcakeModels
@testable import CupcakeNetworking
@testable import CupcakeSync

@Suite("Reagent Parity & Scan Payload Tests", .serialized)
struct ReagentParityTests {
    @Test func parsesWebShareURLsAndCupcakeURIs() {
        #expect(
            CupcakeScanPayloadParser.parse("https://lab.example.org/storage/42?reagentId=99")
                == .storedReagent(serverID: 99, storageObjectServerID: 42)
        )
        #expect(
            CupcakeScanPayloadParser.parse("http://127.0.0.1:8003/cupcake/storage/42?reagentId=99")
                == .storedReagent(serverID: 99, storageObjectServerID: 42)
        )
        #expect(
            CupcakeScanPayloadParser.parse("https://lab.example.org/storage/42")
                == .storageObject(serverID: 42)
        )
        #expect(
            CupcakeScanPayloadParser.parse("https://lab.example.org/instruments/7")
                == .instrument(serverID: 7)
        )
        #expect(
            CupcakeScanPayloadParser.parse("cupcake://reagent/99?storage=42")
                == .storedReagent(serverID: 99, storageObjectServerID: 42)
        )
        #expect(
            CupcakeScanPayloadParser.parse("cupcake://storage/42")
                == .storageObject(serverID: 42)
        )
        #expect(
            CupcakeScanPayloadParser.parse("cupcake://instrument/7")
                == .instrument(serverID: 7)
        )
        #expect(
            CupcakeScanPayloadParser.parse("cupcake://action/next-step")
                == .benchAction(.nextStep)
        )
        #expect(
            CupcakeScanPayloadParser.parse("cupcake://annotation?session=12&id=34")
                == .sessionAnnotation(sessionServerID: 12, annotationServerID: 34)
        )
        #expect(
            CupcakeScanPayloadParser.parse("0012345678905")
                == .barcode("0012345678905")
        )
        #expect(CupcakeScanPayloadParser.parse("   ") == nil)
    }

    @Test func buildsCanonicalWebShareURLsAndOfflineFallbacks() {
        #expect(
            CupcakeScanPayloadParser.webOrigin(from: "https://lab.example.org/api/v1/")
                == "https://lab.example.org"
        )
        #expect(
            CupcakeScanPayloadParser.shareURL(
                serverBaseURLString: "http://127.0.0.1:8003/api/v1/",
                storedReagentServerID: 99,
                storageObjectServerID: 42
            )?.absoluteString == "http://127.0.0.1:8003/storage/42?reagentId=99"
        )
        #expect(
            CupcakeScanPayloadParser.shareURL(
                serverBaseURLString: nil,
                storedReagentServerID: 99,
                storageObjectServerID: 42
            )?.absoluteString == "cupcake://reagent/99?storage=42"
        )
        #expect(
            CupcakeScanPayloadParser.shareURL(
                serverBaseURLString: "https://lab.example.org/api/v1",
                storageObjectServerID: 42
            )?.absoluteString == "https://lab.example.org/storage/42"
        )
        #expect(
            CupcakeScanPayloadParser.shareURL(
                serverBaseURLString: "https://lab.example.org/api/v1",
                instrumentServerID: 7
            )?.absoluteString == "https://lab.example.org/instruments/7"
        )
    }

    @Test func updateStoredReagentRequestEncodesNullsAndSnakeCase() throws {
        let request = UpdateStoredReagentRequest(
            storageObject: 15,
            barcode: nil,
            expirationDate: "2027-06-01",
            lowStockThreshold: nil,
            molecularWeight: nil,
            notes: "Moved to freezer B",
            shareable: true,
            accessAll: false,
            accessUsers: [2, 5],
            accessLabGroups: [8],
            notifyOnLowStock: true,
            pngBase64: nil
        )
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let data = try encoder.encode(request)
        let dict = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(dict["storage_object"] as? Int == 15)
        #expect(dict["barcode"] is NSNull)
        #expect(dict["molecular_weight"] is NSNull)
        #expect(dict["low_stock_threshold"] is NSNull)
        #expect(dict["expiration_date"] as? String == "2027-06-01")
        #expect(dict["shareable"] as? Bool == true)
        #expect(dict["access_all"] as? Bool == false)
        #expect(dict["access_users"] as? [Int] == [2, 5])
        #expect(dict["access_lab_groups"] as? [Int] == [8])
        #expect(dict["notify_on_low_stock"] as? Bool == true)
    }
}

extension SyncServiceTests {
    @Test func syncsStoredReagentUpdateDeleteAndLinkedAction() async throws {
        let schema = Schema([
            CachedRecordAuthor.self, CachedStorageObject.self,
            CachedReagent.self,
            CachedStoredReagent.self,
            CachedReagentAction.self,
            CachedMetadataTable.self,
            CachedMetadataColumn.self,
            OutboxEntry.self,
        ])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])

        let context = ModelContext(container)
        let reagent = CachedStoredReagent(
            serverID: 55,
            reagentServerID: 10,
            reagentName: "Trypsin Gold",
            reagentUnit: "ug",
            storageObjectServerID: 7,
            storageObjectName: "Shelf B",
            quantity: 100,
            currentQuantity: 80,
            barcode: "TG-999",
            notes: "Updated note",
            shareable: true,
            accessAll: false,
            accessUsers: [3],
            accessLabGroups: [9],
            notifyOnLowStock: true
        )
        context.insert(reagent)
        let action = CachedReagentAction(
            storedReagentClientID: reagent.clientID,
            actionType: "reserve",
            quantity: 20,
            notes: "Bench scan",
            sessionServerID: 101,
            stepServerID: 202,
            stepReagentServerID: 303
        )
        context.insert(action)
        try context.save()

        final class RequestLog: @unchecked Sendable {
            var methods: [String] = []
            var paths: [String] = []
            var bodies: [[String: Any]] = []
        }
        let log = RequestLog()

        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.protocolClasses = [StubURLProtocol.self]
        StubURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"
            log.methods.append(method)
            log.paths.append(path)
            if let body = request.httpBody ?? request.httpBodyStream.map({ stream in
                stream.open()
                defer { stream.close() }
                var data = Data()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    if count > 0 { data.append(buffer, count: count) } else { break }
                }
                return data
            }), let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
                log.bodies.append(json)
            } else {
                log.bodies.append([:])
            }

            if method == "PATCH" && path.contains("stored-reagents/55") {
                let responseJSON = """
                {"id":55,"reagent":10,"reagent_name":"Trypsin Gold","reagent_unit":"ug","storage_object":7,"storage_object_name":"Shelf B","quantity":100.0,"current_quantity":80.0,"barcode":"TG-999","notes":"Updated note","shareable":true,"access_all":false,"access_users":[3],"access_lab_groups":[9],"notify_on_low_stock":true}
                """
                let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (resp, Data(responseJSON.utf8))
            }
            if method == "POST" && path.contains("reagent-actions") {
                let responseJSON = """
                {"id":88,"reagent":55,"action_type":"reserve","quantity":20.0,"notes":"Bench scan","session":101,"step":202,"step_reagent":303}
                """
                let resp = HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!
                return (resp, Data(responseJSON.utf8))
            }
            if method == "DELETE" && path.contains("stored-reagents/55") {
                let resp = HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!
                return (resp, Data())
            }
            let resp = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
            return (resp, Data())
        }

        let apiClient = APIClient(baseURL: URL(string: "http://127.0.0.1:8003/api/v1/")!, session: URLSession(configuration: sessionConfig))
        let sync = InventorySyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "tok" })

        let updated = try await sync.syncLocallyUpdatedStoredReagent(clientID: reagent.clientID)
        #expect(updated.barcode == "TG-999")
        #expect(updated.accessUsers == [3])
        #expect(updated.accessLabGroups == [9])

        let actionServerID = try await sync.syncLocallyCreatedReagentAction(clientID: action.clientID)
        #expect(actionServerID == 88)
        #expect(log.bodies.last?["session"] as? Int == 101)
        #expect(log.bodies.last?["step"] as? Int == 202)
        #expect(log.bodies.last?["step_reagent"] as? Int == 303)

        try await sync.deleteStoredReagent(serverID: 55)
        let verifyContext = ModelContext(container)
        let remaining = try verifyContext.fetch(FetchDescriptor<CachedStoredReagent>())
        #expect(remaining.isEmpty)
    }
}
