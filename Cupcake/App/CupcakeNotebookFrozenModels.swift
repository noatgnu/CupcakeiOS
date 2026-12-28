import Foundation
import SwiftData

enum CupcakeNotebookFrozenModels {
    struct MetadataColumnModifier: Codable, Sendable, Hashable {
        var samples: String
        var value: String
    }

    @Model
    final class CachedProtocol {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var protocolTitle: String = ""
        var protocolDescription: String? = nil
        var enabled: Bool = false
        var isLocallyAuthored: Bool = false
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var updatedAt: Date = Date(timeIntervalSince1970: 0)
        var ownerServerID: Int64? = nil
        var editorServerIDs: [Int64] = []
        var viewerServerIDs: [Int64] = []
        @Relationship(deleteRule: .cascade, inverse: \CachedProtocolSection.protocolModel)
        var sections: [CachedProtocolSection] = []

        init() {}
    }

    @Model
    final class CachedProtocolSection {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var sectionDescription: String? = nil
        var order: Int = 0
        var sectionDuration: Int? = nil
        var protocolModel: CachedProtocol? = nil
        @Relationship(deleteRule: .cascade, inverse: \CachedProtocolStep.section)
        var steps: [CachedProtocolStep] = []

        init() {}
    }

    @Model
    final class CachedProtocolStep {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var stepDescription: String = ""
        var order: Int = 0
        var stepDuration: Int? = nil
        var section: CachedProtocolSection? = nil

        init() {}
    }

    @Model
    final class CachedSession {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var uniqueID: String? = nil
        var name: String? = nil
        var enabled: Bool = false
        var isRunning: Bool? = nil
        var status: String = ""
        var projectServerIDs: [Int64]? = nil
        var protocolServerIDs: [Int64] = []
        var protocolClientIDs: [UUID] = []
        var primaryProtocolClientID: UUID? = nil
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var lastViewedStepClientID: UUID? = nil
        var ownerServerID: Int64? = nil
        var editorServerIDs: [Int64] = []
        var viewerServerIDs: [Int64] = []

        init() {}
    }

    @Model
    final class CachedStepAnnotation {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var sessionClientID: UUID = UUID()
        var stepClientID: UUID = UUID()
        var annotationText: String = ""
        var annotationType: String = ""
        var order: Int = 0
        var transcription: String? = nil
        var language: String? = nil
        var translation: String? = nil
        var pendingFileName: String? = nil
        var scratched: Bool = false
        var instrumentUsageServerID: Int64? = nil
        var createdAt: String = ""

        init() {}
    }

    @Model
    final class CachedSessionAnnotation {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var sessionClientID: UUID = UUID()
        var annotationText: String = ""
        var annotationType: String = ""
        var order: Int = 0
        var transcription: String? = nil
        var language: String? = nil
        var translation: String? = nil
        var pendingFileName: String? = nil
        var scratched: Bool = false
        var createdAt: String = ""

        init() {}
    }

    @Model
    final class CachedAnnotationFolder {
        @Attribute(.unique) var serverID: Int64 = 0
        var folderName: String = ""
        var parentFolderServerID: Int64? = nil
        var sessionServerID: Int64? = nil
        var childFoldersCount: Int = 0
        var annotationsCount: Int = 0
        var canEdit: Bool = false
        var canDelete: Bool = false

        init() {}
    }

    @Model
    final class CachedFolderAnnotation {
        @Attribute(.unique) var serverID: Int64 = 0
        var folderServerID: Int64 = 0
        var annotationText: String = ""
        var annotationType: String = ""
        var transcribed: Bool = false
        var transcription: String? = nil
        var language: String? = nil
        var translation: String? = nil

        init() {}
    }

    @Model
    final class CachedStorageObject {
        @Attribute(.unique) var serverID: Int64 = 0
        var objectType: String = ""
        var objectName: String = ""
        var objectDescription: String? = nil
        var storedAtServerID: Int64? = nil
        var accessLabGroups: [Int64] = []
        var pngBase64: String? = nil
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var updatedAt: Date = Date(timeIntervalSince1970: 0)

        init() {}
    }

    @Model
    final class CachedReagent {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var name: String = ""
        var unit: String = ""
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var updatedAt: Date = Date(timeIntervalSince1970: 0)

        init() {}
    }

    @Model
    final class CachedStepReagent {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var stepClientID: UUID = UUID()
        var reagentClientID: UUID = UUID()
        var quantity: Double = 0
        var scalable: Bool = false
        var scalableFactor: Double = 0

