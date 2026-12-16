public struct StorageObjectDTO: Decodable, Sendable {
    public let id: Int64
    public let objectType: String
    public let objectName: String
    public let objectDescription: String?
    public let storedAt: Int64?
    public let accessLabGroups: [Int64]?
    public let pngBase64: String?
    public let createdAt: String?
    public let updatedAt: String?
}

public struct CreateStorageObjectRequest: Encodable, Sendable {
    public var objectName: String
    public var objectType: String
    public var objectDescription: String?
    public var storedAt: Int64?

    public init(objectName: String, objectType: String, objectDescription: String? = nil, storedAt: Int64? = nil) {
        self.objectName = objectName
        self.objectType = objectType
        self.objectDescription = objectDescription
        self.storedAt = storedAt
    }
}

public struct UpdateStorageObjectRequest: Encodable, Sendable {
    public var objectName: String?
    public var objectType: String?
    public var objectDescription: String?
    public var accessLabGroups: [Int64]?
    public var pngBase64: String?

    public init(
        objectName: String? = nil,
        objectType: String? = nil,
        objectDescription: String? = nil,
        accessLabGroups: [Int64]? = nil,
        pngBase64: String? = nil
    ) {
        self.objectName = objectName
        self.objectType = objectType
        self.objectDescription = objectDescription
        self.accessLabGroups = accessLabGroups
        self.pngBase64 = pngBase64
    }
}

public struct ReagentDTO: Decodable, Sendable {
    public let id: Int64
    public let name: String
    public let unit: String
    public let createdAt: String?
    public let updatedAt: String?
}

public struct StoredReagentDTO: Decodable, Sendable {
    public let id: Int64
    public let reagent: Int64?
    public let reagentName: String?
    public let reagentUnit: String?
    public let storageObject: Int64?
    public let storageObjectName: String?
    public let quantity: Double
    public let currentQuantity: Double
    public let barcode: String?
    public let expirationDate: String?
    public let lowStockThreshold: Double?
    public let molecularWeight: String?
    public let notes: String?
    public let shareable: Bool
    public let accessAll: Bool
    public let accessUsers: [Int64]
    public let accessLabGroups: [Int64]
    public let notifyOnLowStock: Bool
    public let pngBase64: String?
    public let metadataTableId: Int64?
    public let metadataTableName: String?
    public let createdAt: String?
    public let updatedAt: String?

    private enum CodingKeys: String, CodingKey {
        case id, reagent, reagentName, reagentUnit, storageObject, storageObjectName
        case quantity, currentQuantity, barcode, expirationDate, lowStockThreshold
        case molecularWeight, notes, shareable, accessAll, accessUsers, accessLabGroups, notifyOnLowStock, pngBase64
        case metadataTableId, metadataTableName, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int64.self, forKey: .id)
        reagent = try container.decodeIfPresent(Int64.self, forKey: .reagent)
        reagentName = try container.decodeIfPresent(String.self, forKey: .reagentName)
        reagentUnit = try container.decodeIfPresent(String.self, forKey: .reagentUnit)
        storageObject = try container.decodeIfPresent(Int64.self, forKey: .storageObject)
        storageObjectName = try container.decodeIfPresent(String.self, forKey: .storageObjectName)
        quantity = try container.decode(Double.self, forKey: .quantity)
        currentQuantity = try container.decode(Double.self, forKey: .currentQuantity)
        barcode = try container.decodeIfPresent(String.self, forKey: .barcode)
        expirationDate = try container.decodeIfPresent(String.self, forKey: .expirationDate)
        lowStockThreshold = try container.decodeIfPresent(Double.self, forKey: .lowStockThreshold)
        molecularWeight = try container.decodeIfPresent(String.self, forKey: .molecularWeight)
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
        shareable = try container.decodeIfPresent(Bool.self, forKey: .shareable) ?? false
        accessAll = try container.decodeIfPresent(Bool.self, forKey: .accessAll) ?? false
        accessUsers = try container.decodeIfPresent([Int64].self, forKey: .accessUsers) ?? []
        accessLabGroups = try container.decodeIfPresent([Int64].self, forKey: .accessLabGroups) ?? []
        notifyOnLowStock = try container.decodeIfPresent(Bool.self, forKey: .notifyOnLowStock) ?? false
        pngBase64 = try container.decodeIfPresent(String.self, forKey: .pngBase64)
        metadataTableId = try container.decodeIfPresent(Int64.self, forKey: .metadataTableId)
        metadataTableName = try container.decodeIfPresent(String.self, forKey: .metadataTableName)
        createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt)
    }
}

public struct CreateStoredReagentRequest: Encodable, Sendable {
    public var reagent: Int64
    public var storageObject: Int64
    public var quantity: Double
    public var barcode: String?
    public var expirationDate: String?
    public var lowStockThreshold: Double?
    public var molecularWeight: String?
    public var notes: String?
    public var shareable: Bool
    public var accessAll: Bool
    public var notifyOnLowStock: Bool
    public var pngBase64: String?

