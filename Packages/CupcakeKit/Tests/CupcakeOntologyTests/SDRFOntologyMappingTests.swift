import CupcakeModels
import Foundation
import SwiftData
import Testing

@testable import CupcakeOntology

@Suite("SDRFOntologyMapping")
struct SDRFOntologyMappingTests {
    @Test("SDRF ontology names map to the offline store, with term types from the column name")
    func mapsSDRFNames() {
        #expect(SDRFOntologyMapping.queries(forOntologyName: "ncbitaxon", columnName: "characteristics[organism]") == [
            OfflineOntologyQuery(typeKey: "species"), OfflineOntologyQuery(typeKey: "ncbi_taxonomy"),
        ])
        #expect(SDRFOntologyMapping.queries(forOntologyName: "cl", columnName: "characteristics[cell type]") == [OfflineOntologyQuery(typeKey: "cell_ontology")])
        #expect(SDRFOntologyMapping.queries(forOntologyName: "ms", columnName: "comment[instrument]") == [
            OfflineOntologyQuery(typeKey: "ms_unique_vocabularies", termType: "instrument"),
        ])
        #expect(SDRFOntologyMapping.queries(forOntologyName: "ms", columnName: "comment[cleavage agent details]") == [
            OfflineOntologyQuery(typeKey: "ms_unique_vocabularies", termType: "cleavage agent"),
        ])
        #expect(SDRFOntologyMapping.queries(forOntologyName: "efo", columnName: "characteristics[developmental stage]") == [
            OfflineOntologyQuery(typeKey: "ms_unique_vocabularies", termType: "developmental stage"),
        ])
        #expect(SDRFOntologyMapping.queries(forOntologyName: "pato", columnName: "characteristics[sex]") == [
            OfflineOntologyQuery(typeKey: "ms_unique_vocabularies", termType: "sex"),
        ])
        #expect(SDRFOntologyMapping.queries(forOntologyName: "uberon", columnName: "characteristics[organism part]") == [OfflineOntologyQuery(typeKey: "uberon")])
        #expect(SDRFOntologyMapping.queries(forOntologyName: "species", columnName: "anything") == [OfflineOntologyQuery(typeKey: "species")])
        #expect(SDRFOntologyMapping.queries(forOntologyName: "ncit", columnName: "characteristics[disease]").isEmpty)
    }

    @Test("A term type filter keeps only matching vocabulary terms")
    func termTypeFilter() async throws {
        let container = try CupcakeOntologyStore.makeContainer(inMemoryOnly: true)
        let context = ModelContext(container)
        context.insert(CachedMSUniqueVocabularies(accession: "MS:1001911", name: "Q Exactive", vocabularyDefinition: nil, termType: "instrument"))
        context.insert(CachedMSUniqueVocabularies(accession: "MS:1000133", name: "Q collision", vocabularyDefinition: nil, termType: "dissociation method"))
        try context.save()
        let service = OfflineOntologySearchService(modelContainer: container)

        let instrument = OfflineOntologyQuery(typeKey: "ms_unique_vocabularies", termType: "instrument")
        let unfiltered = OfflineOntologyQuery(typeKey: "ms_unique_vocabularies")
        let buckets = try await service.search(text: "Q ", queries: [instrument, unfiltered], matchType: .startsWith)

        #expect(buckets[instrument]?.count == 1)
        #expect(buckets[unfiltered]?.count == 2)
        #expect(try await service.hasTerms(typeKey: "ms_unique_vocabularies"))
        #expect(try await !service.hasTerms(typeKey: "cell_ontology"))
    }
}