        init() {}
    }

    @Model
    final class CachedStoredReagent {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var reagentServerID: Int64? = nil
        var reagentClientID: UUID? = nil
        var reagentName: String? = nil
        var reagentUnit: String? = nil
        var storageObjectServerID: Int64? = nil
        var storageObjectName: String? = nil
        var quantity: Double = 0
        var currentQuantity: Double = 0
        var barcode: String? = nil
        var expirationDate: String? = nil
        var lowStockThreshold: Double? = nil
        var molecularWeight: Double? = nil
        var notes: String? = nil
        var shareable: Bool = false
        var accessAll: Bool = false
        var accessUsers: [Int64] = []
        var accessLabGroups: [Int64] = []
        var notifyOnLowStock: Bool = false
        var pngBase64: String? = nil
        var metadataTableServerID: Int64? = nil
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var updatedAt: Date = Date(timeIntervalSince1970: 0)

        init() {}
    }

    @Model
    final class CachedReagentAction {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var storedReagentClientID: UUID = UUID()
        var actionType: String = ""
        var quantity: Double = 0
        var notes: String? = nil
        var sessionServerID: Int64? = nil
        var stepServerID: Int64? = nil
        var stepReagentServerID: Int64? = nil
        var createdAt: Date = Date(timeIntervalSince1970: 0)

        init() {}
    }

    @Model
    final class CachedInstrument {
        @Attribute(.unique) var serverID: Int64 = 0
        var instrumentName: String = ""
        var instrumentDescription: String? = nil
        var enabled: Bool = false
        var acceptsBookings: Bool = false
        var allowOverlappingBookings: Bool = false
        var maintenanceOverdue: Bool = false
        var metadataTableServerID: Int64? = nil
        var ownerServerID: Int64? = nil
        var isVaulted: Bool = false
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var updatedAt: Date = Date(timeIntervalSince1970: 0)

        init() {}
    }

    @Model
    final class CachedInstrumentUsage {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var instrumentServerID: Int64 = 0
        var instrumentName: String = ""
        var timeStarted: String? = nil
        var timeEnded: String? = nil
        var usageDescription: String = ""
        var approved: Bool = false
        var maintenance: Bool = false

        init() {}
    }

    @Model
    final class CachedProject {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var projectName: String = ""
        var projectDescription: String? = nil
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var updatedAt: Date = Date(timeIntervalSince1970: 0)

        init() {}
    }

    @Model
    final class CachedInstrumentJob {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var jobName: String? = nil
        var jobType: String = ""
        var status: String = ""
        var projectClientID: UUID? = nil
        var instrumentServerID: Int64? = nil
        var submittedAt: String? = nil
        var completedAt: String? = nil
        var metadataTableServerID: Int64? = nil
        var labGroupServerID: Int64? = nil
        var staffServerIDs: [Int64] = []
        var staffUsernames: [String] = []
        var canEditStaffOnlyColumns: Bool = false
        var funder: String? = nil
        var costCenter: String? = nil
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var updatedAt: Date = Date(timeIntervalSince1970: 0)
        var ownerServerID: Int64? = nil
        var ownerUsername: String? = nil

        init() {}
    }

    @Model
    final class CachedLabGroup {
        @Attribute(.unique) var serverID: Int64 = 0
        var name: String = ""
        var groupDescription: String? = nil
        var parentGroupServerID: Int64? = nil
        var fullPathNames: [String] = []
        var creatorServerID: Int64? = nil
        var creatorName: String? = nil
        var isActive: Bool = false
        var allowMemberInvites: Bool = false
        var allowProcessJobs: Bool = false
        var memberCount: Int = 0
        var subGroupsCount: Int = 0
        var isCreator: Bool = false
        var isMember: Bool = false
        var canInvite: Bool = false
        var canManage: Bool = false
        var canProcessJobs: Bool = false
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var updatedAt: Date = Date(timeIntervalSince1970: 0)

        init() {}
    }

    @Model
    final class CachedMetadataTable {
        @Attribute(.unique) var serverID: Int64 = 0
        var name: String = ""
        var tableDescription: String? = nil
        var sampleCount: Int = 0
        var version: String = ""
        var ownerUsername: String? = nil
        var labGroupName: String? = nil
        var isPublished: Bool = false
        var canEdit: Bool = false
        var instrumentJobClientID: UUID? = nil

        init() {}
    }

