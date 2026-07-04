import CupcakeOntology
import Testing

struct SDRFColumnOntologyMappingTests {
    @Test
    func instrumentColumnMapsToMSUniqueVocabulariesInstrument() {
        let config = SDRFColumnOntologyMapping.defaultConfig(for: "comment[instrument]")
        #expect(config?.ontologyType == "ms_unique_vocabularies")
        #expect(config?.customFilters?["ms_unique_vocabularies"]?["term_type"] == "instrument")
    }

    @Test
    func columnNameLookupIsCaseInsensitiveAndTrimmed() {
        let config = SDRFColumnOntologyMapping.defaultConfig(for: "  Characteristics[Organism] ")
        #expect(config?.ontologyType == "species")
        #expect(config?.customFilters == nil)
    }

    @Test
    func unknownColumnReturnsNil() {
        #expect(SDRFColumnOntologyMapping.defaultConfig(for: "comment[custom_note]") == nil)
    }

    @Test
    func formatsNameAndAccessionAsSDRFNTAC() {
        let formatted = SDRFColumnOntologyMapping.formatSuggestionValue(
            displayName: "LTQ Orbitrap Velos",
            name: "LTQ Orbitrap Velos",
            accession: "MS:1001742"
        )
        #expect(formatted == "NT=LTQ Orbitrap Velos;AC=MS:1001742")
    }

    @Test
    func formatsNameWithoutAccessionAsPlainName() {
        let formatted = SDRFColumnOntologyMapping.formatSuggestionValue(
            displayName: "Homo sapiens",
            name: nil,
            accession: nil
        )
        #expect(formatted == "Homo sapiens")
    }
}
