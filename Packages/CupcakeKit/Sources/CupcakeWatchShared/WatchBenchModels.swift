import Foundation

public enum WatchBenchWireKeys {
    public static let schemaVersion = 1
    public static let maxPinnedSessions = 3
    public static let maxTotalSessions = 4
    public static let maxRecentNotesPerStep = 5
    public static let snapshotContextKey = "cupcake_watch_bench_snapshot_json"
    public static let actionBatchUserInfoKey = "cupcake_watch_bench_actions_json"
    public static let audioActionMetadataKey = "cupcake_watch_audio_action_json"
    public static let appGroupIdentifier = "group.info.proteo.cupcake.watch"
    public static let widgetKind = "CupcakeWatchBenchWidget"
    public static let deepLinkScheme = "cupcakewatch"
    public static let defaultQuickNotePresets: [String] = [
        "Completed as written",
        "Kept on ice",
        "Sample turbid",
        "Delayed 5 min",
    ]
}

public struct WatchBenchMetadataItem: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let label: String
    public let value: String

    public var id: String { "\(label)::\(value)" }

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

public struct WatchBenchTimerState: Codable, Equatable, Hashable, Sendable {
    public var timeKeeperClientID: UUID?
    public var started: Bool
    public var startTimeEpochMs: Int64?
    public var currentDurationSeconds: Int
    public var originalDurationSeconds: Int

    public init(
        timeKeeperClientID: UUID? = nil,
        started: Bool,
        startTimeEpochMs: Int64? = nil,
        currentDurationSeconds: Int,
        originalDurationSeconds: Int
    ) {
        self.timeKeeperClientID = timeKeeperClientID
        self.started = started
        self.startTimeEpochMs = startTimeEpochMs
        self.currentDurationSeconds = max(0, currentDurationSeconds)
        self.originalDurationSeconds = max(0, originalDurationSeconds)
    }

    public func remainingSeconds(at nowEpochMs: Int64) -> Int {
        guard started, let startTimeEpochMs else {
            return max(0, currentDurationSeconds)
        }
        let elapsedSeconds = Int(max(0, (nowEpochMs - startTimeEpochMs) / 1000))
        return max(0, currentDurationSeconds - elapsedSeconds)
    }
}

public struct WatchBenchStepReagent: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let stepReagentServerID: Int64?
    public let reagentName: String
    public let requiredQuantity: Double
    public let unit: String
    public let linkedStoredReagentClientID: UUID?
    public var storedReagentCurrentQuantity: Double?
    public let storedReagentUnit: String?
    public let locationBreadcrumb: String?

    public var id: String {
        if let stepReagentServerID {
            return "sr-\(stepReagentServerID)"
        }
        if let linkedStoredReagentClientID {
            return "stored-\(linkedStoredReagentClientID.uuidString)"
        }
        return "\(reagentName)-\(unit)"
    }

    public init(
        stepReagentServerID: Int64? = nil,
        reagentName: String,
        requiredQuantity: Double,
        unit: String,
        linkedStoredReagentClientID: UUID? = nil,
        storedReagentCurrentQuantity: Double? = nil,
        storedReagentUnit: String? = nil,
        locationBreadcrumb: String? = nil
    ) {
        self.stepReagentServerID = stepReagentServerID
        self.reagentName = reagentName
        self.requiredQuantity = requiredQuantity
        self.unit = unit
        self.linkedStoredReagentClientID = linkedStoredReagentClientID
        self.storedReagentCurrentQuantity = storedReagentCurrentQuantity
        self.storedReagentUnit = storedReagentUnit
        self.locationBreadcrumb = locationBreadcrumb
    }
}

public struct WatchBenchNote: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let text: String
    public let createdAtEpochMs: Int64

    public init(id: UUID = UUID(), text: String, createdAtEpochMs: Int64) {
        self.id = id
        self.text = text
        self.createdAtEpochMs = createdAtEpochMs
    }
}

public struct WatchBenchStep: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let stepClientID: UUID
    public let stepServerID: Int64?
    public let sectionTitle: String
    public let stepNumber: Int
    public let plainInstructions: String
    public let presetDurationSeconds: Int?
    public var timer: WatchBenchTimerState?
    public var reagents: [WatchBenchStepReagent]
    public var recentNotes: [WatchBenchNote]

    public var id: UUID { stepClientID }

    public var hasPresetTimer: Bool {
        (presetDurationSeconds ?? 0) > 0
    }

    public init(
        stepClientID: UUID,
        stepServerID: Int64? = nil,
        sectionTitle: String,
        stepNumber: Int,
        plainInstructions: String,
        presetDurationSeconds: Int? = nil,
        timer: WatchBenchTimerState? = nil,
        reagents: [WatchBenchStepReagent] = [],
        recentNotes: [WatchBenchNote] = []
    ) {
        self.stepClientID = stepClientID
        self.stepServerID = stepServerID
        self.sectionTitle = sectionTitle
        self.stepNumber = stepNumber
        self.plainInstructions = plainInstructions
        self.presetDurationSeconds = presetDurationSeconds
        self.timer = timer
        self.reagents = reagents
        self.recentNotes = recentNotes
    }
}

