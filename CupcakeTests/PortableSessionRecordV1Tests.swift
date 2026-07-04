import CupcakeModels
import Foundation
import Testing

@testable import Cupcake

struct PortableSessionRecordV1Tests {
    @Test @MainActor
    func preservesLegacyProtocolAndSeparateServerIDs() throws {
        let protocolId = try #require(UUID(uuidString: "a0000000-0000-0000-0000-000000000001"))
        let session = CachedSession(
            serverID: Int64.max, name: "Offline session", enabled: true, isRunning: nil, status: "draft",
            projectServerIDs: [], protocolServerIDs: [42], primaryProtocolClientID: protocolId,
            createdAt: Date(timeIntervalSince1970: 1.5)
        )
        let record = try PortableSessionRecordV1(exporting: session)
        #expect(record.protocolIds == ["a0000000-0000-0000-0000-000000000001"])
        #expect(record.source.protocolServerIds == ["42"])
        #expect(record.source.serverId == "9223372036854775807")
        #expect(record.source.projectServerIds == [])
        #expect(record.isLocallyAuthored == nil)
        #expect(record.createdAtUnixMs == 1_500)
        #expect(try PortableSessionRecordV1.decode(line: JSONEncoder().encode(record)) == record)
    }

    @Test func decodesOlderOptionalFieldsAndRejectsInvalidSourceIDs() throws {
        let json = #"{"id":"00000000-0000-0000-0000-000000000001","enabled":false,"status":"draft","createdAtUnixMs":0,"protocolIds":[],"source":{"protocolServerIds":["42"]}}"#
        let record = try PortableSessionRecordV1.decode(line: Data(json.utf8))
        #expect(record.source.projectServerIds == nil)
        #expect(record.isRunning == nil)
        let damaged = json.replacingOccurrences(of: "\"42\"", with: "\"042\"")
        #expect(throws: PortableSessionRecordV1.ValidationError.invalidIdentifier) {
            try PortableSessionRecordV1.decode(line: Data(damaged.utf8))
        }
    }
}
