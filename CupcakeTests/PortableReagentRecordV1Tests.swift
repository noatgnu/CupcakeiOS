import CupcakeModels
import Foundation
import Testing

@testable import Cupcake

struct PortableReagentRecordV1Tests {
    @Test @MainActor
    func exportsDefinitionAndStepLinkWithSeparateSourceIds() throws {
        let reagent = CachedReagent(
            serverID: Int64.max, name: "Buffer", unit: "µL", createdAt: Date(timeIntervalSince1970: 1.5)
        )
        let link = CachedStepReagent(
            serverID: 15, stepClientID: UUID(), reagentClientID: reagent.clientID,
            quantity: 5.25, scalable: true, scalableFactor: 1.5
        )
        let exportedReagent = try PortableReagentRecordV1(exporting: reagent)
        let exportedLink = try PortableStepReagentRecordV1(exporting: link)
        #expect(exportedReagent.id == exportedLink.reagentId)
        #expect(exportedLink.stepId == link.stepClientID.uuidString.lowercased())
        #expect(exportedReagent.sourceServerId == "9223372036854775807")
        #expect(exportedLink.sourceServerId == "15")
        #expect(exportedReagent.unit == "µL")
        #expect(exportedReagent.createdAtUnixMs == 1_500)
        #expect(exportedLink.scalableFactor == 1.5)
        #expect(try PortableReagentRecordV1.decode(line: JSONEncoder().encode(exportedReagent)) == exportedReagent)
        #expect(try PortableStepReagentRecordV1.decode(line: JSONEncoder().encode(exportedLink)) == exportedLink)
        link.quantity = .nan
        #expect(throws: PortableStepReagentRecordV1.ValidationError.invalidQuantity) {
            try PortableStepReagentRecordV1(exporting: link)
        }
    }

    @Test func readsARecordPairWithIndependentLinkAndDefinitionIDs() throws {
        let reagent = #"{"id":"465b10fd-2fd4-39b3-a609-121d1113f3f5","sourceServerId":"9223372036854775807","name":"Buffer","unit":"µL"}"#
        let link = #"{"id":"00000000-0000-0000-0000-000000000001","sourceServerId":"15","stepId":"00000000-0000-0000-0000-000000000002","reagentId":"465b10fd-2fd4-39b3-a609-121d1113f3f5","quantity":5.25,"scalable":true,"scalableFactor":1.5}"#
        let definition = try PortableReagentRecordV1.decode(line: Data(reagent.utf8))
        let decodedLink = try PortableStepReagentRecordV1.decode(line: Data(link.utf8))
        #expect(definition.id == decodedLink.reagentId)
        #expect(definition.createdAtUnixMs == nil)
        #expect(decodedLink.quantity == 5.25)

        let damaged = link.replacingOccurrences(of: "\"15\"", with: "\"015\"")
        #expect(throws: PortableStepReagentRecordV1.ValidationError.invalidIdentifier) {
            try PortableStepReagentRecordV1.decode(line: Data(damaged.utf8))
        }
    }
}
