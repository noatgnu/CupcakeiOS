import Foundation

public struct TranscriptionSnapshot: Equatable, Sendable {
    public var engineKind: TranscriptionEngineKind
    public var languageCode: String
    public var vocabulary: [String]
    public var spokenForms: [String: String]

    public init(engineKind: TranscriptionEngineKind, languageCode: String, vocabulary: [String], spokenForms: [String: String]) {
        self.engineKind = engineKind
        self.languageCode = languageCode
        self.vocabulary = vocabulary
        self.spokenForms = spokenForms
    }

    public var vocabularyJSON: String {
        Self.encode(vocabulary) ?? "[]"
    }

    public var spokenFormsJSON: String {
        Self.encode(spokenForms) ?? "{}"
    }

    public static func decode(engineKind: String, languageCode: String, vocabularyJSON: String, spokenFormsJSON: String) -> TranscriptionSnapshot {
        TranscriptionSnapshot(
            engineKind: TranscriptionEngineKind(rawValue: engineKind) ?? .whisperKit,
            languageCode: languageCode,
            vocabulary: (try? JSONDecoder().decode([String].self, from: Data(vocabularyJSON.utf8))) ?? [],
            spokenForms: (try? JSONDecoder().decode([String: String].self, from: Data(spokenFormsJSON.utf8))) ?? [:]
        )
    }

    private static func encode<T: Encodable>(_ value: T) -> String? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

public struct QueuedTranscriptionJob: Equatable, Sendable {
    public var annotationClientID: UUID
    public var audioFileName: String
    public var snapshot: TranscriptionSnapshot
    public var translateToEnglish: Bool
    public var clipDurationSeconds: Double
    public var attempts: Int
    public var createdAt: Date

    public init(
        annotationClientID: UUID,
        audioFileName: String,
        snapshot: TranscriptionSnapshot,
        translateToEnglish: Bool,
        clipDurationSeconds: Double,
        attempts: Int = 0,
        createdAt: Date = Date()
    ) {
        self.annotationClientID = annotationClientID
        self.audioFileName = audioFileName
        self.snapshot = snapshot
        self.translateToEnglish = translateToEnglish
        self.clipDurationSeconds = clipDurationSeconds
        self.attempts = attempts
        self.createdAt = createdAt
    }
}

public enum QueuedTranscriptionOutcome: Equatable, Sendable {
    case onDevice(webVTT: String, plainText: String, languageCode: String)
    case deferredToServer
    case waitingForModel
}

public protocol TranscriptionQueueStore: Sendable {
    func next() async throws -> QueuedTranscriptionJob?
    func markRunning(_ job: QueuedTranscriptionJob) async throws
    func markRetry(_ job: QueuedTranscriptionJob, error: String?) async throws
    func isPending(_ annotationClientID: UUID) async throws -> Bool
    func remove(_ annotationClientID: UUID) async throws
    func pendingCount() async throws -> Int
}

public struct TranscriptionQueueProcessor: Sendable {
    public static let maxAttempts = 2
    public static let waitingForModelMessage = "Waiting for the model to download"

    private let store: any TranscriptionQueueStore
    private let transcribe: @Sendable (QueuedTranscriptionJob) async throws -> QueuedTranscriptionOutcome
    private let translate: @Sendable (String, String) async -> String?
    private let applyTranscript: @Sendable (UUID, String, String, String?) async -> Void
    private let requestServerTranscription: @Sendable (UUID) async -> Void
    private let onProgress: @Sendable (Int) async -> Void

    public init(
        store: any TranscriptionQueueStore,
        transcribe: @escaping @Sendable (QueuedTranscriptionJob) async throws -> QueuedTranscriptionOutcome,
        translate: @escaping @Sendable (String, String) async -> String?,
        applyTranscript: @escaping @Sendable (UUID, String, String, String?) async -> Void,
        requestServerTranscription: @escaping @Sendable (UUID) async -> Void,
        onProgress: @escaping @Sendable (Int) async -> Void = { _ in }
    ) {
        self.store = store
        self.transcribe = transcribe
        self.translate = translate
        self.applyTranscript = applyTranscript
        self.requestServerTranscription = requestServerTranscription
        self.onProgress = onProgress
    }

    @discardableResult
    public func drain() async throws -> Bool {
        while let job = try await store.next() {
            try Task.checkCancellation()
            if job.attempts >= Self.maxAttempts {
                try await fallBackToServer(job)
                continue
            }
            await onProgress(try await store.pendingCount())
            try await store.markRunning(job)
            if try await process(job) { return true }
        }
        return false
    }

    private func process(_ job: QueuedTranscriptionJob) async throws -> Bool {
        let outcome: QueuedTranscriptionOutcome
        do {
            outcome = try await transcribe(job)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            var retried = job
            retried.attempts += 1
            if retried.attempts >= Self.maxAttempts {
                try await fallBackToServer(job)
            } else {
                try await store.markRetry(retried, error: error.localizedDescription)
            }
            return false
        }
        guard try await store.isPending(job.annotationClientID) else { return false }
        switch outcome {
        case .waitingForModel:
            try await store.markRetry(job, error: Self.waitingForModelMessage)
            return true
        case .deferredToServer:
            try await fallBackToServer(job)
        case let .onDevice(webVTT, plainText, languageCode):
            var translation: String?
            if job.translateToEnglish, !languageCode.lowercased().hasPrefix("en"),
               let translated = await translate(plainText, languageCode), !translated.isEmpty {
                translation = WebVTTFormatter.formatSingleCue(text: translated, duration: job.clipDurationSeconds)
            }
            guard try await store.isPending(job.annotationClientID) else { return false }
            await applyTranscript(job.annotationClientID, webVTT, languageCode, translation)
            try await store.remove(job.annotationClientID)
        }
        return false
    }

    private func fallBackToServer(_ job: QueuedTranscriptionJob) async throws {
        try await store.remove(job.annotationClientID)
        await requestServerTranscription(job.annotationClientID)
    }
}
