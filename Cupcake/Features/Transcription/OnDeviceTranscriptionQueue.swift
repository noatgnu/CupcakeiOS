import CupcakeModels
import CupcakeNetworking
import CupcakeSync
import CupcakeTranscription
import Foundation
import SwiftData
import Translation
#if os(iOS)
import BackgroundTasks
#endif

@ModelActor
actor SwiftDataTranscriptionQueueStore: TranscriptionQueueStore {
    func next() throws -> QueuedTranscriptionJob? {
        var descriptor = FetchDescriptor<CachedTranscriptionJob>(sortBy: [SortDescriptor(\.createdAt)])
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first.map(Self.queued)
    }

    func markRunning(_ job: QueuedTranscriptionJob) throws {
        guard let row = try row(job.annotationClientID) else { return }
        row.state = TranscriptionJobState.running.rawValue
        row.attempts = job.attempts + 1
        try modelContext.save()
    }

    func markRetry(_ job: QueuedTranscriptionJob, error: String?) throws {
        guard let row = try row(job.annotationClientID) else { return }
        row.state = TranscriptionJobState.queued.rawValue
        row.attempts = job.attempts
        row.lastError = error
        row.createdAt = Date()
        try modelContext.save()
    }

    func isPending(_ annotationClientID: UUID) throws -> Bool {
        try row(annotationClientID) != nil
    }

    func remove(_ annotationClientID: UUID) throws {
        guard let row = try row(annotationClientID) else { return }
        let fileName = row.audioFileName
        modelContext.delete(row)
        try modelContext.save()
        try? FileManager.default.removeItem(at: OnDeviceTranscriptionQueue.audioURL(fileName: fileName))
    }

    func pendingCount() throws -> Int {
        try modelContext.fetchCount(FetchDescriptor<CachedTranscriptionJob>())
    }

    func requeueInterrupted() throws {
        let running = TranscriptionJobState.running.rawValue
        let rows = try modelContext.fetch(FetchDescriptor<CachedTranscriptionJob>(predicate: #Predicate { $0.state == running }))
        rows.forEach { $0.state = TranscriptionJobState.queued.rawValue }
        try modelContext.save()
    }

    func insert(_ job: QueuedTranscriptionJob) throws {
        if let existing = try row(job.annotationClientID) {
            modelContext.delete(existing)
        }
        modelContext.insert(CachedTranscriptionJob(
            annotationClientID: job.annotationClientID,
            audioFileName: job.audioFileName,
            languageCode: job.snapshot.languageCode,
            engineKind: job.snapshot.engineKind.rawValue,
            vocabularyJSON: job.snapshot.vocabularyJSON,
            spokenFormsJSON: job.snapshot.spokenFormsJSON,
            translateToEnglish: job.translateToEnglish,
            clipDurationSeconds: job.clipDurationSeconds,
            createdAt: job.createdAt
        ))
        try modelContext.save()
    }

    private func row(_ annotationClientID: UUID) throws -> CachedTranscriptionJob? {
        try modelContext.fetch(
            FetchDescriptor<CachedTranscriptionJob>(predicate: #Predicate { $0.annotationClientID == annotationClientID })
        ).first
    }

    private static func queued(_ row: CachedTranscriptionJob) -> QueuedTranscriptionJob {
        QueuedTranscriptionJob(
            annotationClientID: row.annotationClientID,
            audioFileName: row.audioFileName,
            snapshot: TranscriptionSnapshot.decode(
                engineKind: row.engineKind,
                languageCode: row.languageCode,
                vocabularyJSON: row.vocabularyJSON,
                spokenFormsJSON: row.spokenFormsJSON
            ),
            translateToEnglish: row.translateToEnglish,
            clipDurationSeconds: row.clipDurationSeconds,
            attempts: row.attempts,
            createdAt: row.createdAt
        )
    }
}

@MainActor
final class OnDeviceTranscriptionQueue {
    static let shared = OnDeviceTranscriptionQueue()
    static let backgroundTaskIdentifier = "info.proteo.cupcake.transcription"

    private final class WeakSession {
        weak var session: AppSession?
        init(_ session: AppSession) { self.session = session }
    }

    private var sessions: [ObjectIdentifier: WeakSession] = [:]
    private var runner: Task<Void, Never>?
    private var rerunRequested = false
    private var lastEnqueuedAt = Date.distantPast
    #if os(iOS)
    private var backgroundTask: AnyObject?
    #endif

    nonisolated static var directory: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TranscriptionQueue", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    nonisolated static func audioURL(fileName: String) -> URL {
        directory.appendingPathComponent(fileName)
    }

    static func snapshot(
        engineKind: TranscriptionEngineKind,
        languageCode: String,
        contextualVocabulary: [String],
        in modelContext: ModelContext
    ) -> TranscriptionSnapshot {
        TranscriptionSnapshot(
            engineKind: engineKind,
            languageCode: languageCode,
            vocabulary: contextualVocabulary.isEmpty ? DictationTerms.globalTexts(in: modelContext) : contextualVocabulary,
            spokenForms: DictationTerms.spokenForms(in: modelContext)
        )
    }

    nonisolated static func translationInstalled(from languageCode: String) async -> Bool {
        guard #available(iOS 26.0, macOS 26.0, *), !languageCode.lowercased().hasPrefix("en") else { return false }
        let status = await LanguageAvailability().status(
            from: Locale.Language(identifier: languageCode),
            to: Locale.Language(identifier: "en")
        )
        return status == .installed
    }

    func enqueue(
        annotationClientID: UUID,
        audioURL: URL,
        snapshot: TranscriptionSnapshot,
        translateToEnglish: Bool,
        clipDurationSeconds: Double,
        session: AppSession
    ) async throws {
        let fileName = "\(annotationClientID.uuidString).\(audioURL.pathExtension.isEmpty ? "m4a" : audioURL.pathExtension)"
        let destination = Self.audioURL(fileName: fileName)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.copyItem(at: audioURL, to: destination)
        let store = SwiftDataTranscriptionQueueStore(modelContainer: session.modelContainer)
        try await store.insert(QueuedTranscriptionJob(
            annotationClientID: annotationClientID,
            audioFileName: fileName,
            snapshot: snapshot,
            translateToEnglish: translateToEnglish,
            clipDurationSeconds: clipDurationSeconds
        ))
        lastEnqueuedAt = Date()
        resume(for: session)
    }

    func cancel(annotationClientID: UUID, session: AppSession) async {
        let store = SwiftDataTranscriptionQueueStore(modelContainer: session.modelContainer)
        guard (try? await store.isPending(annotationClientID)) == true else { return }
        try? await store.remove(annotationClientID)
        await Self.requestServerTranscription(annotationClientID, services: session.makeSyncServices())
    }

    func resume(for session: AppSession) {
        sessions[ObjectIdentifier(session)] = WeakSession(session)
        guard runner == nil else {
            rerunRequested = true
            return
        }
        runner = Task { await runLoop() }
    }

    private func runLoop() async {
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-hold-transcription-queue") {
            while Date().timeIntervalSince(lastEnqueuedAt) < 20 {
                try? await Task.sleep(for: .seconds(1))
            }
        }
        repeat {
            rerunRequested = false
            sessions = sessions.filter { $0.value.session != nil }
            var waitingForModel = false
            for entry in sessions.values {
                guard let session = entry.session else { continue }
                if await drain(session) { waitingForModel = true }
            }
            if waitingForModel {
                finishBackgroundTask(success: true)
                await DeviceDownloadQueue.shared.waitUntilFinished(DeviceDownloadRequests.whisperKey(WhisperModelStore.activeModelVariant))
                rerunRequested = true
            }
        } while rerunRequested
        runner = nil
        finishBackgroundTask(success: true)
    }

    private func drain(_ session: AppSession) async -> Bool {
        let store = SwiftDataTranscriptionQueueStore(modelContainer: session.modelContainer)
        try? await store.requeueInterrupted()
        let pending = (try? await store.pendingCount()) ?? 0
        guard pending > 0 else { return false }
        beginBackgroundTask(pending: pending)
        let services = session.makeSyncServices()
        let processor = TranscriptionQueueProcessor(
            store: store,
            transcribe: { job in try await Self.transcribe(job) },
            translate: { text, languageCode in await Self.translate(text, from: languageCode) },
            applyTranscript: { id, transcript, language, translation in
                await Self.apply(id, transcript: transcript, language: language, translation: translation, services: services)
            },
            requestServerTranscription: { id in await Self.requestServerTranscription(id, services: services) },
            onProgress: { remaining in await self.updateBackgroundTask(remaining: remaining) }
        )
        return (try? await processor.drain()) ?? false
    }

    nonisolated private static func transcribe(_ job: QueuedTranscriptionJob) async throws -> QueuedTranscriptionOutcome {
        if await isAwaitingModelDownload(job.snapshot.engineKind) { return .waitingForModel }
        let engine = TranscriptionEngineFactory.makeEngine(kind: job.snapshot.engineKind)
        let audioURL = audioURL(fileName: job.audioFileName)
        let vocabulary = job.snapshot.vocabulary
        let forms = job.snapshot.spokenForms
        let result = try await engine.transcribe(fileURL: audioURL, languageCode: job.snapshot.languageCode, vocabulary: vocabulary)
        let text = SpokenTermNormalizer.normalize(result.text, terms: vocabulary, spokenForms: forms)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .deferredToServer }
        let segments = result.segments.map {
            TranscriptionSegment(
                text: SpokenTermNormalizer.normalize($0.text, terms: vocabulary, spokenForms: forms),
                timestamp: $0.timestamp,
                duration: $0.duration
            )
        }
        let webVTT = segments.isEmpty
            ? WebVTTFormatter.formatSingleCue(text: text, duration: job.clipDurationSeconds)
            : WebVTTFormatter.format(segments: segments)
        let baseLanguage = Locale(identifier: job.snapshot.languageCode).language.languageCode?.identifier ?? job.snapshot.languageCode
        return .onDevice(webVTT: webVTT, plainText: text, languageCode: baseLanguage)
    }

    private static func isAwaitingModelDownload(_ kind: TranscriptionEngineKind) -> Bool {
        guard kind == .whisperKit else { return false }
        let variant = WhisperModelStore.activeModelVariant
        guard !WhisperModelStore.knownDownloadedVariants.contains(variant) else { return false }
        return DeviceDownloadQueue.shared.job(DeviceDownloadRequests.whisperKey(variant))?.isActive == true
    }

    nonisolated private static func translate(_ text: String, from languageCode: String) async -> String? {
        guard #available(iOS 26.0, macOS 26.0, *) else { return nil }
        let source = Locale.Language(identifier: languageCode)
        let target = Locale.Language(identifier: "en")
        let status = await LanguageAvailability().status(from: source, to: target)
        guard status == .installed else { return nil }
        let session = TranslationSession(installedSource: source, target: target)
        return try? await session.translate(text).targetText
    }

    nonisolated private static func apply(
        _ annotationClientID: UUID,
        transcript: String,
        language: String,
        translation: String?,
        services: SyncServices
    ) async {
        if await services.instrumentJobNoteSync.contains(clientID: annotationClientID) {
            do {
                try await services.instrumentJobNoteSync.applyDeviceTranscription(
                    clientID: annotationClientID,
                    transcription: transcript,
                    language: language,
                    translation: translation
                )
            } catch InstrumentJobNoteSyncError.noteNotCached {
                return
            } catch {
                try? await services.outboxSync.enqueueUpdateInstrumentJobNoteTranscription(clientID: annotationClientID)
            }
            return
        }
        if await services.sessionAnnotationSync.contains(clientID: annotationClientID) {
            do {
                try await services.sessionAnnotationSync.applyDeviceTranscription(
                    clientID: annotationClientID,
                    transcription: transcript,
                    language: language,
                    translation: translation
                )
            } catch SessionAnnotationSyncError.annotationNotCached {
                return
            } catch {
                try? await services.outboxSync.enqueueUpdateSessionAnnotationTranscription(clientID: annotationClientID)
            }
            return
        }
        do {
            try await services.stepAnnotationSync.applyDeviceTranscription(
                clientID: annotationClientID,
                transcription: transcript,
                language: language,
                translation: translation
            )
        } catch StepAnnotationSyncError.annotationNotCached {
            return
        } catch {
            try? await services.outboxSync.enqueueUpdateStepAnnotationTranscription(clientID: annotationClientID)
        }
    }

    nonisolated private static func requestServerTranscription(_ annotationClientID: UUID, services: SyncServices) async {
        if await services.instrumentJobNoteSync.contains(clientID: annotationClientID) {
            do {
                try await services.instrumentJobNoteSync.requestServerTranscription(clientID: annotationClientID)
            } catch {
                try? await services.outboxSync.enqueueRequestInstrumentJobNoteTranscription(clientID: annotationClientID)
            }
            return
        }
        if await services.sessionAnnotationSync.contains(clientID: annotationClientID) {
            do {
                try await services.sessionAnnotationSync.requestServerTranscription(clientID: annotationClientID)
            } catch {
                try? await services.outboxSync.enqueueRequestSessionAnnotationTranscription(clientID: annotationClientID)
            }
            return
        }
        do {
            try await services.stepAnnotationSync.requestServerTranscription(clientID: annotationClientID)
        } catch StepAnnotationSyncError.annotationNotCached {
            return
        } catch {
            try? await services.outboxSync.enqueueRequestStepAnnotationTranscription(clientID: annotationClientID)
        }
    }

    func registerBackgroundTask() {
        #if os(iOS)
        if #available(iOS 26.0, *) {
            BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.backgroundTaskIdentifier, using: .main) { task in
                MainActor.assumeIsolated {
                    guard let task = task as? BGContinuedProcessingTask else {
                        task.setTaskCompleted(success: false)
                        return
                    }
                    OnDeviceTranscriptionQueue.shared.adopt(task)
                }
            }
        }
        #endif
    }

    private func beginBackgroundTask(pending: Int) {
        #if os(iOS)
        guard #available(iOS 26.0, *), backgroundTask == nil else { return }
        let request = BGContinuedProcessingTaskRequest(
            identifier: Self.backgroundTaskIdentifier,
            title: "Transcribing notes",
            subtitle: Self.subtitle(remaining: pending)
        )
        request.strategy = .queue
        try? BGTaskScheduler.shared.submit(request)
        #endif
    }

    #if os(iOS)
    @available(iOS 26.0, *)
    private func adopt(_ task: BGContinuedProcessingTask) {
        guard runner != nil else {
            task.setTaskCompleted(success: true)
            return
        }
        backgroundTask = task
        task.progress.totalUnitCount = 1
        task.expirationHandler = { [weak self] in
            Task { @MainActor in
                self?.runner?.cancel()
                self?.finishBackgroundTask(success: false)
            }
        }
    }
    #endif

    private func updateBackgroundTask(remaining: Int) {
        #if os(iOS)
        guard #available(iOS 26.0, *), let task = backgroundTask as? BGContinuedProcessingTask else { return }
        task.updateTitle("Transcribing notes", subtitle: Self.subtitle(remaining: remaining))
        #endif
    }

    private func finishBackgroundTask(success: Bool) {
        #if os(iOS)
        guard #available(iOS 26.0, *), let task = backgroundTask as? BGContinuedProcessingTask else { return }
        backgroundTask = nil
        task.progress.completedUnitCount = task.progress.totalUnitCount
        task.setTaskCompleted(success: success)
        #endif
    }

    private static func subtitle(remaining: Int) -> String {
        remaining == 1 ? "1 note left" : "\(remaining) notes left"
    }
}
