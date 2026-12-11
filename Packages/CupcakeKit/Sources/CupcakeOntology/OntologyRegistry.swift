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

    public static func importTable(
        _ table: OntologyManifestTable,
        using service: OntologyImportService,
        progress: OntologyImportProgressHandler? = nil
    ) async throws {
        switch table.name {
        case CachedTissue.typeKey: try await service.importTable(CachedTissue.self, table: table, progress: progress)
        case CachedSpecies.typeKey: try await service.importTable(CachedSpecies.self, table: table, progress: progress)
        case CachedHumanDisease.typeKey: try await service.importTable(CachedHumanDisease.self, table: table, progress: progress)
        case CachedSubcellularLocation.typeKey: try await service.importTable(CachedSubcellularLocation.self, table: table, progress: progress)
        case CachedUnimod.typeKey: try await service.importTable(CachedUnimod.self, table: table, progress: progress)
        case CachedMSUniqueVocabularies.typeKey: try await service.importTable(CachedMSUniqueVocabularies.self, table: table, progress: progress)
        case CachedNCBITaxonomy.typeKey: try await service.importTable(CachedNCBITaxonomy.self, table: table, progress: progress)
        case CachedChEBICompound.typeKey: try await service.importTable(CachedChEBICompound.self, table: table, progress: progress)
        case CachedMondoDisease.typeKey: try await service.importTable(CachedMondoDisease.self, table: table, progress: progress)
        case CachedUberonAnatomy.typeKey: try await service.importTable(CachedUberonAnatomy.self, table: table, progress: progress)
        case CachedCellOntology.typeKey: try await service.importTable(CachedCellOntology.self, table: table, progress: progress)
        case CachedPSIMSOntology.typeKey: try await service.importTable(CachedPSIMSOntology.self, table: table, progress: progress)
        case CachedBTOTerm.typeKey: try await service.importTable(CachedBTOTerm.self, table: table, progress: progress)
        case CachedDiseaseOntologyTerm.typeKey: try await service.importTable(CachedDiseaseOntologyTerm.self, table: table, progress: progress)
        case CachedColumnTemplate.typeKey: try await service.importTable(CachedColumnTemplate.self, table: table, progress: progress)
        case CachedSDRFSchema.typeKey: try await service.importTable(CachedSDRFSchema.self, table: table, progress: progress)
        default: throw OntologyReleaseError.tableAssetNotFound(table.name)
        }
    }
}
