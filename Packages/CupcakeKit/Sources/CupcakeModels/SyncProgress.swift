import Foundation

public struct SyncProgress: Equatable, Sendable {
    public enum Direction: Sendable {
        case push
        case pull
    }

    public var direction: Direction
    public var label: String

    public init(direction: Direction, label: String) {
        self.direction = direction
        self.label = label
    }
}

public extension OutboxOperationType {
    var pushDisplayLabel: String {
        switch self {
        case .createProtocol: return "protocol"
        case .createSection: return "section"
        case .createStep: return "step"
        case .createSession: return "session"
        case .createStepReagent: return "step reagent"
        case .createTextAnnotation: return "note"
        case .createStoredReagent: return "stored reagent"
        case .updateStoredReagent: return "reagent edit"
        case .deleteStoredReagent: return "reagent removal"
        case .createReagentAction: return "reagent action"
        case .createInstrumentUsage: return "instrument booking"
        case .createProject: return "project"
        case .createInstrumentJob: return "job"
        case .createStepAudioAnnotation, .createSessionAudioAnnotation: return "audio note"
        case .createStepImageAnnotation, .createSessionImageAnnotation: return "photo note"
        case .createStepVideoAnnotation, .createSessionVideoAnnotation: return "video note"
        case .createStepSketchAnnotation, .createSessionSketchAnnotation: return "sketch note"
        case .syncTimeKeeperAction: return "timer"
        case .createFavouriteMetadataOption: return "favourite"
        case .deleteFavouriteMetadataOption: return "favourite removal"
        case .updateMetadataColumnValue: return "metadata edit"
        case .bulkUpdateMetadataColumnValues: return "metadata bulk edit"
        case .addMetadataColumn: return "metadata column"
        case .updateStorageObjectAccess: return "storage access"
        case .createSessionTextAnnotation: return "session note"
        case .setSessionAnnotationMetadataValue: return "bench value"
        case .createTranscriptionTerm: return "dictation term"
        case .updateTranscriptionTerm: return "dictation term edit"
        case .deleteTranscriptionTerm: return "dictation term removal"
        case .updateStepAnnotationTranscription: return "transcript"
        case .requestStepAnnotationTranscription: return "server transcription request"
        case .updateSessionAnnotationTranscription: return "transcript"
        case .requestSessionAnnotationTranscription: return "server transcription request"
        case .createInstrumentJobTextNote: return "job note"
        case .createInstrumentJobFileNote: return "job attachment"
        case .updateInstrumentJobNoteTranscription: return "transcript"
        case .requestInstrumentJobNoteTranscription: return "server transcription request"
        case .attachLocalSdrfToJob: return "SDRF file"
        }
    }
}
