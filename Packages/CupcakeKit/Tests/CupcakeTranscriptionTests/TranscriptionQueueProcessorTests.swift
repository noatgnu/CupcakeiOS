import Foundation
import Testing

@testable import CupcakeTranscription

private actor FakeQueueStore: TranscriptionQueueStore {
    var jobs: [UUID: QueuedTranscriptionJob]

    init(_ jobs: [QueuedTranscriptionJob]) {
        self.jobs = Dictionary(uniqueKeysWithValues: jobs.map { ($0.annotationClientID, $0) })
    }

    func next() -> QueuedTranscriptionJob? {
        jobs.values.sorted { $0.createdAt < $1.createdAt }.first
    }

    func markRunning(_ job: QueuedTranscriptionJob) {
        var running = job
        running.attempts += 1
        jobs[job.annotationClientID] = running
    }

    func markRetry(_ job: QueuedTranscriptionJob, error: String?) {
        var retried = job
        retried.createdAt = Date(timeIntervalSince1970: 1_000_000)
        jobs[job.annotationClientID] = retried
    }

    func isPending(_ annotationClientID: UUID) -> Bool {
        jobs[annotationClientID] != nil
    }

    func remove(_ annotationClientID: UUID) {
        jobs[annotationClientID] = nil
    }

    func pendingCount() -> Int {
        jobs.count
    }
}

private actor Recorder {
    var transcribed: [UUID] = []
    var applied: [(UUID, String, String?)] = []
    var server: [UUID] = []
    var translated: [String] = []
    var pendingWhileApplying: [Bool] = []

    func transcribed(_ id: UUID) { transcribed.append(id) }
    func applied(_ id: UUID, _ vtt: String, _ translation: String?) { applied.append((id, vtt, translation)) }
    func server(_ id: UUID) { server.append(id) }
    func translated(_ text: String) { translated.append(text) }
    func pending(_ value: Bool) { pendingWhileApplying.append(value) }
}

private struct DecoderCrash: Error {}

@Suite("TranscriptionQueueProcessor")
struct TranscriptionQueueProcessorTests {
    private let snapshot = TranscriptionSnapshot(engineKind: .whisperKit, languageCode: "fr-FR", vocabulary: ["RAB8A"], spokenForms: [:])

    private func job(_ id: UUID, at seconds: TimeInterval, language: String = "fr-FR", translate: Bool = false, attempts: Int = 0) -> QueuedTranscriptionJob {
        var snapshot = self.snapshot
        snapshot.languageCode = language
        return QueuedTranscriptionJob(
            annotationClientID: id,
            audioFileName: "\(id).m4a",
            snapshot: snapshot,
            translateToEnglish: translate,
            clipDurationSeconds: 8,
            attempts: attempts,
            createdAt: Date(timeIntervalSince1970: seconds)
        )
    }

    private func onDevice(_ text: String, _ language: String = "fr-FR") -> QueuedTranscriptionOutcome {
        .onDevice(webVTT: "WEBVTT\n\n00:00.000 --> 00:08.000\n\(text)", plainText: text, languageCode: language)
    }

    @Test("drains jobs oldest first, applying each transcript before removing the job")
    func drainsOldestFirst() async throws {
        let first = UUID(), second = UUID()
        let store = FakeQueueStore([job(second, at: 20), job(first, at: 10)])
        let recorder = Recorder()
        try await TranscriptionQueueProcessor(
            store: store,
            transcribe: { job in await recorder.transcribed(job.annotationClientID); return onDevice("note") },
            translate: { _, _ in nil },
            applyTranscript: { id, vtt, _, translation in
                await recorder.pending(await store.isPending(id))
                await recorder.applied(id, vtt, translation)
            },
            requestServerTranscription: { id in await recorder.server(id) }
        ).drain()

        #expect(await recorder.transcribed == [first, second])
        #expect(await recorder.applied.map(\.0) == [first, second])
        #expect(await recorder.pendingWhileApplying == [true, true])
        #expect(await recorder.server.isEmpty)
        #expect(await store.pendingCount() == 0)
    }

    @Test("translates only when asked and the speech is not English")
    func translatesOnlyWhenAsked() async throws {
        let french = UUID(), english = UUID(), plain = UUID()
        let store = FakeQueueStore([
            job(french, at: 1, translate: true),
            job(english, at: 2, language: "en-US", translate: true),
            job(plain, at: 3),
        ])
        let recorder = Recorder()
        try await TranscriptionQueueProcessor(
            store: store,
            transcribe: { job in onDevice("texte", job.snapshot.languageCode) },
            translate: { text, _ in await recorder.translated(text); return "English text" },
            applyTranscript: { id, vtt, _, translation in await recorder.applied(id, vtt, translation) },
            requestServerTranscription: { _ in }
        ).drain()

        #expect(await recorder.translated == ["texte"])
        let applied = await recorder.applied
        #expect(applied.first { $0.0 == french }?.2?.contains("English text") == true)
        #expect(applied.first { $0.0 == english }?.2 == nil)
        #expect(applied.first { $0.0 == plain }?.2 == nil)
    }

