import CupcakeModels
import CupcakeNetworking
import Foundation
import SwiftData

public actor StepAnnotationSyncService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?
    private let store: StepAnnotationStore
    private let attachmentContextKey: String?

    public init(
        modelContainer: ModelContainer,
        apiClient: APIClient,
        deviceToken: @escaping @Sendable () -> String?,
        attachmentContextKey: String? = nil
    ) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
        self.store = StepAnnotationStore(modelContainer: modelContainer)
        self.attachmentContextKey = attachmentContextKey
    }

    public func refetchAll() async throws {
        guard let token = deviceToken() else { return }
        try await apiClient.fetchAllPages(path: "step-annotations/", authorizationHeader: "DeviceToken \(token)") { (dtos: [StepAnnotationDTO]) in
            try await store.upsert(dtos)
        }
    }

    @discardableResult
    public func linkBookingAnnotations(sessionClientID: UUID) async throws -> [InstrumentUsageDTO] {
        guard let token = deviceToken() else { return [] }
        let authorization = "DeviceToken \(token)"
        var usages: [InstrumentUsageDTO] = []
        for annotationServerID in try await store.unlinkedBookingServerIDs(sessionClientID: sessionClientID) {
            do {
                let page: PaginatedResponse<InstrumentUsageStepAnnotationDTO> = try await apiClient.get(
                    "instrument-usage-step-annotations/",
                    query: [URLQueryItem(name: "step_annotation", value: String(annotationServerID))],
                    authorizationHeader: authorization
                )
                guard let link = page.results.first else { continue }
                let usage: InstrumentUsageDTO = try await apiClient.get(
                    "instrument-usage/\(link.instrumentUsage)/",
                    authorizationHeader: authorization
                )
                try await store.linkInstrumentUsage(annotationServerID: annotationServerID, usageServerID: usage.id)
                usages.append(usage)
            } catch APIError.transport {
                break
            } catch {
                continue
            }
        }
        return usages
    }

    @discardableResult
    public func createTextAnnotation(sessionClientID: UUID, stepClientID: UUID, text: String) async throws -> UUID {
        try await store.insertLocalOnly(sessionClientID: sessionClientID, stepClientID: stepClientID, text: text, annotationType: "text")
    }

    @discardableResult
    public func createCalculatorAnnotation(sessionClientID: UUID, stepClientID: UUID, historyJSON: String) async throws -> UUID {
        try await store.insertLocalOnly(sessionClientID: sessionClientID, stepClientID: stepClientID, text: historyJSON, annotationType: "calculator")
    }

    @discardableResult
    public func createMolarityCalculatorAnnotation(sessionClientID: UUID, stepClientID: UUID, historyJSON: String) async throws -> UUID {
        try await store.insertLocalOnly(sessionClientID: sessionClientID, stepClientID: stepClientID, text: historyJSON, annotationType: "mcalculator")
    }

    @discardableResult
    public func syncLocallyCreatedTextAnnotation(clientID: UUID) async throws -> Int64 {
        guard let token = deviceToken() else {
            throw StepAnnotationSyncError.noDeviceToken
        }
        let fields = try await store.annotationFields(clientID: clientID)
        guard let sessionServerID = fields.sessionServerID, let stepServerID = fields.stepServerID else {
            throw SyncDependencyError.parentNotSynced
        }
        let dto: StepAnnotationDTO = try await apiClient.send(
            "step-annotations/",
            method: .post,
            body: CreateStepAnnotationRequest(
                session: sessionServerID,
                step: stepServerID,
                annotationData: AnnotationDataRequest(annotationType: fields.annotationType, annotation: fields.text)
            ),
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.attachServerID(clientID: clientID, dto: dto)
        return dto.id
    }

    @discardableResult
    public func syncLocallyCreatedCalculatorAnnotation(clientID: UUID) async throws -> Int64 {
        try await syncLocallyCreatedTextAnnotation(clientID: clientID)
    }

    @discardableResult
    public func syncLocallyCreatedMolarityCalculatorAnnotation(clientID: UUID) async throws -> Int64 {
        try await syncLocallyCreatedTextAnnotation(clientID: clientID)
    }

    @discardableResult
    public func createBookingAnnotation(
        sessionServerID: Int64,
        sessionClientID: UUID,
        stepServerID: Int64,
        stepClientID: UUID,
        instrumentServerID: Int64,
        instrumentName: String,
        timeStarted: String,
        timeEnded: String?,
        usageDescription: String
    ) async throws -> UUID {
        guard let token = deviceToken() else {
            throw StepAnnotationSyncError.noDeviceToken
        }
        let authorization = "DeviceToken \(token)"

        let usage: InstrumentUsageDTO = try await apiClient.send(
            "instrument-usage/",
            method: .post,
            body: CreateInstrumentUsageRequest(
                instrument: instrumentServerID,
                timeStarted: timeStarted,
                timeEnded: timeEnded,
                description: usageDescription,
                maintenance: false
            ),
            authorizationHeader: authorization
        )

        let annotationText = "Instrument booking: \(instrumentName)"
        let annotation: StepAnnotationDTO = try await apiClient.send(
            "step-annotations/",
            method: .post,
            body: CreateStepAnnotationRequest(
                session: sessionServerID,
                step: stepServerID,
                annotationData: AnnotationDataRequest(annotationType: "booking", annotation: annotationText)
            ),
            authorizationHeader: authorization
        )

        _ = try await apiClient.send(
            "instrument-usage-step-annotations/",
            method: .post,
            body: CreateInstrumentUsageStepAnnotationRequest(stepAnnotation: annotation.id, instrumentUsage: usage.id),
            authorizationHeader: authorization
        ) as InstrumentUsageStepAnnotationDTO

        return try await store.insertSynced(
            sessionClientID: sessionClientID,
            stepClientID: stepClientID,
            dto: annotation,
            instrumentUsageServerID: usage.id
        )
    }

    @discardableResult
    public func createAudioAnnotation(
        sessionClientID: UUID,
        stepClientID: UUID,
        recordedFileURL: URL,
        transcription: String?,
        language: String?,
        translation: String?
    ) async throws -> UUID {
        try await createFileAnnotation(
            sessionClientID: sessionClientID,
            stepClientID: stepClientID,
            fileURL: recordedFileURL,
            fileExtension: "m4a",
            annotationType: "audio",
            transcription: transcription,
            language: language,
            translation: translation
        )
    }

    @discardableResult
    public func createImageAnnotation(sessionClientID: UUID, stepClientID: UUID, imageData: Data) async throws -> UUID {
        let clientID = UUID()
        let fileName = try PendingAnnotationFileStorage.persist(imageData, clientID: clientID, fileExtension: "jpg", contextKey: attachmentContextKey)
        return try await store.insertLocalFileOnly(
            clientID: clientID,
            sessionClientID: sessionClientID,
            stepClientID: stepClientID,
            annotationType: "image",
            pendingFileName: fileName
        )
    }

    @discardableResult
    public func createVideoAnnotation(
        sessionClientID: UUID,
        stepClientID: UUID,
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
            stepClientID: stepClientID,
            annotationType: "video",
            transcription: transcription,
            language: language,
            translation: translation,
            pendingFileName: fileName
        )
    }

    @discardableResult
    public func createSketchAnnotation(sessionClientID: UUID, stepClientID: UUID, sketchData: Data) async throws -> UUID {
        let clientID = UUID()
        let fileName = try PendingAnnotationFileStorage.persist(sketchData, clientID: clientID, fileExtension: "json", contextKey: attachmentContextKey)
        return try await store.insertLocalFileOnly(
            clientID: clientID,
            sessionClientID: sessionClientID,
            stepClientID: stepClientID,
            annotationType: "sketch",
            pendingFileName: fileName
        )
    }

    @discardableResult
    public func createFileAnnotation(
        sessionClientID: UUID,
        stepClientID: UUID,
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
            stepClientID: stepClientID,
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
            throw StepAnnotationSyncError.noDeviceToken
        }
        let fields = try await store.fileAnnotationFields(clientID: clientID)
        guard let sessionServerID = fields.sessionServerID, let stepServerID = fields.stepServerID else {
            throw SyncDependencyError.parentNotSynced
        }
        let authorization = "DeviceToken \(token)"
        let fileURL = PendingAnnotationFileStorage.url(forFileName: fields.pendingFileName, contextKey: attachmentContextKey)
        let fileData = try Data(contentsOf: fileURL)
        let checksum = SHA256Checksum.hexDigest(of: fileData)
        let mimeType = AnnotationMimeType.mimeType(annotationType: fields.annotationType, fileExtension: fileURL.pathExtension)

        var form = MultipartFormBuilder()
        form.addField(name: "session_id", value: String(sessionServerID))
        form.addField(name: "step_id", value: String(stepServerID))
        form.addField(name: "annotation_type", value: fields.annotationType)
        let awaitingDevice = try await store.hasPendingDeviceTranscription(clientID: clientID)
        form.addField(name: "auto_transcribe", value: fields.transcription == nil && !awaitingDevice && ["audio", "video"].contains(fields.annotationType) ? "true" : "false")
        form.addField(name: "sha256", value: checksum)
        form.addField(name: "filename", value: fileURL.lastPathComponent)
        form.addFile(name: "file", filename: fileURL.lastPathComponent, mimeType: mimeType, data: fileData)

        let response: AnnotationChunkedUploadResponse = try await apiClient.sendMultipart(
            "upload/step-annotation-chunks/",
            body: form,
            authorizationHeader: authorization
        )
        if let warning = response.warning {
            throw StepAnnotationSyncError.uploadFailed(warning)
        }
        guard let stepAnnotationID = response.stepAnnotationId else {
            throw StepAnnotationSyncError.uploadFailed(response.message ?? "Upload did not return a step annotation id")
        }

        if fields.transcription != nil || fields.translation != nil {
            let _: StepAnnotationDTO = try await apiClient.send(
                "step-annotations/\(stepAnnotationID)/",
                method: .patch,
                body: UpdateStepAnnotationTranscriptionRequest(transcription: fields.transcription, language: fields.language, translation: fields.translation),
                authorizationHeader: authorization
            )
        }

        PendingAnnotationFileStorage.remove(fileName: fields.pendingFileName, contextKey: attachmentContextKey)
        try await store.attachFileServerID(clientID: clientID, serverID: stepAnnotationID)
        if fields.transcription == nil, let current = try await store.transcriptionFields(clientID: clientID), current.transcription != nil {
            try? await pushTranscription(serverID: stepAnnotationID, fields: current, authorization: authorization)
        }
        return stepAnnotationID
    }

    public func applyDeviceTranscription(clientID: UUID, transcription: String, language: String?, translation: String?) async throws {
        try await store.updateTranscriptionLocally(clientID: clientID, transcription: transcription, language: language, translation: translation)
        guard let serverID = try await store.serverID(clientID: clientID) else { return }
        guard let token = deviceToken() else { throw StepAnnotationSyncError.noDeviceToken }
        try await pushTranscription(
            serverID: serverID,
            fields: (transcription, language, translation),
            authorization: "DeviceToken \(token)"
        )
    }

    public func syncLocalTranscription(clientID: UUID) async throws {
        guard let serverID = try await store.serverID(clientID: clientID) else { throw SyncDependencyError.parentNotSynced }
        guard let fields = try await store.transcriptionFields(clientID: clientID), fields.transcription != nil else { return }
        guard let token = deviceToken() else { throw StepAnnotationSyncError.noDeviceToken }
        try await pushTranscription(serverID: serverID, fields: fields, authorization: "DeviceToken \(token)")
    }

    public func requestServerTranscription(clientID: UUID) async throws {
        guard let fields = try await store.transcriptionFields(clientID: clientID), fields.transcription == nil else { return }
        guard let serverID = try await store.serverID(clientID: clientID) else { return }
        guard let token = deviceToken() else { throw StepAnnotationSyncError.noDeviceToken }
        try await apiClient.sendNoContent(
            "step-annotations/\(serverID)/retrigger_transcription/",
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
        authorization: String
    ) async throws {
        let _: StepAnnotationDTO = try await apiClient.send(
            "step-annotations/\(serverID)/",
            method: .patch,
            body: UpdateStepAnnotationTranscriptionRequest(transcription: fields.transcription, language: fields.language, translation: fields.translation),
            authorizationHeader: authorization
        )
    }

    public func fetchDetail(clientID: UUID) async throws -> StepAnnotationDTO {
        guard let token = deviceToken() else {
            throw StepAnnotationSyncError.noDeviceToken
        }
        guard let serverID = try await store.serverID(clientID: clientID) else {
            throw SyncDependencyError.parentNotSynced
        }
        return try await apiClient.get("step-annotations/\(serverID)/", authorizationHeader: "DeviceToken \(token)")
    }

    @discardableResult
    public func annotationID(serverID: Int64) async throws -> Int64? {
        guard let token = deviceToken() else { return nil }
        let dto: StepAnnotationDTO = try await apiClient.get("step-annotations/\(serverID)/", authorizationHeader: "DeviceToken \(token)")
        return dto.annotation
    }

    public func refreshTranscription(serverID: Int64) async throws -> Bool {
        guard let token = deviceToken(), try await store.hasLocalRecord(serverID: serverID) else { return false }
        let dto: StepAnnotationDTO = try await apiClient.get("step-annotations/\(serverID)/", authorizationHeader: "DeviceToken \(token)")
        try await store.updateTranscriptionLocally(serverID: serverID, transcription: dto.transcription, language: dto.language, translation: dto.translation)
        return true
    }

    public func updateTranscription(serverID: Int64, transcription: String?, language: String?, translation: String?) async throws {
        guard let token = deviceToken() else {
            throw StepAnnotationSyncError.noDeviceToken
        }
        let _: StepAnnotationDTO = try await apiClient.send(
            "step-annotations/\(serverID)/",
            method: .patch,
            body: UpdateStepAnnotationTranscriptionRequest(transcription: transcription, language: language, translation: translation),
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.updateTranscriptionLocally(serverID: serverID, transcription: transcription, language: language, translation: translation)
    }

    public func downloadFile(clientID: UUID) async throws -> (data: Data, suggestedFilename: String?) {
        guard let token = deviceToken() else {
            throw StepAnnotationSyncError.noDeviceToken
        }
        let dto = try await fetchDetail(clientID: clientID)
        guard let urlString = dto.fileUrl, let url = URL(string: urlString) else {
            throw StepAnnotationSyncError.fileUnavailable
        }
        return try await apiClient.downloadData(from: url, authorizationHeader: "DeviceToken \(token)")
    }

    public func downloadFile(clientID: UUID, to destination: URL) async throws -> Int64 {
        guard let token = deviceToken() else {
            throw StepAnnotationSyncError.noDeviceToken
        }
        let dto = try await fetchDetail(clientID: clientID)
        guard let urlString = dto.fileUrl, let url = URL(string: urlString) else {
            throw StepAnnotationSyncError.fileUnavailable
        }
        return try await apiClient.downloadFile(from: url, to: destination, authorizationHeader: "DeviceToken \(token)")
    }

    public func setScratched(clientID: UUID, scratched: Bool) async throws {
        guard let token = deviceToken() else {
            throw StepAnnotationSyncError.noDeviceToken
        }
        guard let serverID = try await store.serverID(clientID: clientID) else {
            throw SyncDependencyError.parentNotSynced
        }
        let _: StepAnnotationDTO = try await apiClient.send(
            "step-annotations/\(serverID)/",
            method: .patch,
            body: UpdateAnnotationScratchedRequest(scratched: scratched),
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.setScratchedLocally(clientID: clientID, scratched: scratched)
    }

    public func deleteAnnotation(clientID: UUID) async throws {
        guard let token = deviceToken() else {
            throw StepAnnotationSyncError.noDeviceToken
        }
        guard let serverID = try await store.serverID(clientID: clientID) else {
            throw SyncDependencyError.parentNotSynced
        }
        try await apiClient.sendNoContent(
            "step-annotations/\(serverID)/",
            method: .delete,
            authorizationHeader: "DeviceToken \(token)"
        )
        try await store.removeLocal(clientID: clientID)
    }
}

public enum StepAnnotationSyncError: Error {
    case noDeviceToken
    case annotationNotCached
    case uploadFailed(String)
    case fileUnavailable
}

@ModelActor
actor StepAnnotationStore {
    func upsert(_ dtos: [StepAnnotationDTO]) throws {
        for dto in dtos {
            guard let sessionClientID = sessionClientID(forServerID: dto.session),
                  let stepClientID = stepClientID(forServerID: dto.step) else { continue }
            modelContext.setRecordAuthor(.stepAnnotation, serverID: dto.id, authorServerID: dto.annotationOwner, authorUsername: dto.annotationOwnerUsername)

            let annotationID = dto.id
            let existing = try? modelContext.fetch(
                FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.serverID == annotationID })
            )
            let annotation = existing?.first ?? {
                let created = CachedStepAnnotation(
                    serverID: dto.id,
                    sessionClientID: sessionClientID,
                    stepClientID: stepClientID,
                    annotationText: dto.annotationText,
                    annotationType: dto.annotationType,
                    order: dto.order,
                    createdAt: dto.createdAt
                )
                modelContext.insert(created)
                return created
            }()
            annotation.sessionClientID = sessionClientID
            annotation.stepClientID = stepClientID
            annotation.annotationText = dto.annotationText
            annotation.annotationType = dto.annotationType
            annotation.order = dto.order
            annotation.scratched = dto.scratched
            annotation.transcription = dto.transcription ?? annotation.transcription
            annotation.language = dto.language ?? annotation.language
            annotation.translation = dto.translation ?? annotation.translation
            annotation.createdAt = dto.createdAt
        }
        try modelContext.save()
    }

    private func sessionClientID(forServerID sessionServerID: Int64) -> UUID? {
        let match = try? modelContext.fetch(
            FetchDescriptor<CachedSession>(predicate: #Predicate { $0.serverID == sessionServerID })
        )
        return match?.first?.clientID
    }

    private func stepClientID(forServerID stepServerID: Int64) -> UUID? {
        let match = try? modelContext.fetch(
            FetchDescriptor<CachedProtocolStep>(predicate: #Predicate { $0.serverID == stepServerID })
        )
        return match?.first?.clientID
    }

    func unlinkedBookingServerIDs(sessionClientID: UUID) throws -> [Int64] {
        try modelContext.fetch(
            FetchDescriptor<CachedStepAnnotation>(
                predicate: #Predicate {
                    $0.sessionClientID == sessionClientID && $0.annotationType == "booking" && $0.instrumentUsageServerID == nil
                }
            )
        ).compactMap(\.serverID)
    }

    func linkInstrumentUsage(annotationServerID: Int64, usageServerID: Int64) throws {
        let annotation = try modelContext.fetch(
            FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.serverID == annotationServerID })
        ).first
        annotation?.instrumentUsageServerID = usageServerID
        try modelContext.save()
    }

    func insertLocalOnly(sessionClientID: UUID, stepClientID: UUID, text: String, annotationType: String) throws -> UUID {
        let cached = CachedStepAnnotation(
            sessionClientID: sessionClientID,
            stepClientID: stepClientID,
            annotationText: text,
            annotationType: annotationType,
            order: 0
        )
        modelContext.insert(cached)
        try modelContext.save()
        return cached.clientID
    }

    func insertSynced(sessionClientID: UUID, stepClientID: UUID, dto: StepAnnotationDTO, instrumentUsageServerID: Int64? = nil) throws -> UUID {
        let cached = CachedStepAnnotation(
            serverID: dto.id,
            sessionClientID: sessionClientID,
            stepClientID: stepClientID,
            annotationText: dto.annotationText,
            annotationType: dto.annotationType,
            order: dto.order,
            instrumentUsageServerID: instrumentUsageServerID,
            createdAt: dto.createdAt
        )
        modelContext.insert(cached)
        try modelContext.save()
        return cached.clientID
    }

    func annotationFields(clientID: UUID) throws -> (sessionServerID: Int64?, stepServerID: Int64?, text: String, annotationType: String) {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else {
            throw StepAnnotationSyncError.annotationNotCached
        }
        let sessionClientID = annotation.sessionClientID
        let sessionMatch = try modelContext.fetch(
            FetchDescriptor<CachedSession>(predicate: #Predicate { $0.clientID == sessionClientID })
        ).first
        let stepClientID = annotation.stepClientID
        let stepMatch = try modelContext.fetch(
            FetchDescriptor<CachedProtocolStep>(predicate: #Predicate { $0.clientID == stepClientID })
        ).first
        return (sessionMatch?.serverID, stepMatch?.serverID, annotation.annotationText, annotation.annotationType)
    }

    func attachServerID(clientID: UUID, dto: StepAnnotationDTO) throws {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else {
            throw StepAnnotationSyncError.annotationNotCached
        }
        annotation.serverID = dto.id
        annotation.annotationText = dto.annotationText
        annotation.annotationType = dto.annotationType
        annotation.order = dto.order
        annotation.scratched = dto.scratched
        annotation.createdAt = dto.createdAt
        try modelContext.save()
    }

    func insertLocalFileOnly(
        clientID: UUID,
        sessionClientID: UUID,
        stepClientID: UUID,
        annotationType: String,
        transcription: String? = nil,
        language: String? = nil,
        translation: String? = nil,
        pendingFileName: String
    ) throws -> UUID {
        let cached = CachedStepAnnotation(
            clientID: clientID,
            sessionClientID: sessionClientID,
            stepClientID: stepClientID,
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
        sessionServerID: Int64?, stepServerID: Int64?, annotationType: String, transcription: String?, language: String?, translation: String?, pendingFileName: String
    ) {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first, let pendingFileName = annotation.pendingFileName else {
            throw StepAnnotationSyncError.annotationNotCached
        }
        let sessionClientID = annotation.sessionClientID
        let sessionMatch = try modelContext.fetch(
            FetchDescriptor<CachedSession>(predicate: #Predicate { $0.clientID == sessionClientID })
        ).first
        let stepClientID = annotation.stepClientID
        let stepMatch = try modelContext.fetch(
            FetchDescriptor<CachedProtocolStep>(predicate: #Predicate { $0.clientID == stepClientID })
        ).first
        return (sessionMatch?.serverID, stepMatch?.serverID, annotation.annotationType, annotation.transcription, annotation.language, annotation.translation, pendingFileName)
    }

    func attachFileServerID(clientID: UUID, serverID: Int64) throws {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else {
            throw StepAnnotationSyncError.annotationNotCached
        }
        let duplicates = try modelContext.fetch(
            FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.serverID == serverID && $0.clientID != clientID })
        )
        duplicates.forEach { modelContext.delete($0) }
        annotation.serverID = serverID
        annotation.pendingFileName = nil
        try modelContext.save()
    }

    func serverID(clientID: UUID) throws -> Int64? {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else {
            throw StepAnnotationSyncError.annotationNotCached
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
            FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else { return nil }
        return (annotation.transcription, annotation.language, annotation.translation)
    }

    func updateTranscriptionLocally(clientID: UUID, transcription: String, language: String?, translation: String?) throws {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else {
            throw StepAnnotationSyncError.annotationNotCached
        }
        annotation.transcription = transcription
        annotation.language = language ?? annotation.language
        annotation.translation = translation ?? annotation.translation
        try modelContext.save()
    }

    func hasLocalRecord(serverID: Int64) throws -> Bool {
        try modelContext.fetch(FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.serverID == serverID })).first != nil
    }

    func updateTranscriptionLocally(serverID: Int64, transcription: String?, language: String?, translation: String?) throws {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.serverID == serverID })
        ).first else {
            throw StepAnnotationSyncError.annotationNotCached
        }
        annotation.transcription = transcription
        annotation.language = language
        annotation.translation = translation
        try modelContext.save()
    }

    func setScratchedLocally(clientID: UUID, scratched: Bool) throws {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else {
            throw StepAnnotationSyncError.annotationNotCached
        }
        annotation.scratched = scratched
        try modelContext.save()
    }

    func removeLocal(clientID: UUID) throws {
        guard let annotation = try modelContext.fetch(
            FetchDescriptor<CachedStepAnnotation>(predicate: #Predicate { $0.clientID == clientID })
        ).first else {
            throw StepAnnotationSyncError.annotationNotCached
        }
        modelContext.delete(annotation)
        try modelContext.save()
    }
}
