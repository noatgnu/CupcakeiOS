import Foundation
import SwiftData

@Model
public final class OutboxEntry {
    @Attribute(.unique) public var id: UUID
    public var operationType: String
    public var payloadJSON: Data
    public var relatedClientID: UUID
    public var status: String
    public var retryCount: Int
    public var lastError: String?
    public var createdAt: Date
    public var sequence: Int

    public init(
        id: UUID = UUID(),
        operationType: String,
        payloadJSON: Data,
        relatedClientID: UUID,
        status: String = OutboxEntryStatus.pending.rawValue,
        retryCount: Int = 0,
        lastError: String? = nil,
        createdAt: Date = Date(),
        sequence: Int = 0
    ) {
        self.id = id
        self.operationType = operationType
        self.payloadJSON = payloadJSON
        self.relatedClientID = relatedClientID
        self.status = status
        self.retryCount = retryCount
        self.lastError = lastError
        self.createdAt = createdAt
        self.sequence = sequence
    }
}

public enum OutboxEntryStatus: String, Sendable {
    case pending
    case failed
    case rejected
    case conflict
}

public enum OutboxOperationType: String, Sendable {
    case createProtocol
    case createSection
    case createStep
    case createSession
    case createStepReagent
    case createTextAnnotation
    case createStoredReagent
    case updateStoredReagent
    case deleteStoredReagent
    case createReagentAction
    case createInstrumentUsage
    case createProject
    case createInstrumentJob
    case createStepAudioAnnotation
    case createSessionAudioAnnotation
    case createStepImageAnnotation
    case createSessionImageAnnotation
    case createStepVideoAnnotation
    case createSessionVideoAnnotation
    case createStepSketchAnnotation
    case createSessionSketchAnnotation
    case syncTimeKeeperAction
    case createFavouriteMetadataOption
    case deleteFavouriteMetadataOption
    case updateMetadataColumnValue
    case bulkUpdateMetadataColumnValues
    case addMetadataColumn
    case updateStorageObjectAccess
    case createSessionTextAnnotation
    case setSessionAnnotationMetadataValue
    case createTranscriptionTerm
    case updateTranscriptionTerm
    case deleteTranscriptionTerm
    case updateStepAnnotationTranscription
    case requestStepAnnotationTranscription
    case updateSessionAnnotationTranscription
    case requestSessionAnnotationTranscription
    case createInstrumentJobTextNote
    case createInstrumentJobFileNote
    case updateInstrumentJobNoteTranscription
    case requestInstrumentJobNoteTranscription
    case attachLocalSdrfToJob
}

public struct CreateProtocolPayload: Codable, Sendable {
    public var title: String
    public var description: String?
    public var enabled: Bool

    public init(title: String, description: String?, enabled: Bool) {
        self.title = title
        self.description = description
        self.enabled = enabled
    }
}

public struct EmptyOutboxPayload: Codable, Sendable {
    public init() {}
}

public enum TimeKeeperActionKind: String, Codable, Sendable {
    case start
    case stop
    case reset
}

public struct TimeKeeperActionPayload: Codable, Sendable {
    public var action: TimeKeeperActionKind

    public init(action: TimeKeeperActionKind) {
        self.action = action
    }
}

public struct DeleteTranscriptionTermPayload: Codable, Sendable {
    public var serverID: Int64

    public init(serverID: Int64) {
        self.serverID = serverID
    }
}

public struct DeleteFavouriteMetadataOptionPayload: Codable, Sendable {
    public var serverID: Int64

    public init(serverID: Int64) {
        self.serverID = serverID
    }
}

public struct SetSessionAnnotationMetadataValuePayload: Codable, Sendable {
    public var columnName: String
    public var value: String

    public init(columnName: String, value: String) {
        self.columnName = columnName
        self.value = value
    }
}

public struct UpdateMetadataColumnValuePayload: Codable, Equatable, Sendable {
    public var columnServerID: Int64
    public var tableServerID: Int64?
    public var value: String
    public var sampleIndices: [Int]?
    public var valueType: String
    public var expectedUpdatedAt: String?