    @Model
    final class CachedMetadataColumn {
        @Attribute(.unique) var serverID: Int64 = 0
        var metadataTableServerID: Int64 = 0
        var name: String = ""
        var displayName: String? = nil
        var type: String = ""
        var columnPosition: Int = 0
        var value: String? = nil
        var notApplicable: Bool = false
        var notAvailable: Bool = false
        var mandatory: Bool = false
        var hidden: Bool = false
        var readonly: Bool = false
        var ontologyType: String? = nil
        var staffOnly: Bool = false
        var modifiers: [MetadataColumnModifier] = []

        init() {}
    }

    enum V7 {
        @Model
        final class CachedMetadataColumn {
            @Attribute(.unique) var serverID: Int64 = 0
            var metadataTableServerID: Int64 = 0
            var name: String = ""
            var displayName: String? = nil
            var type: String = ""
            var columnPosition: Int = 0
            var value: String? = nil
            var notApplicable: Bool = false
            var notAvailable: Bool = false
            var mandatory: Bool = false
            var hidden: Bool = false
            var readonly: Bool = false
            var ontologyType: String? = nil
            var staffOnly: Bool = false
            var modifiers: [MetadataColumnModifier] = []
            var updatedAt: String? = nil

            init() {}
        }
    }

    enum V8 {
        @Model
        final class CachedMetadataTable {
            @Attribute(.unique) var serverID: Int64 = 0
            var name: String = ""
            var tableDescription: String? = nil
            var sampleCount: Int = 0
            var version: String = ""
            var ownerUsername: String? = nil
            var labGroupName: String? = nil
            var isPublished: Bool = false
            var isLocked: Bool = false
            var canEdit: Bool = false
            var instrumentJobClientID: UUID? = nil

            init() {}
        }

        @Model
        final class CachedMetadataColumn {
            @Attribute(.unique) var serverID: Int64 = 0
            var metadataTableServerID: Int64 = 0
            var name: String = ""
            var displayName: String? = nil
            var type: String = ""
            var columnPosition: Int = 0
            var value: String? = nil
            var notApplicable: Bool = false
            var notAvailable: Bool = false
            var mandatory: Bool = false
            var hidden: Bool = false
            var readonly: Bool = false
            var ontologyType: String? = nil
            var ontologyOptions: [String] = []
            var possibleDefaultValues: [String] = []
            var validatorsJSON: String? = nil
            var inputType: String? = nil
            var units: [String] = []
            var customValidationRulesJSON: String? = nil
            var staffOnly: Bool = false
            var modifiers: [MetadataColumnModifier] = []
            var updatedAt: String? = nil

            init() {}
        }
    }

    @Model
    final class CachedMetadataTableTemplate {
        @Attribute(.unique) var serverID: Int64 = 0
        var name: String = ""
        var templateDescription: String? = nil
        var ownerUsername: String? = nil
        var visibility: String = ""
        var isDefault: Bool = false
        var columnCount: Int = 0
        var labGroupServerID: Int64? = nil
        var canEdit: Bool = false
        var canDelete: Bool = false
        var schemaNames: [String] = []
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var updatedAt: Date = Date(timeIntervalSince1970: 0)

        init() {}
    }

    @Model
    final class CachedFavouriteMetadataOption {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var name: String = ""
        var type: String = ""
        var value: String? = nil
        var displayValue: String? = nil
        var userID: Int64? = nil
        var userUsername: String? = nil
        var labGroupID: Int64? = nil
        var labGroupName: String? = nil
        var isGlobal: Bool = false
        var pendingDeletion: Bool = false

        init() {}
    }

    @Model
    final class CachedInstrumentJobAnnotation {
        @Attribute(.unique) var serverID: Int64 = 0
        var instrumentJobClientID: UUID = UUID()
        var annotationText: String? = nil
        var annotationType: String? = nil
        var role: String = ""
        var order: Int = 0
        var instrumentUsageServerID: Int64? = nil

        init() {}
    }

    @Model
    final class CachedTimeKeeper {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var sessionClientID: UUID = UUID()
        var stepClientID: UUID? = nil
        var started: Bool = false
        var startTime: String? = nil
        var currentDuration: Int = 0
        var originalDuration: Int = 0

        init() {}
    }

    @Model
    final class CachedMaintenanceLog {
        @Attribute(.unique) var serverID: Int64 = 0
        var instrumentServerID: Int64 = 0
        var instrumentName: String = ""
        var maintenanceDate: String? = nil
        var maintenanceType: String = ""
        var status: String = ""
        var maintenanceDescription: String? = nil
        var maintenanceNotes: String? = nil
        var isTemplate: Bool = false

