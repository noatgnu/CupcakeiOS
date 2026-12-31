import CupcakeNetworking
import Foundation

public enum InstrumentManagementSyncError: Error, LocalizedError {
    case noDeviceToken
    case attachmentNotLinked(String)

    public var errorDescription: String? {
        switch self {
        case .noDeviceToken: return "Sign in to use this."
        case .attachmentNotLinked(let message): return message
        }
    }
}

private struct IgnoredResponse: Decodable, Sendable {}

public actor InstrumentManagementSyncService {
    private let apiClient: APIClient
    private let deviceToken: @Sendable () -> String?

    public init(apiClient: APIClient, deviceToken: @escaping @Sendable () -> String?) {
        self.apiClient = apiClient
        self.deviceToken = deviceToken
    }

    private func auth() throws -> String {
        guard let token = deviceToken() else { throw InstrumentManagementSyncError.noDeviceToken }
        return "DeviceToken \(token)"
    }

    public func supportDetail(instrumentServerID: Int64) async throws -> InstrumentSupportDetailDTO {
        try await apiClient.get("instruments/\(instrumentServerID)/", authorizationHeader: try auth())
    }

    public func saveSupportInformation(instrumentServerID: Int64, draft: SupportInformationDraft, linkedIDs: [Int64]) async throws {
        let auth = try auth()
        if let existing = draft.id {
            let _: IgnoredResponse = try await apiClient.sendRawJSON(
                "support-information/\(existing)/", method: .patch, json: draft.jsonBody(), authorizationHeader: auth
            )
            return
        }
        let created: SupportInformationDTO = try await apiClient.sendRawJSON(
            "support-information/", method: .post, json: draft.jsonBody(), authorizationHeader: auth
        )
        let _: IgnoredResponse = try await apiClient.send(
            "instruments/\(instrumentServerID)/", method: .patch,
            body: LinkSupportInformationRequest(supportInformation: linkedIDs + [created.id]), authorizationHeader: auth
        )
    }

    public func deleteSupportInformation(id: Int64) async throws {
        try await apiClient.sendNoContent("support-information/\(id)/", method: .delete, authorizationHeader: try auth())
    }

    public func addContact(
        support: SupportInformationDTO, asVendor: Bool, name: String, details: [CreateContactDetailRequest]
    ) async throws {
        let auth = try auth()
        var detailIDs: [Int64] = []
        for detail in details {
            let created: ExternalContactDetailDTO = try await apiClient.send(
                "external-contact-details/", method: .post, body: detail, authorizationHeader: auth
            )
            detailIDs.append(created.id)
        }
        let contact: ExternalContactDTO = try await apiClient.send(
            "external-contacts/", method: .post,
            body: CreateExternalContactRequest(contactName: name, contactDetailsIds: detailIDs), authorizationHeader: auth
        )
        let vendorIDs = (support.vendorContacts ?? []).map(\.id)
        let manufacturerIDs = (support.manufacturerContacts ?? []).map(\.id)
        let _: IgnoredResponse = try await apiClient.send(
            "support-information/\(support.id)/", method: .patch,
            body: SupportContactsRequest(
                vendorContactsIds: asVendor ? vendorIDs + [contact.id] : vendorIDs,
                manufacturerContactsIds: asVendor ? manufacturerIDs : manufacturerIDs + [contact.id]
            ),
            authorizationHeader: auth
        )
    }

    public func removeContact(id: Int64) async throws {
        try await apiClient.sendNoContent("external-contacts/\(id)/", method: .delete, authorizationHeader: try auth())
    }

    public func permissions(instrumentServerID: Int64, userServerID: Int64? = nil) async throws -> [InstrumentPermissionDTO] {
        var query = [URLQueryItem(name: "instrument", value: String(instrumentServerID)), URLQueryItem(name: "limit", value: "200")]
        if let userServerID { query.append(URLQueryItem(name: "user", value: String(userServerID))) }
        let page: PaginatedResponse<InstrumentPermissionDTO> = try await apiClient.get(
            "instrument-permissions/", query: query, authorizationHeader: try auth()
        )
        return page.results.filter { $0.instrument == instrumentServerID }
    }

    public func bookableInstrumentIDs(userServerID: Int64) async throws -> Set<Int64> {
        let page: PaginatedResponse<InstrumentPermissionDTO> = try await apiClient.get(
            "instrument-permissions/",
            query: [
                URLQueryItem(name: "user", value: String(userServerID)),
                URLQueryItem(name: "can_book", value: "true"),
                URLQueryItem(name: "limit", value: "1000"),
            ],
            authorizationHeader: try auth()
        )
        return Set(page.results.filter { $0.user == userServerID && $0.canBook }.map(\.instrument))
    }

    public func grantPermission(instrumentServerID: Int64, userServerID: Int64) async throws -> InstrumentPermissionDTO {
        try await apiClient.send(
            "instrument-permissions/", method: .post,
            body: CreateInstrumentPermissionRequest(user: userServerID, instrument: instrumentServerID, canView: true, canBook: true, canManage: false),
            authorizationHeader: try auth()
        )
    }

    public func updatePermission(id: Int64, request: UpdateInstrumentPermissionRequest) async throws -> InstrumentPermissionDTO {
        try await apiClient.send("instrument-permissions/\(id)/", method: .patch, body: request, authorizationHeader: try auth())
    }

    public func revokePermission(id: Int64) async throws {
        try await apiClient.sendNoContent("instrument-permissions/\(id)/", method: .delete, authorizationHeader: try auth())
    }

    public func maintenanceAttachments(maintenanceLogServerID: Int64) async throws -> [MaintenanceLogAnnotationDTO] {
        let page: PaginatedResponse<MaintenanceLogAnnotationDTO> = try await apiClient.get(
            "maintenance-log-annotations/",
            query: [URLQueryItem(name: "maintenance_log", value: String(maintenanceLogServerID)), URLQueryItem(name: "limit", value: "200")],
            authorizationHeader: try auth()
        )
        return page.results.filter { $0.maintenanceLog == maintenanceLogServerID }
    }

    public func addMaintenanceNote(maintenanceLogServerID: Int64, text: String) async throws {
        let _: IgnoredResponse = try await apiClient.send(
            "maintenance-log-annotations/", method: .post,
            body: CreateMaintenanceNoteRequest(
                maintenanceLog: maintenanceLogServerID, annotationData: MaintenanceNoteData(annotation: text, annotationType: "text")
            ),
            authorizationHeader: try auth()
        )
    }

    public func uploadMaintenanceAttachment(maintenanceLogServerID: Int64, fileName: String, mimeType: String, data: Data) async throws {
        let annotationType = Self.annotationType(forMIMEType: mimeType)
        var form = MultipartFormBuilder()
        form.addField(name: "maintenance_log_id", value: String(maintenanceLogServerID))
        form.addField(name: "annotation_type", value: annotationType)
        form.addField(name: "auto_transcribe", value: "false")
        form.addField(name: "sha256", value: SHA256Checksum.hexDigest(of: data))
        form.addField(name: "filename", value: fileName)
        form.addFile(name: "file", filename: fileName, mimeType: mimeType, data: data)
        let response: MaintenanceAttachmentUploadResponse = try await apiClient.sendMultipart(
            "upload/maintenance-log-annotation-chunks/", body: form, authorizationHeader: try auth()
        )
        if response.maintenanceLogAnnotationId == nil {
            throw InstrumentManagementSyncError.attachmentNotLinked(
                response.warning ?? response.error ?? "The file was uploaded but not attached."
            )
        }
    }

    public func deleteMaintenanceAttachment(id: Int64) async throws {
        try await apiClient.sendNoContent("maintenance-log-annotations/\(id)/", method: .delete, authorizationHeader: try auth())
    }

    public func instrumentFolders(instrumentServerID: Int64) async throws -> [AnnotationFolderDTO] {
        let folders: [AnnotationFolderDTO] = try await apiClient.get(
            "instruments/\(instrumentServerID)/folders/", authorizationHeader: try auth()
        )
        let order = ["Manuals", "Certificates", "Maintenance"]
        return folders.sorted { (order.firstIndex(of: $0.folderName) ?? order.count) < (order.firstIndex(of: $1.folderName) ?? order.count) }
    }

    public func instrumentFiles(instrumentServerID: Int64) async throws -> [InstrumentFileDTO] {
        var files: [InstrumentFileDTO] = []
        var offset = 0
        while true {
            let page: PaginatedResponse<InstrumentFileDTO> = try await apiClient.get(
                "instrument-annotations/",
                query: [
                    URLQueryItem(name: "instrument", value: String(instrumentServerID)),
                    URLQueryItem(name: "limit", value: "200"),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                authorizationHeader: try auth()
            )
            files.append(contentsOf: page.results.filter { $0.instrument == instrumentServerID })
            offset += page.results.count
            if page.next == nil || page.results.isEmpty { return files }
        }
    }

    public func uploadInstrumentFile(
        instrumentServerID: Int64, folderServerID: Int64, description: String, fileName: String, mimeType: String, data: Data
    ) async throws {
        var form = MultipartFormBuilder()
        form.addField(name: "instrument_id", value: String(instrumentServerID))
        form.addField(name: "folder_id", value: String(folderServerID))
        form.addField(name: "annotation", value: description)
        form.addField(name: "annotation_type", value: Self.annotationType(forMIMEType: mimeType))
        form.addField(name: "auto_transcribe", value: "false")
        form.addField(name: "sha256", value: SHA256Checksum.hexDigest(of: data))
        form.addField(name: "filename", value: fileName)
        form.addFile(name: "file", filename: fileName, mimeType: mimeType, data: data)
        let response: InstrumentFileUploadResponse = try await apiClient.sendMultipart(
            "upload/instrument-annotation-chunks/", body: form, authorizationHeader: try auth()
        )
        if response.instrumentAnnotationId == nil {
            throw InstrumentManagementSyncError.attachmentNotLinked(
                response.warning ?? response.error ?? "The file was uploaded but not attached."
            )
        }
    }

    public func deleteInstrumentFile(id: Int64) async throws {
        try await apiClient.sendNoContent("instrument-annotations/\(id)/", method: .delete, authorizationHeader: try auth())
    }

    static func annotationType(forMIMEType mimeType: String) -> String {
        if mimeType.hasPrefix("image/") { return "image" }
        if mimeType.hasPrefix("video/") { return "video" }
        if mimeType.hasPrefix("audio/") { return "audio" }
        return "file"
    }
}
