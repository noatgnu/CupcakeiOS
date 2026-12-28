import CupcakeModels
import SwiftData

enum CupcakeNotebookSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            CupcakeNotebookFrozenModels.CachedProtocol.self,
            CupcakeNotebookFrozenModels.CachedProtocolSection.self,
            CupcakeNotebookFrozenModels.CachedProtocolStep.self,
            CupcakeNotebookFrozenModels.CachedSession.self,
            CupcakeNotebookFrozenModels.CachedStepAnnotation.self,
            CupcakeNotebookFrozenModels.CachedSessionAnnotation.self,
            CupcakeNotebookFrozenModels.CachedAnnotationFolder.self,
            CupcakeNotebookFrozenModels.CachedFolderAnnotation.self,
            CupcakeNotebookFrozenModels.CachedStorageObject.self,
            CupcakeNotebookFrozenModels.CachedReagent.self,
            CupcakeNotebookFrozenModels.CachedStepReagent.self,
            CupcakeNotebookFrozenModels.CachedStoredReagent.self,
            CupcakeNotebookFrozenModels.CachedReagentAction.self,
            CupcakeNotebookFrozenModels.CachedInstrument.self,
            CupcakeNotebookFrozenModels.CachedInstrumentUsage.self,
            CupcakeNotebookFrozenModels.CachedProject.self,
            CupcakeNotebookFrozenModels.CachedInstrumentJob.self,
            CupcakeNotebookFrozenModels.CachedLabGroup.self,
            CupcakeNotebookFrozenModels.CachedMetadataTable.self,
            CupcakeNotebookFrozenModels.CachedMetadataColumn.self,
            CupcakeNotebookFrozenModels.CachedMetadataTableTemplate.self,
            CupcakeNotebookFrozenModels.CachedFavouriteMetadataOption.self,
            CupcakeNotebookFrozenModels.CachedInstrumentJobAnnotation.self,
            CupcakeNotebookFrozenModels.CachedTimeKeeper.self,
            CupcakeNotebookFrozenModels.CachedMaintenanceLog.self,
            CupcakeNotebookFrozenModels.CachedStepVariation.self,
            CupcakeNotebookFrozenModels.CachedProtocolRating.self,
            CupcakeNotebookFrozenModels.CachedStoredReagentAnnotation.self,
            CupcakeNotebookFrozenModels.CachedReagentSubscription.self,
            CupcakeNotebookFrozenModels.CachedSamplePool.self,
            CupcakeNotebookFrozenModels.OutboxEntry.self,
            CupcakeNotebookFrozenModels.InstanceMetadata.self,
        ]
    }
}

enum CupcakeNotebookSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)

    static var models: [any PersistentModel.Type] {
        CupcakeNotebookSchemaV1.models + [CupcakeNotebookFrozenModels.CachedRecordAuthor.self]
    }
}

enum CupcakeNotebookSchemaV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)

    static var models: [any PersistentModel.Type] {
        CupcakeNotebookSchemaV2.models + [CupcakeNotebookFrozenModels.CachedSessionAnnotationMetadataLink.self]
    }
}

enum CupcakeNotebookSchemaV4: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)

    static var models: [any PersistentModel.Type] {
        CupcakeNotebookSchemaV3.models + [CupcakeNotebookFrozenModels.CachedTranscriptionTerm.self]
    }
}

enum CupcakeNotebookSchemaV5: VersionedSchema {
    static let versionIdentifier = Schema.Version(5, 0, 0)

    static var models: [any PersistentModel.Type] {
        CupcakeNotebookSchemaV4.models + [CupcakeNotebookFrozenModels.CachedTranscriptionJob.self]
    }
}

enum CupcakeNotebookSchemaV6: VersionedSchema {
    static let versionIdentifier = Schema.Version(6, 0, 0)

    static var models: [any PersistentModel.Type] {
        CupcakeNotebookSchemaV5.models + [CupcakeNotebookFrozenModels.CachedInstrumentJobNote.self]
    }
}

enum CupcakeNotebookSchemaV7: VersionedSchema {
    static let versionIdentifier = Schema.Version(7, 0, 0)

    static var models: [any PersistentModel.Type] {
        CupcakeNotebookSchemaV6.models.map { model in
            model == CupcakeNotebookFrozenModels.CachedMetadataColumn.self
                ? CupcakeNotebookFrozenModels.V7.CachedMetadataColumn.self
                : model
        }
    }
}

