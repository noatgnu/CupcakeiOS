import Foundation
import SwiftData

public struct MetadataColumnModifier: Codable, Sendable, Hashable {
    public var samples: String
    public var value: String

    public init(samples: String, value: String) {
        self.samples = samples
        self.value = value
    }
}

@Model
public final class CachedMetadataColumn {
    @Attribute(.unique) public var serverID: Int64
    public var metadataTableServerID: Int64
    public var name: String
    public var displayName: String?
    public var type: String
    public var columnPosition: Int
    public var value: String?
    public var notApplicable: Bool
    public var notAvailable: Bool
    public var mandatory: Bool
    public var hidden: Bool
    public var readonly: Bool
    public var ontologyType: String?
    public var ontologyOptions: [String] = []
    public var possibleDefaultValues: [String] = []
    public var validatorsJSON: String? = nil
    public var inputType: String? = nil
    public var units: [String] = []
    public var customValidationRulesJSON: String? = nil
    public var staffOnly: Bool
    public var modifiers: [MetadataColumnModifier]
    public var updatedAt: String?

    public init(
        serverID: Int64,
        metadataTableServerID: Int64,
        name: String,
        displayName: String? = nil,
        type: String,
        columnPosition: Int = 0,
        value: String? = nil,
        notApplicable: Bool = false,
        notAvailable: Bool = false,
        mandatory: Bool = false,
        hidden: Bool = false,
        readonly: Bool = false,
        ontologyType: String? = nil,
        staffOnly: Bool = false,
        modifiers: [MetadataColumnModifier] = [],
        updatedAt: String? = nil,
        ontologyOptions: [String] = [],
        possibleDefaultValues: [String] = [],
        validatorsJSON: String? = nil,
        inputType: String? = nil,
        units: [String] = [],
        customValidationRulesJSON: String? = nil
    ) {
        self.serverID = serverID
        self.metadataTableServerID = metadataTableServerID
        self.name = name
        self.displayName = displayName
        self.type = type
        self.columnPosition = columnPosition
        self.value = value
        self.notApplicable = notApplicable
        self.notAvailable = notAvailable
        self.mandatory = mandatory
        self.hidden = hidden
        self.readonly = readonly
        self.ontologyType = ontologyType
        self.ontologyOptions = ontologyOptions
        self.possibleDefaultValues = possibleDefaultValues
        self.validatorsJSON = validatorsJSON
        self.inputType = inputType
        self.units = units
        self.customValidationRulesJSON = customValidationRulesJSON
        self.staffOnly = staffOnly
        self.modifiers = modifiers
        self.updatedAt = updatedAt
    }
}
