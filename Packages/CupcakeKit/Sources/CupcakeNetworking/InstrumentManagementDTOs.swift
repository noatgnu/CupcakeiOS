import Foundation

public struct ExternalContactDetailDTO: Decodable, Sendable, Hashable, Identifiable {
    public let id: Int64
    public let contactMethodAltName: String?
    public let contactType: String?
    public let contactValue: String?
}

public struct ExternalContactDTO: Decodable, Sendable, Hashable, Identifiable {
    public let id: Int64
    public let contactName: String
    public let contactDetails: [ExternalContactDetailDTO]?
}

public struct SupportInformationDTO: Decodable, Sendable, Hashable, Identifiable {
    public let id: Int64
    public let vendorName: String?
    public let vendorContacts: [ExternalContactDTO]?
    public let manufacturerName: String?
    public let manufacturerContacts: [ExternalContactDTO]?
    public let serialNumber: String?
    public let maintenanceFrequencyDays: Int?
    public let locationName: String?
    public let warrantyStartDate: String?
    public let warrantyEndDate: String?
}

public struct InstrumentSupportDetailDTO: Decodable, Sendable {
    public let id: Int64
    public let user: Int64?
    public let supportInformation: [SupportInformationDTO]
}

public struct LinkSupportInformationRequest: Encodable, Sendable {
    public let supportInformation: [Int64]

    public init(supportInformation: [Int64]) {
        self.supportInformation = supportInformation
    }
}

public struct SupportContactsRequest: Encodable, Sendable {
    public let vendorContactsIds: [Int64]
    public let manufacturerContactsIds: [Int64]

    public init(vendorContactsIds: [Int64], manufacturerContactsIds: [Int64]) {
        self.vendorContactsIds = vendorContactsIds
        self.manufacturerContactsIds = manufacturerContactsIds
    }
}

public struct CreateContactDetailRequest: Encodable, Sendable, Equatable {
    public let contactMethodAltName: String
    public let contactType: String
    public let contactValue: String

    public init(contactMethodAltName: String, contactType: String, contactValue: String) {
        self.contactMethodAltName = contactMethodAltName
        self.contactType = contactType
        self.contactValue = contactValue
    }
}

public struct CreateExternalContactRequest: Encodable, Sendable {
    public let contactName: String
    public let contactDetailsIds: [Int64]

    public init(contactName: String, contactDetailsIds: [Int64]) {
        self.contactName = contactName
        self.contactDetailsIds = contactDetailsIds
    }
}

public struct InstrumentPermissionDTO: Decodable, Sendable, Hashable, Identifiable {
    public let id: Int64
    public let instrument: Int64
    public let user: Int64
    public let userUsername: String?
    public let userDisplayName: String?
    public let canView: Bool
    public let canBook: Bool
    public let canManage: Bool
}

public struct CreateInstrumentPermissionRequest: Encodable, Sendable {
    public let user: Int64
    public let instrument: Int64
    public let canView: Bool
    public let canBook: Bool
    public let canManage: Bool

    public init(user: Int64, instrument: Int64, canView: Bool, canBook: Bool, canManage: Bool) {
        self.user = user
        self.instrument = instrument
        self.canView = canView
        self.canBook = canBook
        self.canManage = canManage
    }
}

public struct UpdateInstrumentPermissionRequest: Encodable, Sendable {
    public let canView: Bool
    public let canBook: Bool
    public let canManage: Bool

    public init(canView: Bool, canBook: Bool, canManage: Bool) {
        self.canView = canView || canBook || canManage
        self.canBook = canBook
        self.canManage = canManage
    }
}

public struct MaintenanceLogAnnotationDTO: Decodable, Sendable, Hashable, Identifiable {
    public let id: Int64
    public let maintenanceLog: Int64
    public let annotation: Int64?
    public let annotationName: String?
    public let annotationType: String?
    public let annotationText: String?
    public let fileUrl: String?
    public let createdAt: String?

    public var isText: Bool { annotationType == nil || annotationType == "text" }
}

public struct MaintenanceNoteData: Encodable, Sendable {
    public let annotation: String
    public let annotationType: String

    public init(annotation: String, annotationType: String) {
        self.annotation = annotation
        self.annotationType = annotationType
    }
}

public struct CreateMaintenanceNoteRequest: Encodable, Sendable {
    public let maintenanceLog: Int64
    public let annotationData: MaintenanceNoteData

    public init(maintenanceLog: Int64, annotationData: MaintenanceNoteData) {
        self.maintenanceLog = maintenanceLog
        self.annotationData = annotationData
    }
}

