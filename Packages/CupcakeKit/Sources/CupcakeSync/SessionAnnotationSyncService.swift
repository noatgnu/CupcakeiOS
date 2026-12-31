import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData

public actor SessionAnnotationSyncService {
    let apiClient: APIClient
    let deviceToken: @Sendable () -> String?
    let store: SessionAnnotationStore
    private let attachmentContextKey: String?

    public init(
        modelContainer: ModelContainer,
        apiClient: APIClient,
        deviceToken: @escaping @Sendable () -> String?,
        attachmentContextKey: String? = nil
    ) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
        self.store = SessionAnnotationStore(modelContainer: modelContainer)
        self.attachmentContextKey = attachmentContextKey
    }

    public func refetchAll() async throws {
        guard let token = deviceToken() else { return }
        try await apiClient.fetchAllPages(path: "session-annotations/", authorizationHeader: "DeviceToken \(token)") { (dtos: [SessionAnnotationDTO]) in
            try await store.upsert(dtos)
        }
        for annotationServerID in try await store.annotationServerIDsWithServerTables() {
            try? await refreshMetadataTable(annotationServerID: annotationServerID)
        }
    }

    @discardableResult
    public func createAudioAnnotation(
        sessionClientID: UUID,
        recordedFileURL: URL,
        transcription: String?,
        language: String?,
        translation: String?
    ) async throws -> UUID {
        try await createFileAnnotation(
            sessionClientID: sessionClientID,
            fileURL: recordedFileURL,
            fileExtension: "m4a",
            annotationType: "audio",
            transcription: transcription,
            language: language,
            translation: translation
        )
    }

    @discardableResult
    public func createImageAnnotation(sessionClientID: UUID, imageData: Data) async throws -> UUID {
        let clientID = UUID()
        let fileName = try PendingAnnotationFileStorage.persist(imageData, clientID: clientID, fileExtension: "jpg", contextKey: attachmentContextKey)
        return try await store.insertLocalFileOnly(
            clientID: clientID,
            sessionClientID: sessionClientID,
            annotationType: "image",
            pendingFileName: fileName
        )
    }

    @discardableResult
    public func createVideoAnnotation(
        sessionClientID: UUID,
        videoData: Data,
        fileExtension: String,
        transcription: String? = nil,
        language: String? = nil,
        translation: String? = nil
    ) async throws -> UUID {
        let clientID = UUID()
        let fileName = try PendingAnnotationFileStorage.persist(videoData, clientID: clientID, fileExtension: fileExtension, contextKey: attachmentContextKey)
        return try await store.insertLocalFileOnly(
            clientID: clientID,
            sessionClientID: sessionClientID,
            annotationType: "video",
            transcription: transcription,
            language: language,
            translation: translation,
            pendingFileName: fileName
        )
    }

    @discardableResult
    public func createSketchAnnotation(sessionClientID: UUID, sketchData: Data) async throws -> UUID {
        let clientID = UUID()
        let fileName = try PendingAnnotationFileStorage.persist(sketchData, clientID: clientID, fileExtension: "json", contextKey: attachmentContextKey)
        return try await store.insertLocalFileOnly(
            clientID: clientID,
            sessionClientID: sessionClientID,
            annotationType: "sketch",
            pendingFileName: fileName
        )
    }

    @discardableResult
    public func createFileAnnotation(
        sessionClientID: UUID,
        fileURL: URL,
        fileExtension: String,
        annotationType: String,
        transcription: String? = nil,
        language: String? = nil,
        translation: String? = nil
    ) async throws -> UUID {
        let clientID = UUID()
        let fileName = try PendingAnnotationFileStorage.persist(fileURL, clientID: clientID, fileExtension: fileExtension, contextKey: attachmentContextKey)
        return try await store.insertLocalFileOnly(
            clientID: clientID,
            sessionClientID: sessionClientID,
            annotationType: annotationType,
            transcription: transcription,
            language: language,
            translation: translation,
            pendingFileName: fileName
        )
    }

    @discardableResult
    public func syncLocallyCreatedAudioAnnotation(clientID: UUID) async throws -> Int64 {
        try await syncLocallyCreatedFileAnnotation(clientID: clientID)
    }

    @discardableResult
    public func syncLocallyCreatedImageAnnotation(clientID: UUID) async throws -> Int64 {
        try await syncLocallyCreatedFileAnnotation(clientID: clientID)
    }

    @discardableResult
    public func syncLocallyCreatedVideoAnnotation(clientID: UUID) async throws -> Int64 {
        try await syncLocallyCreatedFileAnnotation(clientID: clientID)
    }

    @discardableResult
    public func syncLocallyCreatedSketchAnnotation(clientID: UUID) async throws -> Int64 {
        try await syncLocallyCreatedFileAnnotation(clientID: clientID)
    }

    @discardableResult
    public func syncLocallyCreatedFileAnnotation(clientID: UUID) async throws -> Int64 {
        guard let token = deviceToken() else {
            throw SessionAnnotationSyncError.noDeviceToken
        }
        let fields = try await store.fileAnnotationFields(clientID: clientID)
        guard let sessionServerID = fields.sessionServerID else {
            throw SyncDependencyError.parentNotSynced
        }
        let authorization = "DeviceToken \(token)"
        let fileURL = PendingAnnotationFileStorage.url(forFileName: fields.pendingFileName, contextKey: attachmentContextKey)
        let fileData = try Data(contentsOf: fileURL)
        let checksum = SHA256Checksum.hexDigest(of: fileData)
        let mimeType = AnnotationMimeType.mimeType(annotationType: fields.annotationType, fileExtension: fileURL.pathExtension)

        var form = MultipartFormBuilder()
        form.addField(name: "session_id", value: String(sessionServerID))
        form.addField(name: "annotation_type", value: fields.annotationType)
        let awaitingDevice = try await store.hasPendingDeviceTranscription(clientID: clientID)
        form.addField(name: "auto_transcribe", value: fields.transcription == nil && !awaitingDevice && ["audio", "video"].contains(fields.annotationType) ? "true" : "false")
        form.addField(name: "sha256", value: checksum)
        form.addField(name: "filename", value: fileURL.lastPathComponent)
        form.addFile(name: "file", filename: fileURL.lastPathComponent, mimeType: mimeType, data: fileData)

        let response: AnnotationChunkedUploadResponse = try await apiClient.sendMultipart(
            "upload/session-annotation-chunks/",
            body: form,
            authorizationHeader: authorization
        )
        if let warning = response.warning {
            throw SessionAnnotationSyncError.uploadFailed(warning)
        }
        guard let sessionAnnotationID = response.sessionAnnotationId else {
            throw SessionAnnotationSyncError.uploadFailed(response.message ?? "Upload did not return a session annotation id")
        }

        if fields.transcription != nil || fields.translation != nil {
            let _: SessionAnnotationDTO = try await apiClient.send(
                "session-annotations/\(sessionAnnotationID)/",
                method: .patch,
                body: UpdateSessionAnnotationTranscriptionRequest(transcription: fields.transcription, language: fields.language, translation: fields.translation),
                authorizationHeader: authorization
            )
        }

        PendingAnnotationFileStorage.remove(fileName: fields.pendingFileName, contextKey: attachmentContextKey)
        try await store.attachFileServerID(clientID: clientID, serverID: sessionAnnotationID)
        return sessionAnnotationID
    }

    public func fetchDetail(clientID: UUID) async throws -> SessionAnnotationDTO {
        guard let token = deviceToken() else {
            throw SessionAnnotationSyncError.noDeviceToken
        }
        guard let serverID = try await store.serverID(clientID: clientID) else {
            throw SyncDependencyError.parentNotSynced
        }
        return try await apiClient.get("session-annotations/\(serverID)/", authorizationHeader: "DeviceToken \(token)")
    }

    @discardableResult
    public func annotationID(serverID: Int64) async throws -> Int64? {
        guard let token = deviceToken() else { return nil }
        let dto: SessionAnnotationDTO = try await apiClient.get("session-annotations/\(serverID)/", authorizationHeader: "DeviceToken \(token)")
        return dto.annotation
    }

    public func refreshTranscription(serverID: Int64) async throws -> Bool {
        guard let token = deviceToken(), try await store.hasLocalRecord(serverID: serverID) else { return false }
        let dto: SessionAnnotationDTO = try await apiClient.get("session-annotations/\(serverID)/", authorizationHeader: "DeviceToken \(token)")
        try await store.updateTranscriptionLocally(serverID: serverID, transcription: dto.transcription, language: dto.language, translation: dto.translation)
        return true
    }

    public func updateTranscription(serverID: Int64, transcription: String?, language: String?, translation: String?) async throws {
        guard let token = deviceToken() else {
            throw SessionAnnotationSyncError.noDeviceToken
        }
        let _: SessionAnnotationDTO = try await apiClient.send(
            "session-annotations/\(serverID)/",
            method: .patch,
            body: UpdateSessionAnnotationTranscriptionRequest(transcription: transcription, language: language, translation: translation),
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.updateTranscriptionLocally(serverID: serverID, transcription: transcription, language: language, translation: translation)
    }

    public func contains(clientID: UUID) async -> Bool {
        (try? await store.transcriptionFields(clientID: clientID)) != nil
    }

    public func applyDeviceTranscription(clientID: UUID, transcription: String, language: String?, translation: String?) async throws {
        try await store.updateTranscriptionLocally(clientID: clientID, transcription: transcription, language: language, translation: translation)
        guard let serverID = try await store.serverID(clientID: clientID) else { return }
        guard let token = deviceToken() else { throw SessionAnnotationSyncError.noDeviceToken }
        try await pushTranscription(serverID: serverID, fields: (transcription, language, translation), token: token)
    }

    public func syncLocalTranscription(clientID: UUID) async throws {
        guard let serverID = try await store.serverID(clientID: clientID) else { throw SyncDependencyError.parentNotSynced }
        guard let fields = try await store.transcriptionFields(clientID: clientID), fields.transcription != nil else { return }
        guard let token = deviceToken() else { throw SessionAnnotationSyncError.noDeviceToken }
        try await pushTranscription(serverID: serverID, fields: fields, token: token)
    }

    public func requestServerTranscription(clientID: UUID) async throws {
        guard let fields = try await store.transcriptionFields(clientID: clientID), fields.transcription == nil else { return }
        guard let serverID = try await store.serverID(clientID: clientID) else { return }
        guard let token = deviceToken() else { throw SessionAnnotationSyncError.noDeviceToken }
        try await apiClient.sendNoContent(
            "session-annotations/\(serverID)/retrigger_transcription/",
            method: .post,
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    public func syncServerTranscriptionRequest(clientID: UUID) async throws {
        guard try await store.serverID(clientID: clientID) != nil else { throw SyncDependencyError.parentNotSynced }
        try await requestServerTranscription(clientID: clientID)
    }

    private func pushTranscription(
        serverID: Int64,
        fields: (transcription: String?, language: String?, translation: String?),
        token: String
    ) async throws {
        let _: SessionAnnotationDTO = try await apiClient.send(
            "session-annotations/\(serverID)/",
            method: .patch,
            body: UpdateSessionAnnotationTranscriptionRequest(transcription: fields.transcription, language: fields.language, translation: fields.translation),
            authorizationHeader: "DeviceToken \(token)"
        )
    }

    public func downloadFile(clientID: UUID) async throws -> (data: Data, suggestedFilename: String?) {
        guard let token = deviceToken() else {
            throw SessionAnnotationSyncError.noDeviceToken
        }
        let dto = try await fetchDetail(clientID: clientID)
        guard let urlString = dto.fileUrl, let url = URL(string: urlString) else {
            throw SessionAnnotationSyncError.fileUnavailable
        }
        return try await apiClient.downloadData(from: url, authorizationHeader: "DeviceToken \(token)")
    }

    public func downloadFile(clientID: UUID, to destination: URL) async throws -> Int64 {
        guard let token = deviceToken() else {
            throw SessionAnnotationSyncError.noDeviceToken
        }
        let dto = try await fetchDetail(clientID: clientID)
        guard let urlString = dto.fileUrl, let url = URL(string: urlString) else {
            throw SessionAnnotationSyncError.fileUnavailable
        }
        return try await apiClient.downloadFile(from: url, to: destination, authorizationHeader: "DeviceToken \(token)")
    }

    public func setScratched(clientID: UUID, scratched: Bool) async throws {
        guard let token = deviceToken() else {
            throw SessionAnnotationSyncError.noDeviceToken
        }
        guard let serverID = try await store.serverID(clientID: clientID) else {
            throw SyncDependencyError.parentNotSynced
        }
        let _: SessionAnnotationDTO = try await apiClient.send(
            "session-annotations/\(serverID)/",
            method: .patch,
            body: UpdateAnnotationScratchedRequest(scratched: scratched),
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.setScratchedLocally(clientID: clientID, scratched: scratched)
    }

    public func deleteAnnotation(clientID: UUID) async throws {
        guard let token = deviceToken() else {
            throw SessionAnnotationSyncError.noDeviceToken
        }
        guard let serverID = try await store.serverID(clientID: clientID) else {
            throw SyncDependencyError.parentNotSynced
        }
        try await apiClient.sendNoContent(
            "session-annotations/\(serverID)/",
            method: .delete,
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.removeLocal(clientID: clientID)
    }
}

public enum SessionAnnotationSyncError: Error {
    case noDeviceToken
    case uploadFailed(String)
    case annotationNotCached
    case fileUnavailable
}

@ModelActor
actor SessionAnnotationStore {
    func upsert(_ dtos: [SessionAnnotationDTO]) throws {
        for dto in dtos {
            guard let sessionClientID = sessionClientID(forServerID: dto.session) else { continue }
            modelContext.setRecordAuthor(.sessionAnnotation, serverID: dto.id, authorServerID: dto.annotationOwner, authorUsername: dto.annotationOwnerUsername)

            let annotationID = dto.id
            let existing = try? modelContext.fetch(
                FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.serverID == annotationID })
            )
            let annotation = existing?.first ?? {
                let created = CachedSessionAnnotation(
                    serverID: dto.id,
                    sessionClientID: sessionClientID,
                    annotationText: dto.annotationText,
                    annotationType: dto.annotationType,
                    order: dto.order,
                    createdAt: dto.createdAt
                )
                modelContext.insert(created)
                return created
            }()
            annotation.sessionClientID = sessionClientID
            annotation.annotationText = dto.annotationText
            annotation.annotationType = dto.annotationType
            annotation.order = dto.order
            annotation.scratched = dto.scratched
            annotation.transcription = dto.transcription
            annotation.language = dto.language
            annotation.translation = dto.translation
            annotation.createdAt = dto.createdAt
            if let tableServerID = dto.metadataTableId {
                linkMetadataTable(annotationClientID: annotation.clientID, tableServerID: tableServerID, tableName: dto.metadataTableName)
            }
        }
        try modelContext.save()
    }

    private func sessionClientID(forServerID sessionServerID: Int64) -> UUID? {
        let match = try? modelContext.fetch(
            FetchDescriptor<CachedSession>(predicate: #Predicate { $0.serverID == sessionServerID })
        )
        return match?.first?.clientID
    }

    func insertLocalFileOnly(
        clientID: UUID,
        sessionClientID: UUID,
        annotationType: String,
        transcription: String? = nil,
        language: String? = nil,
        translation: String? = nil,
        pendingFileName: String
    ) throws -> UUID {
        let cached = CachedSessionAnnotation(
            clientID: clientID,
            sessionClientID: sessionClientID,
            annotationText: transcription ?? "",
            annotationType: annotationType,
            order: 0,
            transcription: transcription,
            language: language,
            translation: translation,
            pendingFileName: pendingFileName
        )
        modelContext.insert(cached)
        try modelContext.save()
        return cached.clientID
    }

    func fileAnnotationFields(clientID: UUID) throws -> (
        sessionServerID: Int64?, annotationType: String, transcription: String?, language: String?, translation: String?, pendingFileName: String
    ) {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first, let pendingFileName = annotation.pendingFileName else {
            throw SessionAnnotationSyncError.annotationNotCached
        }
        let sessionClientID = annotation.sessionClientID
        let sessionMatch = try modelContext.fetch(
            FetchDescriptor<CachedSession>(predicate: #Predicate { $0.clientID == sessionClientID })
        ).first
        return (sessionMatch?.serverID, annotation.annotationType, annotation.transcription, annotation.language, annotation.translation, pendingFileName)
    }

    func attachFileServerID(clientID: UUID, serverID: Int64) throws {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else {
            throw SessionAnnotationSyncError.annotationNotCached
        }
        annotation.serverID = serverID
        annotation.pendingFileName = nil
        try modelContext.save()
    }

    func serverID(clientID: UUID) throws -> Int64? {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else {
            throw SessionAnnotationSyncError.annotationNotCached
        }
        return annotation.serverID
    }

    func hasPendingDeviceTranscription(clientID: UUID) throws -> Bool {
        try modelContext.fetchCount(
            FetchDescriptor<CachedTranscriptionJob>(predicate: #Predicate { $0.annotationClientID == clientID })
        ) > 0
    }

    func transcriptionFields(clientID: UUID) throws -> (transcription: String?, language: String?, translation: String?)? {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else { return nil }
        return (annotation.transcription, annotation.language, annotation.translation)
    }

    func updateTranscriptionLocally(clientID: UUID, transcription: String, language: String?, translation: String?) throws {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else {
            throw SessionAnnotationSyncError.annotationNotCached
        }
        annotation.transcription = transcription
        annotation.language = language ?? annotation.language
        annotation.translation = translation ?? annotation.translation
        try modelContext.save()
    }

    func hasLocalRecord(serverID: Int64) throws -> Bool {
        try modelContext.fetch(FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.serverID == serverID })).first != nil
    }

    func updateTranscriptionLocally(serverID: Int64, transcription: String?, language: String?, translation: String?) throws {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.serverID == serverID })
        ).first else {
            throw SessionAnnotationSyncError.annotationNotCached
        }
        annotation.transcription = transcription
        annotation.language = language
        annotation.translation = translation
        try modelContext.save()
    }

    func setScratchedLocally(clientID: UUID, scratched: Bool) throws {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else {
            throw SessionAnnotationSyncError.annotationNotCached
        }
        annotation.scratched = scratched
        try modelContext.save()
    }

    func removeLocal(clientID: UUID) throws {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedSessionAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else {
            throw SessionAnnotationSyncError.annotationNotCached
        }
        modelContext.delete(annotation)
        try modelContext.save()
    }
}