        init() {}
    }

    @Model
    final class CachedStepVariation {
        @Attribute(.unique) var serverID: Int64 = 0
        var stepServerID: Int64 = 0
        var sessionServerID: Int64? = nil
        var variationDescription: String = ""
        var variationDuration: Int = 0

        init() {}
    }

    @Model
    final class CachedProtocolRating {
        @Attribute(.unique) var protocolServerID: Int64 = 0
        var serverID: Int64 = 0
        var complexityRating: Int = 0
        var durationRating: Int = 0

        init() {}
    }

    @Model
    final class CachedStoredReagentAnnotation {
        @Attribute(.unique) var serverID: Int64 = 0
        var storedReagentServerID: Int64 = 0
        var folderServerID: Int64 = 0
        var folderName: String = ""
        var annotationText: String = ""
        var annotationType: String = ""
        var scratched: Bool = false

        init() {}
    }

    @Model
    final class CachedReagentSubscription {
        @Attribute(.unique) var storedReagentServerID: Int64 = 0
        var serverID: Int64 = 0
        var notifyOnLowStock: Bool = false
        var notifyOnExpiry: Bool = false

        init() {}
    }

    @Model
    final class CachedSamplePool {
        @Attribute(.unique) var serverID: Int64 = 0
        var metadataTableServerID: Int64 = 0
        var poolName: String = ""
        var poolDescription: String? = nil
        var pooledOnlySamples: [Int] = []
        var pooledAndIndependentSamples: [Int] = []
        var isReference: Bool = false
        var sdrfValue: String? = nil
        var totalSamples: Int = 0

        init() {}
    }

    @Model
    final class OutboxEntry {
        @Attribute(.unique) var id: UUID = UUID()
        var operationType: String = ""
        var payloadJSON: Data = Data()
        var relatedClientID: UUID = UUID()
        var status: String = ""
        var retryCount: Int = 0
        var lastError: String? = nil
        var createdAt: Date = Date(timeIntervalSince1970: 0)
        var sequence: Int = 0

        init() {}
    }

    @Model
    final class InstanceMetadata {
        @Attribute(.unique) var singletonKey: String = ""
        var currentUserID: Int64? = nil
        var isStaff: Bool = false
        var baseURLString: String? = nil
        var username: String? = nil
        var email: String? = nil
        var firstName: String? = nil
        var lastName: String? = nil
        var isForceOffline: Bool = false
        var appearanceOverrideRawValue: String? = nil
        var transcriptionEngineOverrideRawValue: String? = nil
        var defaultSDRFSchemaOverride: String? = nil

        init() {}
    }

    @Model
    final class CachedRecordAuthor {
        @Attribute(.unique) var key: String = ""
        var kind: String = ""
        var recordServerID: Int64 = 0
        var authorServerID: Int64? = nil
        var authorUsername: String? = nil

        init() {}
    }

    @Model
    final class CachedSessionAnnotationMetadataLink {
        @Attribute(.unique) var sessionAnnotationClientID: UUID = UUID()
        var metadataTableServerID: Int64 = 0

        init() {}
    }

    @Model
    final class CachedTranscriptionTerm {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var text: String = ""
        var spokenForm: String = ""
        var scopeRaw: String = ""
        var projectClientID: UUID? = nil
        var projectServerID: Int64? = nil
        var protocolClientID: UUID? = nil
        var protocolServerID: Int64? = nil
        var canEdit: Bool = false
        var pendingDeletion: Bool = false
        var pendingUpdate: Bool = false
        var createdAt: Date = Date(timeIntervalSince1970: 0)

        init() {}
    }

    @Model
    final class CachedTranscriptionJob {
        @Attribute(.unique) var annotationClientID: UUID = UUID()
        var audioFileName: String = ""
        var languageCode: String = ""
        var engineKind: String = ""
        var vocabularyJSON: String = ""
        var spokenFormsJSON: String = ""
        var translateToEnglish: Bool = false
        var clipDurationSeconds: Double = 0
        var state: String = ""
        var attempts: Int = 0
        var lastError: String? = nil
        var createdAt: Date = Date(timeIntervalSince1970: 0)

        init() {}
    }

    @Model
    final class CachedInstrumentJobNote {
        @Attribute(.unique) var clientID: UUID = UUID()
        var serverID: Int64? = nil
        var annotationServerID: Int64? = nil
        var instrumentJobClientID: UUID = UUID()
        var annotationText: String = ""
        var annotationType: String = ""
        var role: String = ""
        var order: Int = 0
        var authorUsername: String? = nil
        var transcription: String? = nil
        var language: String? = nil
        var translation: String? = nil
        var transcribed: Bool = false
        var pendingFileName: String? = nil
        var hasFile: Bool = false
        var scratched: Bool = false
        var canEdit: Bool = false
        var canDelete: Bool = false
        var createdAt: String = ""