public struct MaintenanceAttachmentUploadResponse: Decodable, Sendable {
    public let annotationId: Int64?
    public let maintenanceLogAnnotationId: Int64?
    public let message: String?
    public let warning: String?
    public let error: String?
}

public struct InstrumentFileDTO: Decodable, Sendable, Hashable, Identifiable {
    public let id: Int64
    public let instrument: Int64
    public let folder: Int64?
    public let folderName: String?
    public let annotationName: String?
    public let annotationType: String?
    public let annotationText: String?
    public let fileUrl: String?
    public let createdAt: String?

    public var displayName: String {
        if let name = annotationName, !name.isEmpty { return name }
        if let text = annotationText, !text.isEmpty { return text }
        return "Untitled"
    }
}

public struct InstrumentFileUploadResponse: Decodable, Sendable {
    public let annotationId: Int64?
    public let instrumentAnnotationId: Int64?
    public let message: String?
    public let warning: String?
    public let error: String?
}

public struct SupportInformationDraft: Sendable, Equatable {
    public var id: Int64?
    public var vendorName = ""
    public var manufacturerName = ""
    public var serialNumber = ""
    public var maintenanceFrequencyDays = ""
    public var warrantyStartDate = ""
    public var warrantyEndDate = ""

    public init() {}

    public init(_ info: SupportInformationDTO) {
        id = info.id
        vendorName = info.vendorName ?? ""
        manufacturerName = info.manufacturerName ?? ""
        serialNumber = info.serialNumber ?? ""
        maintenanceFrequencyDays = info.maintenanceFrequencyDays.map(String.init) ?? ""
        warrantyStartDate = info.warrantyStartDate ?? ""
        warrantyEndDate = info.warrantyEndDate ?? ""
    }

    private static func trimmed(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    public var frequencyError: String? {
        let value = Self.trimmed(maintenanceFrequencyDays)
        guard !value.isEmpty else { return nil }
        return (Int(value) ?? 0) > 0 ? nil : "Enter a whole number of days"
    }

    public var dateError: String? {
        let start = Self.trimmed(warrantyStartDate)
        let end = Self.trimmed(warrantyEndDate)
        let pattern = #/^\d{4}-\d{2}-\d{2}$/#
        for date in [start, end] where !date.isEmpty && date.wholeMatch(of: pattern) == nil {
            return "Use YYYY-MM-DD"
        }
        if !start.isEmpty, !end.isEmpty, end < start { return "The warranty ends before it starts" }
        return nil
    }

    public var canSave: Bool {
        frequencyError == nil && dateError == nil
            && [vendorName, manufacturerName, serialNumber].contains { !Self.trimmed($0).isEmpty }
    }

    public func jsonBody() -> [String: Any] {
        func text(_ value: String) -> Any {
            let value = Self.trimmed(value)
            return value.isEmpty ? NSNull() : value
        }
        return [
            "vendor_name": text(vendorName),
            "manufacturer_name": text(manufacturerName),
            "serial_number": text(serialNumber),
            "maintenance_frequency_days": Int(Self.trimmed(maintenanceFrequencyDays)).map { $0 as Any } ?? NSNull(),
            "warranty_start_date": text(warrantyStartDate),
            "warranty_end_date": text(warrantyEndDate),
        ]
    }
}

public enum WarrantyState: Sendable, Equatable {
    case none
    case active
    case endingSoon
    case expired

    public init(endDate: String?, today: String) {
        guard let end = endDate, end.count == 10 else {
            self = .none
            return
        }
        if end < today {
            self = .expired
            return
        }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        guard let todayDate = formatter.date(from: today),
              let soonDate = Calendar(identifier: .gregorian).date(byAdding: .day, value: 60, to: todayDate) else {
            self = .active
            return
        }
        self = end <= formatter.string(from: soonDate) ? .endingSoon : .active
    }
}

public struct ContactDraft: Sendable, Equatable {
    public var supportID: Int64
    public var asVendor: Bool
    public var name = ""
    public var email = ""
    public var phone = ""

    public init(supportID: Int64, asVendor: Bool) {
        self.supportID = supportID
        self.asVendor = asVendor
    }

    public var canSave: Bool { !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    public var details: [CreateContactDetailRequest] {
        var details: [CreateContactDetailRequest] = []
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let phone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        if !email.isEmpty { details.append(CreateContactDetailRequest(contactMethodAltName: "Email", contactType: "email", contactValue: email)) }
        if !phone.isEmpty { details.append(CreateContactDetailRequest(contactMethodAltName: "Phone", contactType: "phone", contactValue: phone)) }
        return details
    }
}
