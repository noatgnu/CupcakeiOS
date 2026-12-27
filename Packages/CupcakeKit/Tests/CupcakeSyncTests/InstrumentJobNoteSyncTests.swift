import Foundation
import SwiftData
import Testing

@testable import CupcakeModels
@testable import CupcakeNetworking
@testable import CupcakeSync

final class RecordedRequests: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [(method: String, path: String, body: String)] = []

    func append(_ request: URLRequest) {
        let body = request.httpBody ?? request.httpBodyStream?.readAllData() ?? Data()
        lock.withLock { items.append((request.httpMethod ?? "", request.url?.path ?? "", String(decoding: body, as: UTF8.self))) }
    }

    var all: [(method: String, path: String, body: String)] { lock.withLock { items } }
}

extension SyncServiceTests {
    private func jobNoteContainer() throws -> ModelContainer {
        let schema = Schema([
            CachedInstrumentJob.self,
            CachedInstrumentJobNote.self,
            CachedInstrumentJobAnnotation.self,
            CachedTranscriptionJob.self,
            OutboxEntry.self,
        ])
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
    }

    private func respond(_ request: URLRequest, _ json: String, status: Int = 200) -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
    }

    private func jobNoteService(_ container: ModelContainer) -> InstrumentJobNoteSyncService {
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        return InstrumentJobNoteSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" })
    }

    private func notes(_ container: ModelContainer) throws -> [CachedInstrumentJobNote] {
        try ModelContext(container).fetch(FetchDescriptor<CachedInstrumentJobNote>(sortBy: [SortDescriptor(\.order)]))
    }

    @Test("Job notes: a refetch keeps notes, skips bookings, drops notes deleted on the server and keeps unsynced ones")
    func jobNoteRefetchReplacesServerNotes() async throws {
        StubURLProtocol.handler = { request in
            #expect(request.url!.query?.contains("instrument_job=42") == true)
            return self.respond(request, """
            {"count": 2, "next": null, "previous": null, "results": [
              {"id": 7, "instrument_job": 42, "annotation": 70, "annotation_text": "Column swapped", "annotation_type": "text",
               "role": "staff", "order": 0, "annotation_user": "core.staff", "scratched": true, "can_edit": false, "can_delete": false,
               "created_at": "2026-12-20T10:00:00Z"},
              {"id": 8, "instrument_job": 42, "annotation": 80, "annotation_text": "Instrument booking for Orbitrap", "annotation_type": "booking",
               "role": "staff", "order": 1}
            ]}
            """)
        }
        let container = try jobNoteContainer()
        let context = ModelContext(container)
        let job = CachedInstrumentJob(serverID: 42, jobName: "LRRK2 pulldown")
        context.insert(job)
        context.insert(CachedInstrumentJobNote(serverID: 99, instrumentJobClientID: job.clientID, annotationText: "Deleted on the web"))
        context.insert(CachedInstrumentJobNote(instrumentJobClientID: job.clientID, annotationText: "Written offline", order: 5))
        try context.save()

        try await jobNoteService(container).refetch(jobServerID: 42, jobClientID: job.clientID)

        let cached = try notes(container)
        #expect(cached.map(\.annotationText).sorted() == ["Column swapped", "Written offline"])
        let synced = try #require(cached.first { $0.serverID == 7 })
        #expect(synced.role == "staff")
        #expect(synced.authorUsername == "core.staff")
        #expect(synced.annotationServerID == 70)
        #expect(synced.scratched)
        #expect(!synced.canEdit)
    }

    @Test("Job notes: a text note written offline waits for its job, then posts with the chosen role")
    func jobTextNoteWaitsForJobThenPosts() async throws {
        let requests = RecordedRequests()
        StubURLProtocol.handler = { request in
            requests.append(request)
            return self.respond(request, """
            {"id": 11, "instrument_job": 42, "annotation": 110, "annotation_text": "Recalibrated", "annotation_type": "text",
             "role": "staff", "order": 0, "annotation_user": "core.staff", "can_edit": true, "can_delete": true}
            """, status: 201)
        }
        let container = try jobNoteContainer()
        let context = ModelContext(container)
        let job = CachedInstrumentJob(jobName: "Draft job")
        context.insert(job)
        try context.save()
        let service = jobNoteService(container)

        let clientID = try await service.createLocalTextNote(jobClientID: job.clientID, text: "Recalibrated", role: .staff)
        await #expect(throws: SyncDependencyError.self) { try await service.syncLocallyCreatedTextNote(clientID: clientID) }
        #expect(requests.all.isEmpty)

        job.serverID = 42
        try context.save()
        let serverID = try await service.syncLocallyCreatedTextNote(clientID: clientID)

        #expect(serverID == 11)
        let posted = try #require(requests.all.first)
        #expect(posted.method == "POST")
        #expect(posted.path.hasSuffix("/instrument-job-annotations"))
        #expect(posted.body.contains("\"role\":\"staff\""))
        #expect(posted.body.contains("\"instrument_job\":42"))
        #expect(try notes(container).first?.serverID == 11)
        #expect(try notes(container).first?.authorUsername == "core.staff")
    }

    @Test("Job notes: a text note without a chosen role lets the server decide")
    func jobTextNoteOmitsRoleWhenNotChosen() async throws {
        let requests = RecordedRequests()
        StubURLProtocol.handler = { request in
            requests.append(request)
            return self.respond(request, """
            {"id": 12, "instrument_job": 42, "annotation_text": "Hi", "annotation_type": "text", "role": "user", "order": 0}
            """, status: 201)
        }
        let container = try jobNoteContainer()
        let context = ModelContext(container)
        let job = CachedInstrumentJob(serverID: 42, jobName: "Job")
        context.insert(job)
        try context.save()
        let service = jobNoteService(container)

        let clientID = try await service.createLocalTextNote(jobClientID: job.clientID, text: "Hi", role: nil)
        try await service.syncLocallyCreatedTextNote(clientID: clientID)

        #expect(requests.all.first?.body.contains("role") == false)
        #expect(try notes(container).first?.role == "user")
    }

    @Test("Job notes: a recording uploads to the job upload route with its device transcript, then the transcript is saved")
    func jobRecordingUploadsThenPatchesTranscript() async throws {
        let requests = RecordedRequests()
        StubURLProtocol.handler = { request in
            requests.append(request)
            if request.url!.path.hasSuffix("/upload/instrument-job-annotation-chunks") {
                return self.respond(request, #"{"annotation_id": 300, "instrument_job_annotation_id": 30, "message": "ok"}"#)
            }
            return self.respond(request, #"{"id": 30, "instrument_job": 42, "annotation_type": "audio", "role": "user", "order": 0}"#)
        }
        let container = try jobNoteContainer()
        let context = ModelContext(container)
        let job = CachedInstrumentJob(serverID: 42, jobName: "Job")
        context.insert(job)
        try context.save()
        let service = jobNoteService(container)
        let recording = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
        try Data([0x00, 0x01, 0x02]).write(to: recording)
        defer { try? FileManager.default.removeItem(at: recording) }

        let clientID = try await service.createLocalFileNote(
            jobClientID: job.clientID,
            fileURL: recording,
            fileExtension: "m4a",
            annotationType: "audio",
            role: nil,
            transcription: "WEBVTT\n\n00:00.000 --> 00:01.000\nPeak at 12 minutes",
            language: "en"
        )
        let serverID = try await service.syncLocallyCreatedFileNote(clientID: clientID)

        #expect(serverID == 30)
        let upload = try #require(requests.all.first)
        #expect(upload.path.hasSuffix("/upload/instrument-job-annotation-chunks"))
        #expect(upload.body.contains("name=\"instrument_job_id\"\r\n\r\n42"))
        #expect(upload.body.contains("name=\"auto_transcribe\"\r\n\r\nfalse"))
        #expect(!upload.body.contains("name=\"role\""))
        let patch = try #require(requests.all.last)
        #expect(patch.method == "PATCH")
        #expect(patch.path.hasSuffix("/instrument-job-annotations/30"))
        #expect(patch.body.contains("Peak at 12 minutes"))
        let note = try #require(try notes(container).first)
        #expect(note.serverID == 30)
        #expect(note.pendingFileName == nil)
    }

    @Test("Job notes: a recording with no transcript asks the server to transcribe it")
    func jobRecordingWithoutTranscriptRequestsServerTranscription() async throws {
        let requests = RecordedRequests()
        StubURLProtocol.handler = { request in
            requests.append(request)
            if request.httpMethod == "GET" {
                return self.respond(request, #"{"id": 31, "instrument_job": 42, "annotation": 301, "annotation_type": "audio", "role": "staff", "order": 0, "annotation_user": "testuser", "file_url": "https://example.org/a.m4a"}"#)
            }
            return self.respond(request, #"{"annotation_id": 301, "instrument_job_annotation_id": 31, "message": "ok"}"#)
        }
        let container = try jobNoteContainer()
        let context = ModelContext(container)
        let job = CachedInstrumentJob(serverID: 42, jobName: "Job")
        context.insert(job)
        try context.save()
        let service = jobNoteService(container)

        let clientID = try await service.createLocalFileNote(
            jobClientID: job.clientID, data: Data([0x01]), fileExtension: "m4a", annotationType: "audio", role: .staff
        )
        try await service.syncLocallyCreatedFileNote(clientID: clientID)

        #expect(requests.all.count == 2)
        #expect(requests.all.last?.method == "GET")
        #expect(requests.all.last?.path.hasSuffix("instrument-job-annotations/31") == true)
        let note = try #require(try notes(container).first)
        #expect(note.serverID == 31)
        #expect(note.authorUsername == "testuser")
        #expect(requests.all.first?.body.contains("name=\"auto_transcribe\"\r\n\r\ntrue") == true)
        #expect(requests.all.first?.body.contains("name=\"role\"\r\n\r\nstaff") == true)
    }

    @Test("Job notes: a device transcript for an unsynced note is kept locally and pushed later")
    func jobDeviceTranscriptWaitsForUpload() async throws {
        let requests = RecordedRequests()
        StubURLProtocol.handler = { request in
            requests.append(request)
            return self.respond(request, #"{"id": 40, "instrument_job": 42, "annotation_type": "audio", "role": "user", "order": 0}"#)
        }
        let container = try jobNoteContainer()
        let context = ModelContext(container)
        let job = CachedInstrumentJob(serverID: 42, jobName: "Job")
        context.insert(job)
        let note = CachedInstrumentJobNote(instrumentJobClientID: job.clientID, annotationText: "", annotationType: "audio")
        context.insert(note)
        try context.save()
        let service = jobNoteService(container)

        try await service.applyDeviceTranscription(clientID: note.clientID, transcription: "WEBVTT\n\nhello", language: "en", translation: nil)
        #expect(requests.all.isEmpty)
        #expect(try notes(container).first?.transcription == "WEBVTT\n\nhello")

        let freshContext = ModelContext(container)
        let noteClientID = note.clientID
        let fresh = try #require(try freshContext.fetch(FetchDescriptor<CachedInstrumentJobNote>(predicate: #Predicate { $0.clientID == noteClientID })).first)
        fresh.serverID = 40
        try freshContext.save()
        try await service.syncLocalTranscription(clientID: noteClientID)

        #expect(requests.all.first?.method == "PATCH")
        #expect(requests.all.first?.body.contains("\"annotation_data\"") == true)
    }

    @Test("Job notes: deleting an unsynced note removes it locally without a request")
    func jobUnsyncedDeleteIsLocal() async throws {
        StubURLProtocol.handler = { request in
            Issue.record("Unexpected request \(request.url!.path)")
            return self.respond(request, "{}", status: 500)
        }
        let container = try jobNoteContainer()
        let context = ModelContext(container)
        let job = CachedInstrumentJob(jobName: "Job")
        context.insert(job)
        try context.save()
        let service = jobNoteService(container)
        let clientID = try await service.createLocalTextNote(jobClientID: job.clientID, text: "Oops", role: nil)

        try await service.deleteNote(clientID: clientID)

        #expect(try notes(container).isEmpty)
    }

    @Test("Job notes: a finished server transcription is found by its annotation id and refreshed")
    func jobTranscriptionRefreshByAnnotationID() async throws {
        StubURLProtocol.handler = { request in
            #expect(request.url!.path.hasSuffix("/instrument-job-annotations/50"))
            return self.respond(request, """
            {"id": 50, "instrument_job": 42, "annotation": 500, "annotation_type": "audio", "role": "staff", "order": 0,
             "transcribed": true, "transcription": "WEBVTT\\n\\nDone", "language": "en"}
            """)
        }
        let container = try jobNoteContainer()
        let context = ModelContext(container)
        let job = CachedInstrumentJob(serverID: 42, jobName: "Job")
        context.insert(job)
        context.insert(CachedInstrumentJobNote(serverID: 50, annotationServerID: 500, instrumentJobClientID: job.clientID, annotationText: "", annotationType: "audio"))
        try context.save()

        let refreshed = try await jobNoteService(container).refreshTranscription(annotationServerID: 500)
        let missing = try await jobNoteService(container).refreshTranscription(annotationServerID: 999)

        #expect(refreshed)
        #expect(!missing)
        #expect(try notes(container).first?.transcription == "WEBVTT\n\nDone")
        #expect(try notes(container).first?.transcribed == true)
    }

    @Test("Job notes: the booking cache keeps only bookings")
    func bookingCacheDropsNotes() async throws {
        StubURLProtocol.handler = { request in
            self.respond(request, """
            {"count": 2, "next": null, "previous": null, "results": [
              {"id": 1, "instrument_job": 42, "annotation_text": "Note", "annotation_type": "text", "role": "user", "order": 0},
              {"id": 2, "instrument_job": 42, "annotation_text": "Booking", "annotation_type": "booking", "role": "staff", "order": 1}
            ]}
            """)
        }
        let container = try jobNoteContainer()
        let context = ModelContext(container)
        let job = CachedInstrumentJob(serverID: 42, jobName: "Job")
        context.insert(job)
        context.insert(CachedInstrumentJobAnnotation(serverID: 1, instrumentJobClientID: job.clientID, annotationText: "Note", annotationType: "text"))
        try context.save()
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let jobSync = InstrumentJobSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" })
        let service = InstrumentJobAnnotationSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" }, instrumentJobSync: jobSync)

        try await service.refetchAnnotations(jobServerID: 42, jobClientID: job.clientID)

        let cached = try ModelContext(container).fetch(FetchDescriptor<CachedInstrumentJobAnnotation>())
        #expect(cached.map(\.serverID) == [2])
    }

    @Test("Job notes: the outbox replays a queued text note and waits on an unsynced job")
    func outboxReplaysJobTextNote() async throws {
        let requests = RecordedRequests()
        StubURLProtocol.handler = { request in
            requests.append(request)
            return self.respond(request, #"{"id": 60, "instrument_job": 42, "annotation_text": "Queued", "annotation_type": "text", "role": "user", "order": 0}"#, status: 201)
        }
        let container = try makeInMemoryJobOutboxContainer()
        let context = ModelContext(container)
        let job = CachedInstrumentJob(jobName: "Job")
        context.insert(job)
        try context.save()
        let apiClient = APIClient(baseURL: URL(string: "https://example.test/api/v1/")!, session: StubURLProtocol.makeSession())
        let noteSync = InstrumentJobNoteSyncService(modelContainer: container, apiClient: apiClient, deviceToken: { "test-token" })
        let outbox = makeOutbox(container: container, apiClient: apiClient, noteSync: noteSync)
        let clientID = try await noteSync.createLocalTextNote(jobClientID: job.clientID, text: "Queued", role: nil)
        try await outbox.enqueueCreateInstrumentJobTextNote(clientID: clientID)

        await outbox.replayPending()
        #expect(requests.all.isEmpty)
        #expect(try await outbox.hasPendingEntries(relatedClientID: clientID))

        job.serverID = 42
        try context.save()
        await outbox.replayPending()

        #expect(requests.all.count == 1)
        #expect(try await !outbox.hasPendingEntries(relatedClientID: clientID))
        #expect(try notes(container).first?.serverID == 60)
    }

    private func makeInMemoryJobOutboxContainer() throws -> ModelContainer {
        let schema = Schema([
            CachedRecordAuthor.self,
            CachedSessionAnnotationMetadataLink.self,
            CachedProtocol.self,
            CachedProtocolSection.self,
            CachedProtocolStep.self,
            CachedSession.self,
            CachedStepAnnotation.self,
            CachedSessionAnnotation.self,
            CachedStepReagent.self,
            CachedReagent.self,
            CachedStoredReagent.self,
            CachedReagentAction.self,
            CachedProject.self,
            CachedInstrumentJob.self,
            CachedInstrumentJobNote.self,
            CachedTimeKeeper.self,
            CachedTranscriptionTerm.self,
            CachedTranscriptionJob.self,
            OutboxEntry.self,
        ])
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
    }

    private func makeOutbox(container: ModelContainer, apiClient: APIClient, noteSync: InstrumentJobNoteSyncService) -> OutboxService {
        let token: @Sendable () -> String? = { "test-token" }
        return OutboxService(
            modelContainer: container,
            protocolSync: ProtocolSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            sessionSync: SessionSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            stepReagentSync: StepReagentSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            stepAnnotationSync: StepAnnotationSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            sessionAnnotationSync: SessionAnnotationSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            inventorySync: InventorySyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            instrumentSync: InstrumentSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            projectSync: ProjectSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            instrumentJobSync: InstrumentJobSyncService(modelContainer: container, apiClient: apiClient, deviceToken: token),
            instrumentJobNoteSync: noteSync
        )
    }
}