    @Test("a job cancelled while it runs is not applied")
    func cancelledJobIsNotApplied() async throws {
        let id = UUID()
        let store = FakeQueueStore([job(id, at: 1)])
        let recorder = Recorder()
        try await TranscriptionQueueProcessor(
            store: store,
            transcribe: { job in await store.remove(job.annotationClientID); return onDevice("late") },
            translate: { _, _ in nil },
            applyTranscript: { id, vtt, _, translation in await recorder.applied(id, vtt, translation) },
            requestServerTranscription: { id in await recorder.server(id) }
        ).drain()

        #expect(await recorder.applied.isEmpty)
        #expect(await recorder.server.isEmpty)
    }

    @Test("a deferred outcome hands the note to the server")
    func deferredFallsBackToServer() async throws {
        let id = UUID()
        let store = FakeQueueStore([job(id, at: 1)])
        let recorder = Recorder()
        try await TranscriptionQueueProcessor(
            store: store,
            transcribe: { _ in .deferredToServer },
            translate: { _, _ in nil },
            applyTranscript: { id, vtt, _, translation in await recorder.applied(id, vtt, translation) },
            requestServerTranscription: { id in await recorder.server(id) }
        ).drain()

        #expect(await recorder.server == [id])
        #expect(await recorder.applied.isEmpty)
        #expect(await store.pendingCount() == 0)
    }

    @Test("a job waiting for its model stays queued without using an attempt, then runs once the model is ready")
    func waitingForModelKeepsTheJob() async throws {
        let id = UUID()
        let store = FakeQueueStore([job(id, at: 1)])
        let recorder = Recorder()
        let waiting = try await TranscriptionQueueProcessor(
            store: store,
            transcribe: { _ in .waitingForModel },
            translate: { _, _ in nil },
            applyTranscript: { id, vtt, _, translation in await recorder.applied(id, vtt, translation) },
            requestServerTranscription: { id in await recorder.server(id) }
        ).drain()

        #expect(waiting)
        #expect(await store.jobs[id]?.attempts == 0)
        #expect(await recorder.server.isEmpty)

        let stillWaiting = try await TranscriptionQueueProcessor(
            store: store,
            transcribe: { _ in self.onDevice("bonjour") },
            translate: { _, _ in nil },
            applyTranscript: { id, vtt, _, translation in await recorder.applied(id, vtt, translation) },
            requestServerTranscription: { id in await recorder.server(id) }
        ).drain()

        #expect(!stillWaiting)
        #expect(await recorder.applied.map(\.0) == [id])
        #expect(await store.pendingCount() == 0)
    }

    @Test("a failing job is retried once, after the others, then handed to the server")
    func failingJobRetriesThenFallsBack() async throws {
        let broken = UUID(), fine = UUID()
        let store = FakeQueueStore([job(broken, at: 1), job(fine, at: 2)])
        let recorder = Recorder()
        try await TranscriptionQueueProcessor(
            store: store,
            transcribe: { job in
                await recorder.transcribed(job.annotationClientID)
                if job.annotationClientID == broken { throw DecoderCrash() }
                return onDevice("ok")
            },
            translate: { _, _ in nil },
            applyTranscript: { id, vtt, _, translation in await recorder.applied(id, vtt, translation) },
            requestServerTranscription: { id in await recorder.server(id) }
        ).drain()

        #expect(await recorder.transcribed == [broken, fine, broken])
        #expect(await recorder.applied.map(\.0) == [fine])
        #expect(await recorder.server == [broken])
    }

    @Test("a job that already crashed the app twice is not run again")
    func crashedJobIsNotRerun() async throws {
        let id = UUID()
        let store = FakeQueueStore([job(id, at: 1, attempts: TranscriptionQueueProcessor.maxAttempts)])
        let recorder = Recorder()
        try await TranscriptionQueueProcessor(
            store: store,
            transcribe: { job in await recorder.transcribed(job.annotationClientID); return onDevice("x") },
            translate: { _, _ in nil },
            applyTranscript: { _, _, _, _ in },
            requestServerTranscription: { id in await recorder.server(id) }
        ).drain()

        #expect(await recorder.transcribed.isEmpty)
        #expect(await recorder.server == [id])
    }

    @Test("the term snapshot survives persistence, and a corrupt one still transcribes without terms")
    func snapshotRoundTrip() {
        let original = TranscriptionSnapshot(
            engineKind: .whisperKit,
            languageCode: "fr-FR",
            vocabulary: ["RAB8A", "SDS-PAGE", "Quote \"x\""],
            spokenForms: ["rab eight a": "RAB8A"]
        )
        let decoded = TranscriptionSnapshot.decode(
            engineKind: original.engineKind.rawValue,
            languageCode: original.languageCode,
            vocabularyJSON: original.vocabularyJSON,
            spokenFormsJSON: original.spokenFormsJSON
        )
        #expect(decoded == original)

        let corrupt = TranscriptionSnapshot.decode(engineKind: "gone", languageCode: "fr-FR", vocabularyJSON: "not json", spokenFormsJSON: "")
        #expect(corrupt.engineKind == .whisperKit)
        #expect(corrupt.vocabulary.isEmpty)
        #expect(corrupt.spokenForms.isEmpty)
    }
}
