import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData

public enum InstrumentJobNoteRole: String, Sendable, CaseIterable {
    case user
    case staff
}

public actor InstrumentJobNoteSyncService {
    let apiClient: APIClient
    let deviceToken: @Sendable () -> String?
    let store: InstrumentJobNoteStore
    private let attachmentContextKey: String?

    public init(
        modelContainer: ModelContainer,
        apiClient: APIClient,
        deviceToken: @escaping @Sendable () -> String?,
        attachmentContextKey: String? = nil
    ) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
        self.store = InstrumentJobNoteStore(modelContainer: modelContainer)
        self.attachmentContextKey = attachmentContextKey
    }

    public func refetch(jobServerID: Int64, jobClientID: UUID) async throws {
        guard let token = deviceToken() else { return }
        let dtos: [InstrumentJobAnnotationDTO] = try await apiClient.fetchAllPages(
            path: "instrument-job-annotations/",
            query: [URLQueryItem(name: "instrument_job", value: String(jobServerID))],
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.replaceServerNotes(dtos.filter { !Self.isBooking($0) }, jobClientID: jobClientID)
    }

    static func isBooking(_ dto: InstrumentJobAnnotationDTO) -> Bool {
        dto.annotationType == "booking"
    }

    @discardableResult
    public func createLocalTextNote(jobClientID: UUID, text: String, role: InstrumentJobNoteRole?) async throws -> UUID {
        try await store.insertLocal(
            clientID: UUID(),
            jobClientID: jobClientID,
            text: text,
            annotationType: "text",
            role: role,
            pendingFileName: nil
        )
    }

    @discardableResult
    public func createLocalFileNote(
        jobClientID: UUID,
        fileURL: URL,
        fileExtension: String,
        annotationType: String,
        role: InstrumentJobNoteRole?,
        transcription: String? = nil,
        language: String? = nil,
        translation: String? = nil
    ) async throws -> UUID {
        let clientID = UUID()
        let fileName = try PendingAnnotationFileStorage.persist(fileURL, clientID: clientID, fileExtension: fileExtension, contextKey: attachmentContextKey)
        return try await store.insertLocal(
            clientID: clientID,
            jobClientID: jobClientID,
            text: "",
            annotationType: annotationType,
            role: role,
            pendingFileName: fileName,
            transcription: transcription,
            language: language,
            translation: translation
        )
    }

    @discardableResult
    public func createLocalFileNote(
        jobClientID: UUID,
        data: Data,
        fileExtension: String,
        annotationType: String,
        role: InstrumentJobNoteRole?
    ) async throws -> UUID {
        let clientID = UUID()
        let fileName = try PendingAnnotationFileStorage.persist(data, clientID: clientID, fileExtension: fileExtension, contextKey: attachmentContextKey)
        return try await store.insertLocal(
            clientID: clientID,
            jobClientID: jobClientID,
            text: "",
            annotationType: annotationType,
            role: role,
            pendingFileName: fileName
        )
    }

    @discardableResult
    public func syncLocallyCreatedTextNote(clientID: UUID) async throws -> Int64 {
        let token = try requireToken()
        let fields = try await store.uploadFields(clientID: clientID)
        if let serverID = fields.serverID { return serverID }
        guard let jobServerID = fields.jobServerID else { throw SyncDependencyError.parentNotSynced }
        let dto: InstrumentJobAnnotationDTO = try await apiClient.send(
            "instrument-job-annotations/",
            method: .post,
            body: CreateInstrumentJobNoteRequest(
                instrumentJob: jobServerID,
                annotationData: AnnotationDataRequest(annotationType: "text", annotation: fields.text),
                role: fields.role
            ),
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.adoptServerNote(clientID: clientID, dto: dto)
        return dto.id
    }

    @discardableResult
    public func syncLocallyCreatedFileNote(clientID: UUID) async throws -> Int64 {
        let token = try requireToken()
        let fields = try await store.uploadFields(clientID: clientID)
        if let serverID = fields.serverID { return serverID }
        guard let jobServerID = fields.jobServerID else { throw SyncDependencyError.parentNotSynced }
        guard let pendingFileName = fields.pendingFileName else { throw InstrumentJobNoteSyncError.fileUnavailable }
        let authorization = "DeviceToken \(token)"
        let fileURL = PendingAnnotationFileStorage.url(forFileName: pendingFileName, contextKey: attachmentContextKey)
        let fileData = try Data(contentsOf: fileURL)
        let mimeType = AnnotationMimeType.mimeType(annotationType: fields.annotationType, fileExtension: fileURL.pathExtension)
        let isMedia = ["audio", "video"].contains(fields.annotationType)
        let awaitingDevice = try await store.hasPendingDeviceTranscription(clientID: clientID)

        var form = MultipartFormBuilder()
        form.addField(name: "instrument_job_id", value: String(jobServerID))
        form.addField(name: "annotation_type", value: fields.annotationType)
        if let role = fields.role {
            form.addField(name: "role", value: role)
        }
        form.addField(name: "auto_transcribe", value: isMedia && fields.transcription == nil && !awaitingDevice ? "true" : "false")
        form.addField(name: "sha256", value: SHA256Checksum.hexDigest(of: fileData))
        form.addField(name: "filename", value: fileURL.lastPathComponent)
        form.addFile(name: "file", filename: fileURL.lastPathComponent, mimeType: mimeType, data: fileData)

        let response: InstrumentJobNoteUploadResponse = try await apiClient.sendMultipart(
            "upload/instrument-job-annotation-chunks/",
            body: form,
            authorizationHeader: authorization
        )
        if let warning = response.warning ?? response.error {
            throw InstrumentJobNoteSyncError.uploadFailed(warning)
        }
        guard let noteServerID = response.instrumentJobAnnotationId else {
            throw InstrumentJobNoteSyncError.uploadFailed(response.message ?? "Upload did not return a job note id")
        }
        var serverNote: InstrumentJobAnnotationDTO?
        if fields.transcription != nil || fields.translation != nil {
            serverNote = try await apiClient.send(
                "instrument-job-annotations/\(noteServerID)/",
                method: .patch,
                body: UpdateInstrumentJobNoteTranscriptionRequest(
                    transcription: fields.transcription,
                    language: fields.language,
                    translation: fields.translation
                ),
                authorizationHeader: authorization
            )
        }
        PendingAnnotationFileStorage.remove(fileName: pendingFileName, contextKey: attachmentContextKey)
        try await store.attachServerID(clientID: clientID, serverID: noteServerID)
        if serverNote == nil {
            serverNote = try? await apiClient.get(
                "instrument-job-annotations/\(noteServerID)/",
                authorizationHeader: authorization
            )
        }
        if let serverNote {
            try await store.adoptServerNote(clientID: clientID, dto: serverNote)
        }
        return noteServerID
    }

    public func contains(clientID: UUID) async -> Bool {
        await store.exists(clientID: clientID)
    }

    public func applyDeviceTranscription(clientID: UUID, transcription: String, language: String?, translation: String?) async throws {
        try await store.updateTranscriptionLocally(clientID: clientID, transcription: transcription, language: language, translation: translation)
        guard let serverID = try await store.serverID(clientID: clientID) else { return }
        try await pushTranscription(serverID: serverID, transcription: transcription, language: language, translation: translation)
    }

    public func updateTranscription(clientID: UUID, transcription: String, language: String?, translation: String?) async throws {
        try await applyDeviceTranscription(clientID: clientID, transcription: transcription, language: language, translation: translation)
    }

    public func syncLocalTranscription(clientID: UUID) async throws {
        guard let serverID = try await store.serverID(clientID: clientID) else { throw SyncDependencyError.parentNotSynced }
        guard let fields = try await store.transcriptionFields(clientID: clientID), let transcription = fields.transcription else { return }
        try await pushTranscription(serverID: serverID, transcription: transcription, language: fields.language, translation: fields.translation)
    }

    public func requestServerTranscription(clientID: UUID) async throws {
        guard let fields = try await store.transcriptionFields(clientID: clientID), fields.transcription == nil else { return }
        guard let serverID = try await store.serverID(clientID: clientID) else { return }
        try await retrigger(serverID: serverID)
    }

    public func syncServerTranscriptionRequest(clientID: UUID) async throws {
        guard try await store.serverID(clientID: clientID) != nil else { throw SyncDependencyError.parentNotSynced }
        try await requestServerTranscription(clientID: clientID)
    }

    public func retranscribe(clientID: UUID) async throws {
        guard let serverID = try await store.serverID(clientID: clientID) else { throw SyncDependencyError.parentNotSynced }
        try await retrigger(serverID: serverID)
        try await store.clearTranscription(clientID: clientID)
    }

    @discardableResult
    public func refreshTranscription(annotationServerID: Int64) async throws -> Bool {
        guard let token = deviceToken(), let noteServerID = try await store.noteServerID(forAnnotationServerID: annotationServerID) else {
            return false
        }
        let dto: InstrumentJobAnnotationDTO = try await apiClient.get(
            "instrument-job-annotations/\(noteServerID)/",
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.applyServerTranscription(dto)
        return true
    }

    public func setScratched(clientID: UUID, scratched: Bool) async throws {
        let token = try requireToken()
        guard let serverID = try await store.serverID(clientID: clientID) else { throw SyncDependencyError.parentNotSynced }
        let _: InstrumentJobAnnotationDTO = try await apiClient.send(
            "instrument-job-annotations/\(serverID)/",
            method: .patch,
            body: UpdateAnnotationScratchedRequest(scratched: scratched),
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.setScratchedLocally(clientID: clientID, scratched: scratched)
    }

    public func deleteNote(clientID: UUID) async throws {
        guard let serverID = try await store.serverID(clientID: clientID) else {
            if let pendingFileName = try await store.removeLocal(clientID: clientID) {
                PendingAnnotationFileStorage.remove(fileName: pendingFileName, contextKey: attachmentContextKey)
            }
            return
        }
        let token = try requireToken()
        try await apiClient.sendNoContent(
            "instrument-job-annotations/\(serverID)/",
            method: .delete,
            authorizationHeader: "DeviceToken \(token)"
        )
        _ = try await store.removeLocal(clientID: clientID)
    }

    public func downloadFile(clientID: UUID) async throws -> (data: Data, suggestedFilename: String?) {
        let token = try requireToken()
        let url = try await fileURL(clientID: clientID, token: token)
        return try await apiClient.downloadData(from: url, authorizationHeader: "DeviceToken \(token)")
    }

    public func downloadFile(clientID: UUID, to destination: URL) async throws -> Int64 {
        let token = try requireToken()
        let url = try await fileURL(clientID: clientID, token: token)
        return try await apiClient.downloadFile(from: url, to: destination, authorizationHeader: "DeviceToken \(token)")
    }

    public func pendingFileURL(clientID: UUID) async -> URL? {
        guard let name = try? await store.uploadFields(clientID: clientID).pendingFileName else { return nil }
        return PendingAnnotationFileStorage.url(forFileName: name, contextKey: attachmentContextKey)
    }

    private func fileURL(clientID: UUID, token: String) async throws -> URL {
        guard let serverID = try await store.serverID(clientID: clientID) else { throw SyncDependencyError.parentNotSynced }
        let dto: InstrumentJobAnnotationDTO = try await apiClient.get(
            "instrument-job-annotations/\(serverID)/",
            authorizationHeader: "DeviceToken \(token)"
        )
        guard let urlString = dto.fileUrl, let url = URL(string: urlString) else { throw InstrumentJobNoteSyncError.fileUnavailable }
        return url
    }

    private func retrigger(serverID: Int64) async throws {
        let token = try requireToken()
        try await apiClient.sendNoContent(
            "instrument-job-annotations/\(serverID)/retrigger_transcription/",
            method: .post,
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    private func pushTranscription(serverID: Int64, transcription: String, language: String?, translation: String?) async throws {
        let token = try requireToken()
        let _: InstrumentJobAnnotationDTO = try await apiClient.send(
            "instrument-job-annotations/\(serverID)/",
            method: .patch,
            body: UpdateInstrumentJobNoteTranscriptionRequest(transcription: transcription, language: language, translation: translation),
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    private func requireToken() throws -> String {
        guard let token = deviceToken() else { throw InstrumentJobNoteSyncError.noDeviceToken }
        return token
    }
}

public enum InstrumentJobNoteSyncError: Error {
    case noDeviceToken
    case noteNotCached
    case uploadFailed(String)
    case fileUnavailable
}

struct InstrumentJobNoteUploadFields: Sendable {
    let serverID: Int64?
    let jobServerID: Int64?
    let text: String
    let annotationType: String
    let role: String?
    let pendingFileName: String?
    let transcription: String?
    let language: String?
    let translation: String?
}

@ModelActor
actor InstrumentJobNoteStore {
    func replaceServerNotes(_ dtos: [InstrumentJobAnnotationDTO], jobClientID: UUID) throws {
        let existing = try modelContext.fetch(
            FetchDescriptor<CachedInstrumentJobNote>(predicate: #Predicate { $0.instrumentJobClientID == jobClientID })
        )
        var byServerID: [Int64: CachedInstrumentJobNote] = [:]
        for note in existing {
            if let serverID = note.serverID { byServerID[serverID] = note }
        }
        let fetchedIDs = Set(dtos.map(\.id))
        for note in existing {
            if let serverID = note.serverID, !fetchedIDs.contains(serverID) {
                modelContext.delete(note)
            }
        }
        for dto in dtos {
            let note = byServerID[dto.id] ?? {
                let created = CachedInstrumentJobNote(
                    serverID: dto.id,
                    instrumentJobClientID: jobClientID,
                    annotationText: dto.annotationText ?? ""
                )
                modelContext.insert(created)
                return created
            }()
            apply(dto, to: note)
        }
        try modelContext.save()
    }

    func insertLocal(
        clientID: UUID,
        jobClientID: UUID,
        text: String,
        annotationType: String,
        role: InstrumentJobNoteRole?,
        pendingFileName: String?,
        transcription: String? = nil,
        language: String? = nil,
        translation: String? = nil
    ) throws -> UUID {
        let order = (try? modelContext.fetchCount(
            FetchDescriptor<CachedInstrumentJobNote>(predicate: #Predicate { $0.instrumentJobClientID == jobClientID })
        )) ?? 0
        let note = CachedInstrumentJobNote(
            clientID: clientID,
            instrumentJobClientID: jobClientID,
            annotationText: text,
            annotationType: annotationType,
            role: role?.rawValue ?? "",
            order: order,
            transcription: transcription,
            language: language,
            translation: translation,
            transcribed: transcription != nil,
            pendingFileName: pendingFileName,
            hasFile: pendingFileName != nil
        )
        modelContext.insert(note)
        try modelContext.save()
        return clientID
    }

    func uploadFields(clientID: UUID) throws -> InstrumentJobNoteUploadFields {
        let note = try fetch(clientID)
        let jobClientID = note.instrumentJobClientID
        let job = try modelContext.fetch(FetchDescriptor<CachedInstrumentJob>(predicate: #Predicate { $0.clientID == jobClientID })).first
        return InstrumentJobNoteUploadFields(
            serverID: note.serverID,
            jobServerID: job?.serverID,
            text: note.annotationText,
            annotationType: note.annotationType,
            role: note.role.isEmpty ? nil : note.role,
            pendingFileName: note.pendingFileName,
            transcription: note.transcription,
            language: note.language,
            translation: note.translation
        )
    }

    func adoptServerNote(clientID: UUID, dto: InstrumentJobAnnotationDTO) throws {
        let note = try fetch(clientID)
        note.serverID = dto.id
        apply(dto, to: note)
        try modelContext.save()
    }

    func attachServerID(clientID: UUID, serverID: Int64) throws {
        let note = try fetch(clientID)
        note.serverID = serverID
        note.pendingFileName = nil
        try modelContext.save()
    }

    func exists(clientID: UUID) -> Bool {
        ((try? modelContext.fetchCount(
            FetchDescriptor<CachedInstrumentJobNote>(predicate: #Predicate { $0.clientID == clientID })
        )) ?? 0) > 0
    }

    func serverID(clientID: UUID) throws -> Int64? {
        try fetch(clientID).serverID
    }

    func noteServerID(forAnnotationServerID annotationServerID: Int64) throws -> Int64? {
        let link = try modelContext.fetch(
            FetchDescriptor<CachedInstrumentJobNote>(predicate: #Predicate { $0.annotationServerID == annotationServerID })
        ).first
        return link?.serverID
    }

    func hasPendingDeviceTranscription(clientID: UUID) throws -> Bool {
        try modelContext.fetchCount(
            FetchDescriptor<CachedTranscriptionJob>(predicate: #Predicate { $0.annotationClientID == clientID })
        ) > 0
    }

    func transcriptionFields(clientID: UUID) throws -> (transcription: String?, language: String?, translation: String?)? {
        guard let note = try modelContext.fetch(
            FetchDescriptor<CachedInstrumentJobNote>(predicate: #Predicate { $0.clientID == clientID })
        ).first else { return nil }
        return (note.transcription, note.language, note.translation)
    }

    func updateTranscriptionLocally(clientID: UUID, transcription: String, language: String?, translation: String?) throws {
        let note = try fetch(clientID)
        note.transcription = transcription
        note.transcribed = true
        note.language = language ?? note.language
        note.translation = translation ?? note.translation
        try modelContext.save()
    }

    func clearTranscription(clientID: UUID) throws {
        let note = try fetch(clientID)
        note.transcription = nil
        note.translation = nil
        note.language = nil
        note.transcribed = false
        try modelContext.save()
    }

    func applyServerTranscription(_ dto: InstrumentJobAnnotationDTO) throws {
        let serverID = dto.id
        guard let note = try modelContext.fetch(
            FetchDescriptor<CachedInstrumentJobNote>(predicate: #Predicate { $0.serverID == serverID })
        ).first else { return }
        note.transcription = dto.transcription
        note.language = dto.language
        note.translation = dto.translation
        note.transcribed = dto.transcribed ?? (dto.transcription != nil)
        try modelContext.save()
    }

    func setScratchedLocally(clientID: UUID, scratched: Bool) throws {
        try fetch(clientID).scratched = scratched
        try modelContext.save()
    }

    func removeLocal(clientID: UUID) throws -> String? {
        let note = try fetch(clientID)
        let pendingFileName = note.pendingFileName
        modelContext.delete(note)
        try modelContext.save()
        return pendingFileName
    }

    private func apply(_ dto: InstrumentJobAnnotationDTO, to note: CachedInstrumentJobNote) {
        note.annotationText = dto.annotationText ?? ""
        note.annotationType = dto.annotationType ?? "text"
        note.role = dto.role
        note.order = dto.order
        note.annotationServerID = dto.annotation
        note.authorUsername = dto.annotationUser
        note.transcription = dto.transcription
        note.language = dto.language
        note.translation = dto.translation
        note.transcribed = dto.transcribed ?? (dto.transcription != nil)
        note.scratched = dto.scratched ?? false
        note.hasFile = dto.fileUrl != nil
        note.canEdit = dto.canEdit ?? false
        note.canDelete = dto.canDelete ?? false
        if let createdAt = dto.createdAt {
            note.createdAt = createdAt
        }
    }

    private func fetch(_ clientID: UUID) throws -> CachedInstrumentJobNote {
        guard let note = try modelContext.fetch(
            FetchDescriptor<CachedInstrumentJobNote>(predicate: #Predicate { $0.clientID == clientID })
        ).first else { throw InstrumentJobNoteSyncError.noteNotCached }
        return note
    }
}