    public init(
        reagent: Int64,
        storageObject: Int64,
        quantity: Double,
        barcode: String?,
        expirationDate: String?,
        lowStockThreshold: Double?,
        molecularWeight: String? = nil,
        notes: String? = nil,
        shareable: Bool = false,
        accessAll: Bool = false,
        notifyOnLowStock: Bool = false,
        pngBase64: String? = nil
    ) {
        self.reagent = reagent
        self.storageObject = storageObject
        self.quantity = quantity
        self.barcode = barcode
        self.expirationDate = expirationDate
        self.lowStockThreshold = lowStockThreshold
        self.molecularWeight = molecularWeight
        self.notes = notes
        self.shareable = shareable
        self.accessAll = accessAll
        self.notifyOnLowStock = notifyOnLowStock
        self.pngBase64 = pngBase64
    }
}

public struct UpdateStoredReagentRequest: Encodable, Sendable {
    public var storageObject: Int64?
    public var barcode: String?
    public var expirationDate: String?
    public var lowStockThreshold: Double?
    public var molecularWeight: String?
    public var notes: String?
    public var shareable: Bool
    public var accessAll: Bool
    public var accessUsers: [Int64]
    public var accessLabGroups: [Int64]
    public var notifyOnLowStock: Bool
    public var pngBase64: String?

    public init(
        storageObject: Int64?,
        barcode: String?,
        expirationDate: String?,
        lowStockThreshold: Double?,
        molecularWeight: String?,
        notes: String?,
        shareable: Bool,
        accessAll: Bool,
        accessUsers: [Int64],
        accessLabGroups: [Int64],
        notifyOnLowStock: Bool,
        pngBase64: String?
    ) {
        self.storageObject = storageObject
        self.barcode = barcode
        self.expirationDate = expirationDate
        self.lowStockThreshold = lowStockThreshold
        self.molecularWeight = molecularWeight
        self.notes = notes
        self.shareable = shareable
        self.accessAll = accessAll
        self.accessUsers = accessUsers
        self.accessLabGroups = accessLabGroups
        self.notifyOnLowStock = notifyOnLowStock
        self.pngBase64 = pngBase64
    }

    private enum CodingKeys: String, CodingKey {
        case storageObject, barcode, expirationDate, lowStockThreshold, molecularWeight
        case notes, shareable, accessAll, accessUsers, accessLabGroups, notifyOnLowStock, pngBase64
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let storageObject {
            try container.encode(storageObject, forKey: .storageObject)
        }
        if let barcode {
            try container.encode(barcode, forKey: .barcode)
        } else {
            try container.encodeNil(forKey: .barcode)
        }
        if let expirationDate {
            try container.encode(expirationDate, forKey: .expirationDate)
        } else {
            try container.encodeNil(forKey: .expirationDate)
        }
        if let lowStockThreshold {
            try container.encode(lowStockThreshold, forKey: .lowStockThreshold)
        } else {
            try container.encodeNil(forKey: .lowStockThreshold)
        }
        if let molecularWeight {
            try container.encode(molecularWeight, forKey: .molecularWeight)
        } else {
            try container.encodeNil(forKey: .molecularWeight)
        }
        if let notes {
            try container.encode(notes, forKey: .notes)
        } else {
            try container.encodeNil(forKey: .notes)
        }
        try container.encode(shareable, forKey: .shareable)
        try container.encode(accessAll, forKey: .accessAll)
        try container.encode(accessUsers, forKey: .accessUsers)
        try container.encode(accessLabGroups, forKey: .accessLabGroups)
        try container.encode(notifyOnLowStock, forKey: .notifyOnLowStock)
        if let pngBase64 {
            try container.encode(pngBase64, forKey: .pngBase64)
        } else {
            try container.encodeNil(forKey: .pngBase64)
        }
    }
}

public struct CreateReagentActionRequest: Encodable, Sendable {
    public var reagent: Int64
    public var actionType: String
    public var quantity: Double
    public var notes: String?
    public var session: Int64?
    public var step: Int64?
    public var stepReagent: Int64?

    public init(
        reagent: Int64,
        actionType: String,
        quantity: Double,
        notes: String?,
        session: Int64? = nil,
        step: Int64? = nil,
        stepReagent: Int64? = nil
    ) {
        self.reagent = reagent
        self.actionType = actionType
        self.quantity = quantity
        self.notes = notes
        self.session = session
        self.step = step
        self.stepReagent = stepReagent
    }
}

public struct ReagentActionDTO: Decodable, Sendable {
    public let id: Int64
    public let reagent: Int64
    public let actionType: String
    public let quantity: Double
    public let notes: String?
    public let session: Int64?
    public let step: Int64?
    public let stepReagent: Int64?
    public let user: Int64?
    public let userUsername: String?
}
