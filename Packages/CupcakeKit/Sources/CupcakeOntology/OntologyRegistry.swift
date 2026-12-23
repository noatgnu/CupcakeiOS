import Foundation
import SwiftData

public enum OntologyRegistry {
    public static let allModelTypes: [any PersistentModel.Type] = [
        CachedTissue.self,
        CachedSpecies.self,
        CachedHumanDisease.self,
        CachedSubcellularLocation.self,
        CachedUnimod.self,
        CachedMSUniqueVocabularies.self,
        CachedNCBITaxonomy.self,
        CachedChEBICompound.self,
        CachedMondoDisease.self,
        CachedUberonAnatomy.self,
        CachedCellOntology.self,
        CachedPSIMSOntology.self,
        CachedBTOTerm.self,
        CachedDiseaseOntologyTerm.self,
        CachedColumnTemplate.self,
        CachedSDRFSchema.self,
    ]

    public static let displayNames: [String: String] = [
        "tissue": "Tissue",
        "species": "Species",
        "human_disease": "Human Disease",
        "subcellular_location": "Subcellular Location",
        "unimod": "Unimod (PTMs)",
        "ms_unique_vocabularies": "MS Unique Vocabularies",
        "ncbi_taxonomy": "NCBI Taxonomy",
        "chebi": "ChEBI Compounds",
        "mondo": "MONDO Disease",
        "uberon": "Uberon Anatomy",
        "cell_ontology": "Cell Ontology",
        "psi_ms": "PSI-MS",
        "bto": "BRENDA Tissue Ontology",
        "doid": "Disease Ontology",
        "protocols_io_reagent": "protocols.io Reagent",
        "protocols_io_unit": "protocols.io Unit",
        "system": "Column Templates",
        "sdrf": "SDRF Schemas",
    ]

    public static let defaultDisabled: Set<String> = ["ncbi_taxonomy", "chebi"]

    public static let termTypeKeys: [String] = [
        CachedTissue.typeKey,
        CachedSpecies.typeKey,
        CachedHumanDisease.typeKey,
        CachedSubcellularLocation.typeKey,
        CachedUnimod.typeKey,
        CachedMSUniqueVocabularies.typeKey,
        CachedNCBITaxonomy.typeKey,
        CachedChEBICompound.typeKey,
        CachedMondoDisease.typeKey,
        CachedUberonAnatomy.typeKey,
        CachedCellOntology.typeKey,
        CachedPSIMSOntology.typeKey,
        CachedBTOTerm.typeKey,
        CachedDiseaseOntologyTerm.typeKey,
        "protocols_io_reagent",
        "protocols_io_unit",
    ]

    public static func modelType(for typeKey: String) -> (any OntologyRowDecodable.Type)? {
        switch typeKey {
        case CachedTissue.typeKey: CachedTissue.self
        case CachedSpecies.typeKey: CachedSpecies.self
        case CachedHumanDisease.typeKey: CachedHumanDisease.self
        case CachedSubcellularLocation.typeKey: CachedSubcellularLocation.self
        case CachedUnimod.typeKey: CachedUnimod.self
        case CachedMSUniqueVocabularies.typeKey: CachedMSUniqueVocabularies.self
        case CachedNCBITaxonomy.typeKey: CachedNCBITaxonomy.self
        case CachedChEBICompound.typeKey: CachedChEBICompound.self
        case CachedMondoDisease.typeKey: CachedMondoDisease.self
        case CachedUberonAnatomy.typeKey: CachedUberonAnatomy.self
        case CachedCellOntology.typeKey: CachedCellOntology.self
        case CachedPSIMSOntology.typeKey: CachedPSIMSOntology.self
        case CachedBTOTerm.typeKey: CachedBTOTerm.self
        case CachedDiseaseOntologyTerm.typeKey: CachedDiseaseOntologyTerm.self
        case CachedColumnTemplate.typeKey: CachedColumnTemplate.self
        case CachedSDRFSchema.typeKey: CachedSDRFSchema.self
        default: nil
        }
    }

    public static func importTable(
        _ table: OntologyManifestTable,
        using service: OntologyImportService,
        progress: OntologyImportProgressHandler? = nil
    ) async throws {
        guard let type = modelType(for: table.name) else { throw OntologyReleaseError.tableAssetNotFound(table.name) }
        try await service.importTable(type, table: table, progress: progress)
    }

    public static func importDownloadedTable(
        typeKey: String,
        compressedFile: URL,
        using service: OntologyImportService,
        progress: OntologyImportProgressHandler? = nil
    ) async throws {
        guard let type = modelType(for: typeKey) else { throw OntologyReleaseError.tableAssetNotFound(typeKey) }
        try await service.importDownloadedTable(type, compressedFile: compressedFile, progress: progress)
    }
}
