import Foundation

public struct CupcakeScanDebouncer: Sendable {
    public let cooldownInterval: TimeInterval
    private var lastAcceptedByPayload: [String: Date] = [:]
    public private(set) var lastAcceptedPayload: String?
    public private(set) var lastAcceptedAt: Date?

    public init(cooldownInterval: TimeInterval = 2.5) {
        self.cooldownInterval = max(0, cooldownInterval)
    }

    public mutating func acceptIfReady(_ rawPayload: String, now: Date = Date()) -> String? {
        let normalized = rawPayload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return nil }
        if let previous = lastAcceptedByPayload[normalized],
           now.timeIntervalSince(previous) < cooldownInterval {
            return nil
        }
        lastAcceptedByPayload[normalized] = now
        lastAcceptedPayload = normalized
        lastAcceptedAt = now
        pruneStaleEntries(before: now.addingTimeInterval(-max(cooldownInterval * 4, 30)))
        return normalized
    }

    public mutating func reset() {
        lastAcceptedByPayload.removeAll()
        lastAcceptedPayload = nil
        lastAcceptedAt = nil
    }

    private mutating func pruneStaleEntries(before cutoff: Date) {
        lastAcceptedByPayload = lastAcceptedByPayload.filter { $0.value >= cutoff }
    }
}

public struct BenchStepReagentInput: Sendable, Equatable {
    public let stepReagentServerID: Int64?
    public let reagentServerID: Int64?
    public let reagentName: String
    public let requiredQuantity: Double
    public let unit: String

    public init(
        stepReagentServerID: Int64?,
        reagentServerID: Int64?,
        reagentName: String,
        requiredQuantity: Double,
        unit: String
    ) {
        self.stepReagentServerID = stepReagentServerID
        self.reagentServerID = reagentServerID
        self.reagentName = reagentName
        self.requiredQuantity = requiredQuantity
        self.unit = unit
    }
}

public struct BenchReagentScanSuggestion: Sendable, Equatable {
    public let quantity: Double
    public let unit: String
    public let matchedStepReagentServerID: Int64?
    public let matchesActiveStep: Bool
    public let alreadyReserved: Double

    public init(
        quantity: Double,
        unit: String,
        matchedStepReagentServerID: Int64?,
        matchesActiveStep: Bool,
        alreadyReserved: Double
    ) {
        self.quantity = quantity
        self.unit = unit
        self.matchedStepReagentServerID = matchedStepReagentServerID
        self.matchesActiveStep = matchesActiveStep
        self.alreadyReserved = alreadyReserved
    }
}

public enum BenchScanSuggestionCalculator {
    public static func suggest(
        storedReagentServerID: Int64?,
        storedReagentName: String,
        storedReagentUnit: String?,
        stepReagents: [BenchStepReagentInput],
        alreadyReservedForStepReagentID: [Int64: Double] = [:],
        fallbackQuantity: Double = 1.0
    ) -> BenchReagentScanSuggestion {
        let matched = stepReagents.first { candidate in
            if let storedReagentServerID, let candidateReagentID = candidate.reagentServerID,
               storedReagentServerID == candidateReagentID {
                return true
            }
            return candidate.reagentName.caseInsensitiveCompare(storedReagentName) == .orderedSame
        }

        guard let matched else {
            let unit = storedReagentUnit?.trimmingCharacters(in: .whitespacesAndNewlines)
            return BenchReagentScanSuggestion(
                quantity: fallbackQuantity,
                unit: (unit?.isEmpty == false ? unit! : "unit"),
                matchedStepReagentServerID: nil,
                matchesActiveStep: false,
                alreadyReserved: 0
            )
        }

        let reserved = matched.stepReagentServerID.flatMap { alreadyReservedForStepReagentID[$0] } ?? 0
        let remaining = matched.requiredQuantity - reserved
        let suggested = remaining > 0 ? remaining : matched.requiredQuantity
        let unit = matched.unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (storedReagentUnit ?? "unit")
            : matched.unit

        return BenchReagentScanSuggestion(
            quantity: suggested,
            unit: unit,
            matchedStepReagentServerID: matched.stepReagentServerID,
            matchesActiveStep: true,
            alreadyReserved: reserved
        )
    }
}