        init() {}
    }

    enum V9 {
        @Model
        final class CachedProtocol {
            @Attribute(.unique) var clientID: UUID = UUID()
            var serverID: Int64? = nil
            var protocolTitle: String = ""
            var protocolDescription: String? = nil
            var enabled: Bool = false
            var isLocallyAuthored: Bool = false
            var createdAt: Date = Date(timeIntervalSince1970: 0)
            var updatedAt: Date = Date(timeIntervalSince1970: 0)
            var missingSince: Date? = nil
            var ownerServerID: Int64? = nil
            var editorServerIDs: [Int64] = []
            var viewerServerIDs: [Int64] = []
            @Relationship(deleteRule: .cascade, inverse: \CachedProtocolSection.protocolModel)
            var sections: [CachedProtocolSection] = []

            init() {}
        }

        @Model
        final class CachedProtocolSection {
            @Attribute(.unique) var clientID: UUID = UUID()
            var serverID: Int64? = nil
            var sectionDescription: String? = nil
            var order: Int = 0
            var sectionDuration: Int? = nil
            var protocolModel: CachedProtocol? = nil
            @Relationship(deleteRule: .cascade, inverse: \CachedProtocolStep.section)
            var steps: [CachedProtocolStep] = []

            init() {}
        }

        @Model
        final class CachedProtocolStep {
            @Attribute(.unique) var clientID: UUID = UUID()
            var serverID: Int64? = nil
            var stepDescription: String = ""
            var order: Int = 0
            var stepDuration: Int? = nil
            var section: CachedProtocolSection? = nil
            init() {}
        }

        @Model
        final class CachedReagent {
            @Attribute(.unique) var clientID: UUID = UUID()
            var serverID: Int64? = nil
            var name: String = ""
            var unit: String = ""
            var createdAt: Date = Date(timeIntervalSince1970: 0)
            var updatedAt: Date = Date(timeIntervalSince1970: 0)
            var missingSince: Date? = nil

            init() {}
        }

        @Model
        final class CachedStoredReagent {
            @Attribute(.unique) var clientID: UUID = UUID()
            var serverID: Int64? = nil
            var reagentServerID: Int64? = nil
            var reagentClientID: UUID? = nil
            var reagentName: String? = nil
            var reagentUnit: String? = nil
            var storageObjectServerID: Int64? = nil
            var storageObjectName: String? = nil
            var quantity: Double = 0
            var currentQuantity: Double = 0
            var barcode: String? = nil
            var expirationDate: String? = nil
            var lowStockThreshold: Double? = nil
            var molecularWeight: Double? = nil
            var notes: String? = nil
            var shareable: Bool = false
            var accessAll: Bool = false
            var accessUsers: [Int64] = []
            var accessLabGroups: [Int64] = []
            var notifyOnLowStock: Bool = false
            var pngBase64: String? = nil
            var metadataTableServerID: Int64? = nil
            var createdAt: Date = Date(timeIntervalSince1970: 0)
            var updatedAt: Date = Date(timeIntervalSince1970: 0)
            var missingSince: Date? = nil

            init() {}
        }

        @Model
        final class CachedInstrument {
            @Attribute(.unique) var serverID: Int64 = 0
            var instrumentName: String = ""
            var instrumentDescription: String? = nil
            var enabled: Bool = false
            var acceptsBookings: Bool = false
            var allowOverlappingBookings: Bool = false
            var maintenanceOverdue: Bool = false
            var metadataTableServerID: Int64? = nil
            var ownerServerID: Int64? = nil
            var isVaulted: Bool = false
            var createdAt: Date = Date(timeIntervalSince1970: 0)
            var updatedAt: Date = Date(timeIntervalSince1970: 0)
            var missingSince: Date? = nil

            init() {}
        }

        @Model
        final class CachedProject {
            @Attribute(.unique) var clientID: UUID = UUID()
            var serverID: Int64? = nil
            var projectName: String = ""
            var projectDescription: String? = nil
            var createdAt: Date = Date(timeIntervalSince1970: 0)
            var updatedAt: Date = Date(timeIntervalSince1970: 0)
            var missingSince: Date? = nil

            init() {}
        }
    }
}
