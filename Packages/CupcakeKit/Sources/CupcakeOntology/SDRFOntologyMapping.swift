import Foundation

public struct OfflineOntologyQuery: Hashable, Sendable {
    public let typeKey: String
    public let termType: String?

    public init(typeKey: String, termType: String? = nil) {
        self.typeKey = typeKey
        self.termType = termType
    }
}

public enum SDRFOntologyMapping {
    private static let storeTypeKeys: Set<String> = [
        CachedTissue.typeKey, CachedSpecies.typeKey, CachedHumanDisease.typeKey, CachedSubcellularLocation.typeKey,
        CachedUnimod.typeKey, CachedMSUniqueVocabularies.typeKey, CachedNCBITaxonomy.typeKey, CachedChEBICompound.typeKey,
        CachedMondoDisease.typeKey, CachedUberonAnatomy.typeKey, CachedCellOntology.typeKey, CachedPSIMSOntology.typeKey,
        CachedBTOTerm.typeKey, CachedDiseaseOntologyTerm.typeKey,
    ]

    private static let vocabulary = CachedMSUniqueVocabularies.typeKey

    private static let efoHints: [(String, String)] = [
        ("cell line", "cell line"),
        ("developmental stage", "developmental stage"),
        ("enrichment", "enrichment process"),
    ]

    private static let msHints: [(String, String)] = [
        ("instrument", "instrument"),
        ("analyzer", "mass analyzer type"),
        ("cleavage", "cleavage agent"),
        ("dissociation", "dissociation method"),
        ("reduction", "reduction reagent"),
        ("alkylation", "alkylation reagent"),
    ]

    public static func queries(forOntologyName name: String, columnName: String) -> [OfflineOntologyQuery] {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let column = columnName.lowercased()
        switch key {
        case "ncbitaxon":
            return [OfflineOntologyQuery(typeKey: CachedSpecies.typeKey), OfflineOntologyQuery(typeKey: CachedNCBITaxonomy.typeKey)]
        case "cl":
            return [OfflineOntologyQuery(typeKey: CachedCellOntology.typeKey)]
        case "mondo":
            return [OfflineOntologyQuery(typeKey: CachedHumanDisease.typeKey), OfflineOntologyQuery(typeKey: CachedMondoDisease.typeKey)]
        case "psi-ms":
            return [OfflineOntologyQuery(typeKey: CachedPSIMSOntology.typeKey)]
        case "pride":
            return [OfflineOntologyQuery(typeKey: vocabulary, termType: "sample attribute")]
        case "clo":
            return [OfflineOntologyQuery(typeKey: vocabulary, termType: "cell line")]
        case "hancestro":
            return [OfflineOntologyQuery(typeKey: vocabulary, termType: "ancestral category")]
        case "pato":
            return [OfflineOntologyQuery(typeKey: vocabulary, termType: "sex")]
        case "efo":
            return [OfflineOntologyQuery(typeKey: vocabulary, termType: hint(in: column, from: efoHints))]
        case "ms":
            return [OfflineOntologyQuery(typeKey: vocabulary, termType: hint(in: column, from: msHints))]
        default:
            return storeTypeKeys.contains(key) ? [OfflineOntologyQuery(typeKey: key)] : []
        }
    }

    public static func query(typeKey: String, customFilters filters: [String: [String: String]]?) -> OfflineOntologyQuery {
        OfflineOntologyQuery(typeKey: typeKey, termType: filters?[typeKey]?["term_type"])
    }

    private static func hint(in column: String, from hints: [(String, String)]) -> String? {
        hints.first { column.contains($0.0) }?.1
    }
}
