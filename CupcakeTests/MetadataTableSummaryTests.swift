import CupcakeModels
import Foundation
import Testing

@testable import Cupcake

struct MetadataTableSummaryTests {
    @Test func computesCountsAndRequiredEmptyCellsAcrossDefaultAndModifiers() {
        let mandatoryBlank = CachedMetadataColumn(
            serverID: 1,
            metadataTableServerID: 10,
            name: "characteristics[organism]",
            type: "characteristics",
            columnPosition: 0,
            value: nil,
            mandatory: true
        )
        let mandatoryPartial = CachedMetadataColumn(
            serverID: 2,
            metadataTableServerID: 10,
            name: "characteristics[tissue]",
            type: "characteristics",
            columnPosition: 1,
            value: nil,
            mandatory: true,
            modifiers: [MetadataColumnModifier(samples: "1-2", value: "liver")]
        )
        let mandatoryClearedOne = CachedMetadataColumn(
            serverID: 3,
            metadataTableServerID: 10,
            name: "characteristics[disease]",
            type: "characteristics",
            columnPosition: 2,
            value: "normal",
            mandatory: true,
            modifiers: [MetadataColumnModifier(samples: "3", value: "  ")]
        )
        let mandatoryNotApplicable = CachedMetadataColumn(
            serverID: 4,
            metadataTableServerID: 10,
            name: "characteristics[age]",
            type: "characteristics",
            columnPosition: 3,
            value: nil,
            notApplicable: true,
            mandatory: true
        )
        let hiddenMandatory = CachedMetadataColumn(
            serverID: 5,
            metadataTableServerID: 10,
            name: "comment[internal]",
            type: "comment",
            columnPosition: 4,
            value: nil,
            mandatory: true,
            hidden: true,
            staffOnly: true
        )
        let optionalStaff = CachedMetadataColumn(
            serverID: 6,
            metadataTableServerID: 10,
            name: "comment[instrument]",
            type: "comment",
            columnPosition: 5,
            value: nil,
            mandatory: false,
            staffOnly: true
        )

        let summary = MetadataTableSummary.compute(
            tableName: "HEp-3 Samples",
            sampleCount: 4,
            columns: [
                mandatoryBlank,
                mandatoryPartial,
                mandatoryClearedOne,
                mandatoryNotApplicable,
                hiddenMandatory,
                optionalStaff,
            ]
        )

        #expect(summary.tableName == "HEp-3 Samples")
        #expect(summary.sampleCount == 4)
        #expect(summary.columnCount == 6)
        #expect(summary.emptyRequiredCells == 4 + 2 + 1)
        #expect(summary.staffOnlyCount == 2)
    }

    @Test func handlesZeroSamplesAndNotAvailableRequiredColumn() {
        let mandatoryEmpty = CachedMetadataColumn(
            serverID: 10,
            metadataTableServerID: 20,
            name: "characteristics[organism]",
            type: "characteristics",
            columnPosition: 0,
            value: "",
            mandatory: true
        )
        let mandatoryNA = CachedMetadataColumn(
            serverID: 11,
            metadataTableServerID: 20,
            name: "characteristics[sex]",
            type: "characteristics",
            columnPosition: 1,
            value: nil,
            notAvailable: true,
            mandatory: true
        )

        let summary = MetadataTableSummary.compute(
            tableName: "Empty Table",
            sampleCount: 0,
            columns: [mandatoryEmpty, mandatoryNA]
        )

        #expect(summary.columnCount == 2)
        #expect(summary.emptyRequiredCells == 1)
        #expect(summary.staffOnlyCount == 0)
    }
}