public struct WatchBenchSession: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let sessionClientID: UUID
    public let sessionServerID: Int64?
    public let name: String
    public var activeStepIndex: Int
    public let isPinned: Bool
    public let metadataSummary: [WatchBenchMetadataItem]
    public var steps: [WatchBenchStep]

    public var id: UUID { sessionClientID }

    public init(
        sessionClientID: UUID,
        sessionServerID: Int64? = nil,
        name: String,
        activeStepIndex: Int = 0,
        isPinned: Bool = false,
        metadataSummary: [WatchBenchMetadataItem] = [],
        steps: [WatchBenchStep] = []
    ) {
        self.sessionClientID = sessionClientID
        self.sessionServerID = sessionServerID
        self.name = name
        self.activeStepIndex = activeStepIndex
        self.isPinned = isPinned
        self.metadataSummary = metadataSummary
        self.steps = steps
    }
}

public struct WatchBenchSnapshot: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let generatedAtEpochMs: Int64
    public let instanceLabel: String
    public let quickNotePresets: [String]
    public var sessions: [WatchBenchSession]

    public init(
        schemaVersion: Int = WatchBenchWireKeys.schemaVersion,
        generatedAtEpochMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        instanceLabel: String,
        quickNotePresets: [String] = WatchBenchWireKeys.defaultQuickNotePresets,
        sessions: [WatchBenchSession]
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAtEpochMs = generatedAtEpochMs
        self.instanceLabel = instanceLabel
        self.quickNotePresets = quickNotePresets
        self.sessions = sessions
    }
}

public enum WatchBenchTimerOperation: String, Codable, Equatable, Sendable {
    case start
    case pause
    case reset
}

public enum WatchBenchActionKind: Codable, Equatable, Sendable {
    case timer(operation: WatchBenchTimerOperation)
    case addNote(text: String)
    case addVariation(text: String)
    case deductReagent(
        stepReagentServerID: Int64?,
        storedReagentClientID: UUID,
        reagentName: String,
        quantity: Double,
        unit: String
    )
    case audioNote(audioFileName: String, durationSeconds: Double)
    case stepProgress(activeStepIndex: Int)
}

public struct WatchBenchAction: Codable, Equatable, Identifiable, Sendable {
    public let actionID: UUID
    public let sessionClientID: UUID
    public let stepClientID: UUID
    public let occurredAtEpochMs: Int64
    public let kind: WatchBenchActionKind

    public var id: UUID { actionID }

    public init(
        actionID: UUID = UUID(),
        sessionClientID: UUID,
        stepClientID: UUID,
        occurredAtEpochMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        kind: WatchBenchActionKind
    ) {
        self.actionID = actionID
        self.sessionClientID = sessionClientID
        self.stepClientID = stepClientID
        self.occurredAtEpochMs = occurredAtEpochMs
        self.kind = kind
    }
}

public struct WatchBenchWidgetSummary: Codable, Equatable, Sendable {
    public let sessionClientID: UUID
    public let sessionName: String
    public let stepNumber: Int
    public let totalSteps: Int
    public let sectionTitle: String
    public let timerRunning: Bool
    public let timerEndEpochMs: Int64?
    public let timerRemainingSeconds: Int?
    public let timerPresetSeconds: Int?
    public let pendingActionCount: Int

    public init(
        sessionClientID: UUID,
        sessionName: String,
        stepNumber: Int,
        totalSteps: Int,
        sectionTitle: String,
        timerRunning: Bool,
        timerEndEpochMs: Int64?,
        timerRemainingSeconds: Int?,
        timerPresetSeconds: Int?,
        pendingActionCount: Int
    ) {
        self.sessionClientID = sessionClientID
        self.sessionName = sessionName
        self.stepNumber = stepNumber
        self.totalSteps = totalSteps
        self.sectionTitle = sectionTitle
        self.timerRunning = timerRunning
        self.timerEndEpochMs = timerEndEpochMs
        self.timerRemainingSeconds = timerRemainingSeconds
        self.timerPresetSeconds = timerPresetSeconds
        self.pendingActionCount = pendingActionCount
    }

    public var deepLinkURL: URL? {
        URL(string: "\(WatchBenchWireKeys.deepLinkScheme)://session/\(sessionClientID.uuidString)")
    }
}
