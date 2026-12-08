import CupcakeModels
import Foundation
import Testing

@Suite
struct NDEFCodecTests {
    @Test
    func encodesAndDecodesStandardURIPrefixesAndCupcakeScheme() throws {
        let httpsURI = "https://lab.example.org/storage/12?reagentId=77"
        let httpsPayload = try #require(CupcakeNDEFCodec.encodeURIPayload(httpsURI))
        #expect(httpsPayload.first == 0x04)
        #expect(CupcakeNDEFCodec.decodeURIPayload(httpsPayload) == httpsURI)

        let httpURI = "http://127.0.0.1:8003/instruments/5"
        let httpPayload = try #require(CupcakeNDEFCodec.encodeURIPayload(httpURI))
        #expect(httpPayload.first == 0x03)
        #expect(CupcakeNDEFCodec.decodeURIPayload(httpPayload) == httpURI)

        let httpsWwwURI = "https://www.example.org/storage/9"
        let httpsWwwPayload = try #require(CupcakeNDEFCodec.encodeURIPayload(httpsWwwURI))
        #expect(httpsWwwPayload.first == 0x02)
        #expect(CupcakeNDEFCodec.decodeURIPayload(httpsWwwPayload) == httpsWwwURI)

        let cupcakeURI = "cupcake://reagent/77?storage=12"
        let cupcakePayload = try #require(CupcakeNDEFCodec.encodeURIPayload(cupcakeURI))
        #expect(cupcakePayload.first == 0x00)
        #expect(CupcakeNDEFCodec.decodeURIPayload(cupcakePayload) == cupcakeURI)
    }

    @Test
    func roundTripsScanPayloadsThroughNDEFRecords() throws {
        let reagentURI = CupcakeNDEFCodec.uriString(
            forStoredReagentServerID: 77,
            storageObjectServerID: 12,
            serverBaseURLString: "https://lab.example.org/api/v1/",
            mode: .webShareURL
        )
        let reagentRecord = try #require(CupcakeNDEFCodec.makeURIRecord(for: reagentURI))
        #expect(CupcakeNDEFCodec.parseScanPayload(from: [reagentRecord]) == .storedReagent(serverID: 77, storageObjectServerID: 12))

        let offlineReagentURI = CupcakeNDEFCodec.uriString(
            forStoredReagentServerID: 77,
            storageObjectServerID: 12,
            serverBaseURLString: "https://lab.example.org/api/v1/",
            mode: .offlineCupcakeURI
        )
        let offlineReagentRecord = try #require(CupcakeNDEFCodec.makeURIRecord(for: offlineReagentURI))
        #expect(CupcakeNDEFCodec.parseScanPayload(from: [offlineReagentRecord]) == .storedReagent(serverID: 77, storageObjectServerID: 12))

        let storageURI = CupcakeNDEFCodec.uriString(
            forStorageObjectServerID: 19,
            serverBaseURLString: nil,
            mode: .webShareURL
        )
        #expect(storageURI == "cupcake://storage/19")
        let storageRecord = try #require(CupcakeNDEFCodec.makeURIRecord(for: storageURI))
        #expect(CupcakeNDEFCodec.parseScanPayload(from: [storageRecord]) == .storageObject(serverID: 19))

        let instrumentURI = CupcakeNDEFCodec.uriString(
            forInstrumentServerID: 5,
            serverBaseURLString: "https://lab.example.org/api/v1/",
            mode: .webShareURL
        )
        let instrumentRecord = try #require(CupcakeNDEFCodec.makeURIRecord(for: instrumentURI))
        #expect(CupcakeNDEFCodec.parseScanPayload(from: [instrumentRecord]) == .instrument(serverID: 5))

        let actionRecord = try #require(CupcakeNDEFCodec.makeURIRecord(for: CupcakeScanPayloadParser.actionURI(for: .timerToggle).absoluteString))
        #expect(CupcakeNDEFCodec.parseScanPayload(from: [actionRecord]) == .benchAction(.timerToggle))
    }

    @Test
    func decodesTextRecordFallbackAndRejectsInvalidPayloads() {
        var textPayload = Data([0x02])
        textPayload.append(Data("en".utf8))
        textPayload.append(Data("7901234567890".utf8))
        let textRecord = CupcakeNDEFRecord(
            tnf: CupcakeNDEFRecord.tnfWellKnown,
            type: CupcakeNDEFRecord.textType,
            payload: textPayload
        )
        #expect(CupcakeNDEFCodec.decodeTextPayload(textPayload) == "7901234567890")
        #expect(CupcakeNDEFCodec.parseScanPayload(from: [textRecord]) == .barcode("7901234567890"))

        #expect(CupcakeNDEFCodec.encodeURIPayload("   ") == nil)
        #expect(CupcakeNDEFCodec.decodeURIPayload(Data()) == nil)
        #expect(CupcakeNDEFCodec.decodeURIPayload(Data([0xFF, 0x41])) == nil)
        #expect(CupcakeNDEFCodec.estimatedNDEFMessageByteSize(for: "cupcake://reagent/77") > 10)
        #expect(CupcakeNDEFCodec.estimatedNDEFMessageByteSize(for: "cupcake://reagent/77") < 137)
    }
}
