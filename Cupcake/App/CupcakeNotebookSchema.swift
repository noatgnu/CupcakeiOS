import CupcakeModels
import SwiftData

enum CupcakeNotebookSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            CachedProtocol.self,
            CachedProtocolSection.self,
            CachedProtocolStep.self,
            CachedSession.self,
            CachedStepAnnotation.self,
            CachedSessionAnnotation.self,
            CachedAnnotationFolder.self,
            CachedFolderAnnotation.self,
            CachedStorageObject.self,
            CachedReagent.self,
            CachedStepReagent.self,
            CachedStoredReagent.self,
            CachedReagentAction.self,
            CachedInstrument.self,
            CachedInstrumentUsage.self,
            CachedProject.self,
            CachedInstrumentJob.self,
            CachedLabGroup.self,
            CachedMetadataTable.self,
            CachedMetadataColumn.self,
            CachedMetadataTableTemplate.self,
            CachedFavouriteMetadataOption.self,
            CachedInstrumentJobAnnotation.self,
            CachedTimeKeeper.self,
            CachedMaintenanceLog.self,
            CachedStepVariation.self,
            CachedProtocolRating.self,
            CachedStoredReagentAnnotation.self,
            CachedReagentSubscription.self,
            CachedSamplePool.self,
            OutboxEntry.self,
            InstanceMetadata.self,
        ]
    }
}

enum CupcakeNotebookSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        CupcakeNotebookSchemaV1.models + [CachedRecordAuthor.self]
    }
}

typealias CupcakeNotebookCurrentSchema = CupcakeNotebookSchemaV2

enum CupcakeNotebookMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [CupcakeNotebookSchemaV1.self, CupcakeNotebookSchemaV2.self] }
    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: CupcakeNotebookSchemaV1.self, toVersion: CupcakeNotebookSchemaV2.self)]
    }
}
