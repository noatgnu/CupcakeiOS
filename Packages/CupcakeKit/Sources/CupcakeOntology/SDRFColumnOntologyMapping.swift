import Foundation

public struct SDRFColumnOntologyConfig: Equatable, Sendable {
    public let ontologyType: String
    public let customFilters: [String: [String: String]]?

    public init(ontologyType: String, customFilters: [String: [String: String]]? = nil) {
        self.ontologyType = ontologyType
        self.customFilters = customFilters
    }
}

public enum SDRFColumnOntologyMapping {
    public static func defaultConfig(for columnName: String) -> SDRFColumnOntologyConfig? {
        switch columnName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "characteristics[organism]":
            return SDRFColumnOntologyConfig(ontologyType: "species")
        case "characteristics[disease]":
            return SDRFColumnOntologyConfig(ontologyType: "human_disease")
        case "characteristics[organism part]":
            return SDRFColumnOntologyConfig(ontologyType: "tissue")
        case "characteristics[cell type]":
            return SDRFColumnOntologyConfig(ontologyType: "cell_ontology")
        case "comment[instrument]":
            return SDRFColumnOntologyConfig(
                ontologyType: "ms_unique_vocabularies",
                customFilters: ["ms_unique_vocabularies": ["term_type": "instrument"]]
            )
        case "comment[modification parameters]":
            return SDRFColumnOntologyConfig(ontologyType: "unimod")
        case "comment[ms2 analyzer type]":
            return SDRFColumnOntologyConfig(
                ontologyType: "ms_unique_vocabularies",
                customFilters: ["ms_unique_vocabularies": ["term_type": "mass analyzer type"]]
            )
        case "comment[cleavage agent details]":
            return SDRFColumnOntologyConfig(
                ontologyType: "ms_unique_vocabularies",
                customFilters: ["ms_unique_vocabularies": ["term_type": "cleavage agent"]]
            )
        case "characteristics[ancestry category]":
            return SDRFColumnOntologyConfig(
                ontologyType: "ms_unique_vocabularies",
                customFilters: ["ms_unique_vocabularies": ["term_type": "ancestral category"]]
            )
        case "characteristics[sex]":
            return SDRFColumnOntologyConfig(
                ontologyType: "ms_unique_vocabularies",
                customFilters: ["ms_unique_vocabularies": ["term_type": "sex"]]
            )
        case "characteristics[developmental stage]":
            return SDRFColumnOntologyConfig(
                ontologyType: "ms_unique_vocabularies",
                customFilters: ["ms_unique_vocabularies": ["term_type": "developmental stage"]]
            )
        case "comment[label]":
            return SDRFColumnOntologyConfig(
                ontologyType: "ms_unique_vocabularies",
                customFilters: ["ms_unique_vocabularies": ["term_type": "sample attribute"]]
            )
        default:
            return nil
        }
    }

    public static func formatSuggestionValue(displayName: String, name: String?, accession: String?) -> String {
        let resolvedName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedAccession = accession?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let resolvedName, !resolvedName.isEmpty {
            if let resolvedAccession, !resolvedAccession.isEmpty {
                return "NT=\(resolvedName);AC=\(resolvedAccession)"
            }
            return resolvedName
        }
        return displayName
    }
}
