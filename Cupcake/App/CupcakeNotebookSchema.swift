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

enum CupcakeNotebookSchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)

    static var models: [any PersistentModel.Type] {
        CupcakeNotebookSchemaV2.models + [CachedSessionAnnotationMetadataLink.self]
    }
}

enum CupcakeNotebookSchemaV4: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)

    static var models: [any PersistentModel.Type] {
        CupcakeNotebookSchemaV3.models + [CachedTranscriptionTerm.self]
    }
}

enum CupcakeNotebookSchemaV5: VersionedSchema {
    static let versionIdentifier = Schema.Version(5, 0, 0)

    static var models: [any PersistentModel.Type] {
        CupcakeNotebookSchemaV4.models + [CachedTranscriptionJob.self]
    }
}

typealias CupcakeNotebookCurrentSchema = CupcakeNotebookSchemaV5

enum CupcakeNotebookMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [CupcakeNotebookSchemaV1.self, CupcakeNotebookSchemaV2.self, CupcakeNotebookSchemaV3.self, CupcakeNotebookSchemaV4.self, CupcakeNotebookSchemaV5.self]
    }
    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: CupcakeNotebookSchemaV1.self, toVersion: CupcakeNotebookSchemaV2.self),
            .lightweight(fromVersion: CupcakeNotebookSchemaV2.self, toVersion: CupcakeNotebookSchemaV3.self),
            .lightweight(fromVersion: CupcakeNotebookSchemaV3.self, toVersion: CupcakeNotebookSchemaV4.self),
            .lightweight(fromVersion: CupcakeNotebookSchemaV4.self, toVersion: CupcakeNotebookSchemaV5.self),
        ]
    }
}
