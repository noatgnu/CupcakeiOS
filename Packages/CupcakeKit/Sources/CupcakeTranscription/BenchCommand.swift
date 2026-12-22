import Foundation

public enum BenchFeedbackVerbosity: String, CaseIterable, Identifiable, Codable, Sendable {
    case quiet
    case earconsOnly
    case fullReadback

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .quiet: return "Quiet"
        case .earconsOnly: return "Earcons Only"
        case .fullReadback: return "Full Readback"
        }
    }
}

public enum BenchEarconKind: String, Sendable {
    case listening
    case captured
    case confirmNeeded
    case error
    case timerWarning
    case timerDone
}

public enum BenchCommandTrigger: Sendable, Equatable {
    case pushToTalkStart
    case pushToTalkStop
    case pushToTalkToggle
    case nextStep
    case previousStep
    case toggleTimer
    case takePhoto
    case logBLEReading
    case captureOCR
    case toggleStepComplete
    case markReagentDone
    case toggleFocusMode
    case confirm
    case cancel
}

public enum BenchCommand: Equatable, Sendable {
    case nextStep
    case previousStep
    case goToStep(Int)
    case readStep
    case readReagents
    case startTimer
    case stopTimer
    case resetTimer
    case addNote(text: String)
    case addVariation(text: String)
    case recordAudio
    case takePhoto
    case readDisplay(kind: String?)
    case openOCRStream(kind: String?)
    case connectSensor(kind: String?)
    case logSensorReading
    case deductReagent(quantity: Double, unit: String, reagentQuery: String)
    case setMetadata(columnQuery: String, valueQuery: String)
    case calculateMolarity(concentration: Double, concentrationUnit: String, volume: Double, volumeUnit: String, reagentQuery: String)
    case toggleStepComplete(completed: Bool?)
    case markReagentDone(reagentQuery: String?)
    case toggleFocusMode(enabled: Bool?)
    case confirm
    case cancel
    case undoLast
    case unknown(transcript: String)

    public var requiresConfirmation: Bool {
        switch self {
        case .deductReagent, .setMetadata, .addVariation, .resetTimer:
            return true
        default:
            return false
        }
    }
}

public struct BenchReagentCandidate: Sendable, Equatable {
    public let clientID: UUID
    public let name: String
    public let molecularWeight: Double?
    public let currentQuantity: Double
    public let unit: String

    public init(
        clientID: UUID,
        name: String,
        molecularWeight: Double? = nil,
        currentQuantity: Double = 0,
        unit: String = ""
    ) {
        self.clientID = clientID
        self.name = name
        self.molecularWeight = molecularWeight
        self.currentQuantity = currentQuantity
        self.unit = unit
    }
}

public struct BenchMetadataColumnCandidate: Sendable, Equatable {
    public let serverID: Int64
    public let name: String
    public let displayName: String?
    public let ontologyType: String?

    public init(serverID: Int64, name: String, displayName: String? = nil, ontologyType: String? = nil) {
        self.serverID = serverID
        self.name = name
        self.displayName = displayName
        self.ontologyType = ontologyType
    }
}

public struct BenchFavouriteCandidate: Sendable, Equatable {
    public let columnName: String
    public let value: String
    public let displayValue: String?

    public init(columnName: String, value: String, displayValue: String? = nil) {
        self.columnName = columnName
        self.value = value
        self.displayValue = displayValue
    }
}

public struct BenchOntologyCandidate: Sendable, Equatable {
    public let displayName: String
    public let formattedValue: String

    public init(displayName: String, formattedValue: String) {
        self.displayName = displayName
        self.formattedValue = formattedValue
    }
}

public struct BenchMolarityCalculationResult: Sendable, Equatable {
    public let massGrams: Double
    public let displayValue: Double
    public let displayUnit: String
    public let spokenSummary: String

    public init(massGrams: Double, displayValue: Double, displayUnit: String, spokenSummary: String) {
        self.massGrams = massGrams
        self.displayValue = displayValue
        self.displayUnit = displayUnit
        self.spokenSummary = spokenSummary
    }
}

public struct BenchAuditEntry: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let transcript: String
    public let summary: String
    public let isError: Bool

    public init(id: UUID = UUID(), timestamp: Date = Date(), transcript: String, summary: String, isError: Bool = false) {
        self.id = id
        self.timestamp = timestamp
        self.transcript = transcript
        self.summary = summary
        self.isError = isError
    }
}

public enum BenchContextualVocabulary {
    public static let staticCommandTerms: [String] = [
        "Next step",
        "Previous step",
        "Go to step",
        "Read step",
        "Read reagents",
        "Start timer",
        "Stop timer",
        "Pause timer",
        "Reset timer",
        "Take photo",
        "Record audio",
        "Read balance",
        "Read pH",
        "Read temperature",
        "Read display",
        "Start OCR stream",
        "Record display",
        "Connect sensor",
        "Connect balance",
        "Connect pH meter",
        "Log sensor reading",
        "Add note",
        "Variation",
        "Used",
        "Reserve",
        "Deduct",
        "Set instrument",
        "Molarity",
        "Confirm",
        "Cancel",
        "Undo last",
        "Check off step",
        "Mark step done",
        "Mark reagent done",
        "Focus mode",
        "Exit focus mode",
        "microliters",
        "milliliters",
        "micrograms",
        "milligrams",
        "millimolar",
        "micromolar",
    ]

    public static func build(
        protocolTerms: [String],
        storedReagentNames: [String],
        favouriteDisplayNames: [String],
        ontologyTerms: [String] = [],
        limit: Int = TranscriptionHints.appleContextualStringLimit
    ) -> [String] {
        let ordered = TranscriptionHints.deduplicated(
            staticCommandTerms + protocolTerms + storedReagentNames + favouriteDisplayNames + ontologyTerms
        )
        return Array(ordered.prefix(limit))
    }
}