    public init(
        columnServerID: Int64,
        tableServerID: Int64? = nil,
        value: String,
        sampleIndices: [Int]? = nil,
        valueType: String = "default",
        expectedUpdatedAt: String? = nil
    ) {
        self.columnServerID = columnServerID
        self.tableServerID = tableServerID
        self.value = value
        self.sampleIndices = sampleIndices
        self.valueType = valueType
        self.expectedUpdatedAt = expectedUpdatedAt
    }
}

public struct BulkSampleValueUpdate: Codable, Equatable, Hashable, Sendable {
    public var sampleIndex: Int
    public var value: String

    public init(sampleIndex: Int, value: String) {
        self.sampleIndex = sampleIndex
        self.value = value
    }
}

public struct BulkUpdateMetadataColumnValuesPayload: Codable, Equatable, Sendable {
    public var columnServerID: Int64
    public var tableServerID: Int64?
    public var updates: [BulkSampleValueUpdate]
    public var expectedUpdatedAt: String?

    public init(
        columnServerID: Int64,
        tableServerID: Int64? = nil,
        updates: [BulkSampleValueUpdate],
        expectedUpdatedAt: String? = nil
    ) {
        self.columnServerID = columnServerID
        self.tableServerID = tableServerID
        self.updates = updates
        self.expectedUpdatedAt = expectedUpdatedAt
    }

    public static func mergedUpdates(
        existing: [BulkSampleValueUpdate],
        incoming: [BulkSampleValueUpdate]
    ) -> [BulkSampleValueUpdate] {
        var bySample: [Int: String] = [:]
        for item in existing {
            bySample[item.sampleIndex] = item.value
        }
        for item in incoming {
            bySample[item.sampleIndex] = item.value
        }
        return bySample.keys.sorted().map { BulkSampleValueUpdate(sampleIndex: $0, value: bySample[$0] ?? "") }
    }
}

public struct DeleteStoredReagentPayload: Codable, Sendable {
    public var serverID: Int64

    public init(serverID: Int64) {
        self.serverID = serverID
    }
}

public struct UpdateStorageObjectAccessPayload: Codable, Sendable {
    public var serverID: Int64

    public init(serverID: Int64) {
        self.serverID = serverID
    }
}

public struct AddMetadataColumnPayload: Codable, Sendable {
    public var tableServerID: Int64
    public var name: String
    public var type: String
    public var ontologyType: String?
    public var value: String?
    public var localColumnServerID: Int64?

    public init(
        tableServerID: Int64,
        name: String,
        type: String,
        ontologyType: String? = nil,
        value: String? = nil,
        localColumnServerID: Int64? = nil
    ) {
        self.tableServerID = tableServerID
        self.name = name
        self.type = type
        self.ontologyType = ontologyType
        self.value = value
        self.localColumnServerID = localColumnServerID
    }
}

public struct AttachLocalSDRFToJobPayload: Codable, Equatable, Sendable {
    public var documentID: String
    public var fileName: String
    public var jobClientID: UUID
    public var jobName: String
    public var jobServerID: Int64?
    public var metadataTableServerID: Int64?
    public var replaceExisting: Bool
    public var tsvSnapshot: String
    public var snapshotVersion: Int
    public var sampleCount: Int

    public init(
        documentID: String,
        fileName: String,
        jobClientID: UUID,
        jobName: String,
        jobServerID: Int64? = nil,
        metadataTableServerID: Int64? = nil,
        replaceExisting: Bool = true,
        tsvSnapshot: String,
        snapshotVersion: Int,
        sampleCount: Int
    ) {
        self.documentID = documentID
        self.fileName = fileName
        self.jobClientID = jobClientID
        self.jobName = jobName
        self.jobServerID = jobServerID
        self.metadataTableServerID = metadataTableServerID
        self.replaceExisting = replaceExisting
        self.tsvSnapshot = tsvSnapshot
        self.snapshotVersion = snapshotVersion
        self.sampleCount = sampleCount
    }
}
