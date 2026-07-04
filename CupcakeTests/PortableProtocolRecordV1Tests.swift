import CupcakeModels
import Foundation
import Testing

@testable import Cupcake

struct PortableProtocolRecordV1Tests {
    @Test @MainActor
    func exportsOrderedSectionsAndStepsWithExactDescriptionsAndDurations() throws {
        let model = CachedProtocol(serverID: Int64.max, protocolTitle: "Example", enabled: true, ownerServerID: 7)
        let preparation = CachedProtocolSection(order: 0)
        let final = CachedProtocolSection(order: 1)
        preparation.steps = [
            CachedProtocolStep(stepDescription: "Finish", order: 2),
            CachedProtocolStep(serverID: 20, stepDescription: "<p>Prepare %5.quantity%</p>", order: 1, stepDuration: 90)
        ]
        model.sections = [final, preparation]

        let record = try PortableProtocolRecordV1(exporting: model)
        #expect(record.sections.map(\.order) == [0, 1])
        #expect(record.sections[0].steps.map(\.order) == [1, 2])
        #expect(record.sections[0].steps[0].description == "<p>Prepare %5.quantity%</p>")
        #expect(record.sections[0].steps[0].durationSeconds == 90)
        #expect(record.sections[0].steps[0].sourceServerId == "20")
        #expect(record.source.serverId == "9223372036854775807")
        #expect(record.source.ownerServerId == "7")
        #expect(try PortableProtocolRecordV1.decode(line: JSONEncoder().encode(record)) == record)
    }

    @Test func readsOptionalSourceFieldsAndRejectsDuplicateStepIDs() throws {
        let fixture = #"{"id":"00000000-0000-0000-0000-000000000001","title":"Example","enabled":true,"isLocallyAuthored":false,"createdAtUnixMs":0,"updatedAtUnixMs":1,"source":{},"sections":[{"id":"00000000-0000-0000-0000-000000000002","order":0,"steps":[{"id":"00000000-0000-0000-0000-000000000003","description":"Prepare","order":0},{"id":"00000000-0000-0000-0000-000000000004","description":"Finish","order":0,"durationSeconds":0}]}]}"#
        let record = try PortableProtocolRecordV1.decode(line: Data(fixture.utf8))
        #expect(record.source.editorServerIds == nil)
        #expect(record.sections[0].steps.map(\.durationSeconds) == [nil, 0])

        let duplicate = fixture.replacingOccurrences(of: "00000000-0000-0000-0000-000000000004", with: "00000000-0000-0000-0000-000000000003")
        #expect(throws: PortableProtocolRecordV1.ValidationError.duplicateIdentifier) {
            try PortableProtocolRecordV1.decode(line: Data(duplicate.utf8))
        }
    }
}
