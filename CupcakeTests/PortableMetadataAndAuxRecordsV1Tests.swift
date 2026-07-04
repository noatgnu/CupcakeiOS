import CupcakeModels
import Foundation
import Testing

@testable import Cupcake

struct PortableMetadataAndAuxRecordsV1Tests {
    @Test func metadataTablePreservesSyncedAndOfflineNegativeColumns() throws {
        let table = CachedMetadataTable(
            serverID: 70,
            name: "Cohort SDRF",
            tableDescription: "Human samples",
            sampleCount: 12,
            version: "1.0",
            ownerUsername: "lead",
            labGroupName: "Proteomics",
            isPublished: false,
            canEdit: true
        )
        let syncedCol = CachedMetadataColumn(
            serverID: 701,
            metadataTableServerID: 70,
            name: "organism",
            displayName: "Organism",
            type: "characteristics",
            columnPosition: 0,
            value: "Homo sapiens",
            modifiers: [MetadataColumnModifier(samples: "1-6", value: "Mus musculus")]
        )
        let localCol = CachedMetadataColumn(
            serverID: -1,
            metadataTableServerID: 70,
            name: "treatment",
            type: "factor_value",
            columnPosition: 1,
            value: "DMSO"
        )
        let record = try PortableMetadataTableRecordV1(exporting: table, columns: [localCol, syncedCol])
        let decoded = try PortableMetadataTableRecordV1.decode(line: JSONEncoder().encode(record))
        #expect(decoded == record)
        #expect(decoded.columns.count == 2)
        #expect(decoded.columns[0].sourceServerId == "701")
        #expect(decoded.columns[0].localTempColumnId == nil)
        #expect(decoded.columns[1].sourceServerId == nil)
        #expect(decoded.columns[1].localTempColumnId == "-1")
    }

    @Test func templatesFavouritesPoolsRatingsVariationsFoldersAndProvenanceRoundTrip() throws {
        let groupID = try PortableLabGroupRecordV1.localID(forServerID: 10)
        let template = CachedMetadataTableTemplate(
            serverID: 80,
            name: "MS Proteomics",
            visibility: "public",
            isDefault: true,
            columnCount: 8,
            labGroupServerID: 10,
            schemaNames: ["ms-proteomics"]
        )
        let templateRec = try PortableMetadataTableTemplateRecordV1(exporting: template, resolvedLabGroupID: groupID)
        #expect(try PortableMetadataTableTemplateRecordV1.decode(line: JSONEncoder().encode(templateRec)) == templateRec)

        let fav = CachedFavouriteMetadataOption(
            serverID: 81,
            name: "organism",
            type: "characteristics",
            value: "Homo sapiens",
            labGroupID: 10,
            labGroupName: "Proteomics",
            isGlobal: false
        )
        let favRec = try PortableFavouriteMetadataOptionRecordV1(exporting: fav, resolvedLabGroupID: groupID)
        #expect(try PortableFavouriteMetadataOptionRecordV1.decode(line: JSONEncoder().encode(favRec)) == favRec)

        let tableID = PortableMetadataTableRecordV1.localID(forCacheKey: "table:70")
        let pool = CachedSamplePool(
            serverID: 82,
            metadataTableServerID: 70,
            poolName: "Ref Pool",
            pooledOnlySamples: [1, 2],
            pooledAndIndependentSamples: [3],
            isReference: true,
            sdrfValue: "SN=1,2,3",
            totalSamples: 3
        )
        let poolRec = try PortableSamplePoolRecordV1(exporting: pool, resolvedTableID: tableID)
        #expect(try PortableSamplePoolRecordV1.decode(line: JSONEncoder().encode(poolRec)) == poolRec)

        let protoID = UUID().uuidString.lowercased()
        let rating = CachedProtocolRating(protocolServerID: 12, serverID: 83, complexityRating: 4, durationRating: 3)
        let ratingRec = try PortableProtocolRatingRecordV1(exporting: rating, resolvedProtocolID: protoID)
        #expect(try PortableProtocolRatingRecordV1.decode(line: JSONEncoder().encode(ratingRec)) == ratingRec)

        let stepID = UUID().uuidString.lowercased()
        let sessionID = UUID().uuidString.lowercased()
        let variation = CachedStepVariation(serverID: 84, stepServerID: 101, sessionServerID: 201, variationDescription: "30 min instead of 15", variationDuration: 1800)
        let varRec = try PortableStepVariationRecordV1(exporting: variation, resolvedStepID: stepID, resolvedSessionID: sessionID)
        #expect(try PortableStepVariationRecordV1.decode(line: JSONEncoder().encode(varRec)) == varRec)

        let folder = CachedAnnotationFolder(serverID: 85, folderName: "Gel Images", sessionServerID: 201, childFoldersCount: 0, annotationsCount: 1)
        let folderRec = try PortableAnnotationFolderRecordV1(exporting: folder, resolvedSessionID: sessionID)
        #expect(try PortableAnnotationFolderRecordV1.decode(line: JSONEncoder().encode(folderRec)) == folderRec)

        let folderAnn = CachedFolderAnnotation(serverID: 86, folderServerID: 85, annotationText: "Band visible", annotationType: "text")
        let folderAnnRec = try PortableFolderAnnotationRecordV1(exporting: folderAnn, resolvedFolderID: folderRec.id)
        #expect(try PortableFolderAnnotationRecordV1.decode(line: JSONEncoder().encode(folderAnnRec)) == folderAnnRec)

        let meta = InstanceMetadata(currentUserID: 5, isStaff: true, baseURLString: "https://cupcake.example.org", username: "researcher")
        let provRec = try PortableNotebookProvenanceRecordV1(exporting: meta)
        let decodedProv = try PortableNotebookProvenanceRecordV1.decode(line: JSONEncoder().encode(provRec))
        #expect(decodedProv == provRec)
        #expect(decodedProv.baseUrl == "https://cupcake.example.org")
    }
}
