import Foundation
import SwiftData

public enum TranscriptionJobState: String, Sendable {
    case queued
    case running
}

@Model
public final class CachedTranscriptionJob {
    @Attribute(.unique) public var annotationClientID: UUID
    public var audioFileName: String
    public var languageCode: String
    public var engineKind: String
    public var vocabularyJSON: String
    public var spokenFormsJSON: String
    public var translateToEnglish: Bool
    public var clipDurationSeconds: Double
    public var state: String
    public var attempts: Int
    public var lastError: String?
    public var createdAt: Date

    public init(
        annotationClientID: UUID,
        audioFileName: String,
        languageCode: String,
        engineKind: String,
        vocabularyJSON: String,
        spokenFormsJSON: String,
        translateToEnglish: Bool,
        clipDurationSeconds: Double,
        state: String = TranscriptionJobState.queued.rawValue,
        attempts: Int = 0,
        lastError: String? = nil,
        createdAt: Date = Date()
    ) {
        self.annotationClientID = annotationClientID
        self.audioFileName = audioFileName
        self.languageCode = languageCode
        self.engineKind = engineKind
        self.vocabularyJSON = vocabularyJSON
        self.spokenFormsJSON = spokenFormsJSON
        self.translateToEnglish = translateToEnglish
        self.clipDurationSeconds = clipDurationSeconds
        self.state = state
        self.attempts = attempts
        self.lastError = lastError
        self.createdAt = createdAt
    }

    public var jobState: TranscriptionJobState {
        TranscriptionJobState(rawValue: state) ?? .queued
    }
}