enum CupcakeNotebookSchemaV8: VersionedSchema {
    static let versionIdentifier = Schema.Version(8, 0, 0)

    static var models: [any PersistentModel.Type] {
        CupcakeNotebookSchemaV7.models.map { model in
            if model == CupcakeNotebookFrozenModels.CachedMetadataTable.self {
                return CupcakeNotebookFrozenModels.V8.CachedMetadataTable.self
            }
            if model == CupcakeNotebookFrozenModels.V7.CachedMetadataColumn.self {
                return CupcakeNotebookFrozenModels.V8.CachedMetadataColumn.self
            }
            return model
        }
    }
}

enum CupcakeNotebookSchemaV9: VersionedSchema {
    static let versionIdentifier = Schema.Version(9, 0, 0)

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
        ] + [
            CachedRecordAuthor.self,
            CachedSessionAnnotationMetadataLink.self,
            CachedTranscriptionTerm.self,
            CachedTranscriptionJob.self,
            CachedInstrumentJobNote.self,
        ]
    }

    static var frozenModels: [any PersistentModel.Type] {
        let replacements: [ObjectIdentifier: any PersistentModel.Type] = [
            ObjectIdentifier(CupcakeNotebookFrozenModels.CachedProtocol.self): CupcakeNotebookFrozenModels.V9.CachedProtocol.self,
            ObjectIdentifier(CupcakeNotebookFrozenModels.CachedProtocolSection.self): CupcakeNotebookFrozenModels.V9.CachedProtocolSection.self,
            ObjectIdentifier(CupcakeNotebookFrozenModels.CachedProtocolStep.self): CupcakeNotebookFrozenModels.V9.CachedProtocolStep.self,
            ObjectIdentifier(CupcakeNotebookFrozenModels.CachedReagent.self): CupcakeNotebookFrozenModels.V9.CachedReagent.self,
            ObjectIdentifier(CupcakeNotebookFrozenModels.CachedStoredReagent.self): CupcakeNotebookFrozenModels.V9.CachedStoredReagent.self,
            ObjectIdentifier(CupcakeNotebookFrozenModels.CachedInstrument.self): CupcakeNotebookFrozenModels.V9.CachedInstrument.self,
            ObjectIdentifier(CupcakeNotebookFrozenModels.CachedProject.self): CupcakeNotebookFrozenModels.V9.CachedProject.self,
        ]
        return CupcakeNotebookSchemaV8.models.map { replacements[ObjectIdentifier($0)] ?? $0 }
    }
}

typealias CupcakeNotebookCurrentSchema = CupcakeNotebookSchemaV9

enum CupcakeNotebookMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [
            CupcakeNotebookSchemaV1.self,
            CupcakeNotebookSchemaV2.self,
            CupcakeNotebookSchemaV3.self,
            CupcakeNotebookSchemaV4.self,
            CupcakeNotebookSchemaV5.self,
            CupcakeNotebookSchemaV6.self,
            CupcakeNotebookSchemaV7.self,
            CupcakeNotebookSchemaV8.self,
            CupcakeNotebookSchemaV9.self,
        ]
    }
    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: CupcakeNotebookSchemaV1.self, toVersion: CupcakeNotebookSchemaV2.self),
            .lightweight(fromVersion: CupcakeNotebookSchemaV2.self, toVersion: CupcakeNotebookSchemaV3.self),
            .lightweight(fromVersion: CupcakeNotebookSchemaV3.self, toVersion: CupcakeNotebookSchemaV4.self),
            .lightweight(fromVersion: CupcakeNotebookSchemaV4.self, toVersion: CupcakeNotebookSchemaV5.self),
            .lightweight(fromVersion: CupcakeNotebookSchemaV5.self, toVersion: CupcakeNotebookSchemaV6.self),
            .lightweight(fromVersion: CupcakeNotebookSchemaV6.self, toVersion: CupcakeNotebookSchemaV7.self),
            .lightweight(fromVersion: CupcakeNotebookSchemaV7.self, toVersion: CupcakeNotebookSchemaV8.self),
            .lightweight(fromVersion: CupcakeNotebookSchemaV8.self, toVersion: CupcakeNotebookSchemaV9.self),
        ]
    }
}
