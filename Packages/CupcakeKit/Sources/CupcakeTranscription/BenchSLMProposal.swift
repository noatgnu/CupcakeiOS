import Foundation

public struct BenchSLMReagentActionCall: Codable, Equatable, Sendable {
    public let reagentQuery: String
    public let quantity: Double
    public let unit: String
    public let actionType: String

    enum CodingKeys: String, CodingKey {
        case reagentQuery = "reagent_query"
        case quantity
        case unit
        case actionType = "action_type"
    }

    public init(reagentQuery: String, quantity: Double, unit: String, actionType: String = "reserve") {
        self.reagentQuery = reagentQuery
        self.quantity = quantity
        self.unit = unit
        self.actionType = actionType
    }
}

public struct BenchSLMVariationCall: Codable, Equatable, Sendable {
    public let text: String

    public init(text: String) {
        self.text = text
    }
}

public struct BenchSLMNoteCall: Codable, Equatable, Sendable {
    public let text: String

    public init(text: String) {
        self.text = text
    }
}

public struct BenchSLMTimerCall: Codable, Equatable, Sendable {
    public let action: String
    public let label: String?
    public let durationSeconds: Int?

    enum CodingKeys: String, CodingKey {
        case action
        case label
        case durationSeconds = "duration_seconds"
    }

    public init(action: String, label: String? = nil, durationSeconds: Int? = nil) {
        self.action = action
        self.label = label
        self.durationSeconds = durationSeconds
    }
}

public struct BenchSLMMetadataCall: Codable, Equatable, Sendable {
    public let columnQuery: String
    public let valueQuery: String

    enum CodingKeys: String, CodingKey {
        case columnQuery = "column_query"
        case valueQuery = "value_query"
    }

    public init(columnQuery: String, valueQuery: String) {
        self.columnQuery = columnQuery
        self.valueQuery = valueQuery
    }
}

public struct BenchSLMToolProposal: Codable, Equatable, Sendable {
    public let reagentActions: [BenchSLMReagentActionCall]
    public let variations: [BenchSLMVariationCall]
    public let notes: [BenchSLMNoteCall]
    public let timers: [BenchSLMTimerCall]
    public let metadataUpdates: [BenchSLMMetadataCall]

    enum CodingKeys: String, CodingKey {
        case reagentActions = "reagent_actions"
        case variations
        case notes
        case timers
        case metadataUpdates = "metadata_updates"
    }

    public init(
        reagentActions: [BenchSLMReagentActionCall] = [],
        variations: [BenchSLMVariationCall] = [],
        notes: [BenchSLMNoteCall] = [],
        timers: [BenchSLMTimerCall] = [],
        metadataUpdates: [BenchSLMMetadataCall] = []
    ) {
        self.reagentActions = reagentActions
        self.variations = variations
        self.notes = notes
        self.timers = timers
        self.metadataUpdates = metadataUpdates
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.reagentActions = try container.decodeIfPresent([BenchSLMReagentActionCall].self, forKey: .reagentActions) ?? []
        self.variations = try container.decodeIfPresent([BenchSLMVariationCall].self, forKey: .variations) ?? []
        self.notes = try container.decodeIfPresent([BenchSLMNoteCall].self, forKey: .notes) ?? []
        self.timers = try container.decodeIfPresent([BenchSLMTimerCall].self, forKey: .timers) ?? []
        self.metadataUpdates = try container.decodeIfPresent([BenchSLMMetadataCall].self, forKey: .metadataUpdates) ?? []
    }

    public var isEmpty: Bool {
        reagentActions.isEmpty && variations.isEmpty && notes.isEmpty && timers.isEmpty && metadataUpdates.isEmpty
    }

    public var totalActionCount: Int {
        reagentActions.count + variations.count + notes.count + timers.count + metadataUpdates.count
    }

    public func sanitized() -> BenchSLMToolProposal {
        let validReagents = reagentActions.compactMap { call -> BenchSLMReagentActionCall? in
            let name = call.reagentQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            let unit = call.unit.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, call.quantity > 0, !unit.isEmpty else { return nil }
            let action = call.actionType.lowercased() == "add" ? "add" : "reserve"
            return BenchSLMReagentActionCall(reagentQuery: name, quantity: call.quantity, unit: unit, actionType: action)
        }
        let validVariations = variations.compactMap { call -> BenchSLMVariationCall? in
            let text = call.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : BenchSLMVariationCall(text: text)
        }
        let validNotes = notes.compactMap { call -> BenchSLMNoteCall? in
            let text = call.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : BenchSLMNoteCall(text: text)
        }
        let validTimers = timers.compactMap { call -> BenchSLMTimerCall? in
            let act = call.action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard ["start", "stop", "reset"].contains(act) else { return nil }
            let label = call.label?.trimmingCharacters(in: .whitespacesAndNewlines)
            let duration = act == "start" ? call.durationSeconds.flatMap { $0 > 0 ? $0 : nil } : nil
            return BenchSLMTimerCall(action: act, label: label?.isEmpty == true ? nil : label, durationSeconds: duration)
        }
        let validMetadata = metadataUpdates.compactMap { call -> BenchSLMMetadataCall? in
            let col = call.columnQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            let val = call.valueQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !col.isEmpty, !val.isEmpty else { return nil }
            return BenchSLMMetadataCall(columnQuery: col, valueQuery: val)
        }
        return BenchSLMToolProposal(
            reagentActions: validReagents,
            variations: validVariations,
            notes: validNotes,
            timers: validTimers,
            metadataUpdates: validMetadata
        )
    }
}

public struct BenchSLMContext: Sendable, Equatable {
    public let stepDescription: String?
    public let stepReagentNames: [String]
    public let cachedStoredReagentNames: [String]
    public let editableMetadataColumns: [String]

    public init(
        stepDescription: String? = nil,
        stepReagentNames: [String] = [],
        cachedStoredReagentNames: [String] = [],
        editableMetadataColumns: [String] = []
    ) {
        self.stepDescription = stepDescription
        self.stepReagentNames = stepReagentNames
        self.cachedStoredReagentNames = cachedStoredReagentNames
        self.editableMetadataColumns = editableMetadataColumns
    }
}

public enum BenchSLMProposalCodec {
    public static func buildSystemInstructions() -> String {
        """
        You are an offline laboratory notebook parser for Cupcake LIMS Bench Mode.
        Convert a scientist's spoken bench narration into a strict JSON object with these five array keys:
        - "reagent_actions": [{"reagent_query": string, "quantity": number, "unit": string, "action_type": "reserve" | "add"}] where "reserve" means the reagent was used, added to the sample or reaction, or taken from stock, and "add" is only for explicitly restocking inventory (e.g. "restocked", "received a new bottle")
        - "variations": [{"text": string}] for deviations from protocol (e.g. "instead of", different volume/time/temp)
        - "notes": [{"text": string}] for observations and measurements (e.g. pH, temperature, appearance)
        - "timers": [{"action": "start" | "stop" | "reset", "label": string or null, "duration_seconds": integer or null}] (controls the active step's preset timer only; never create custom timers; set duration_seconds only to a duration the scientist stated; omit any timer action the scientist said not to do)
        - "metadata_updates": [{"column_query": string, "value_query": string}]
        Return ONLY valid JSON with no prose or markdown fences. Omit nothing stated; invent nothing unstated.
        """
    }

    public static func buildUserPrompt(transcript: String, context: BenchSLMContext) -> String {
        var lines: [String] = []
        if let step = context.stepDescription?.trimmingCharacters(in: .whitespacesAndNewlines), !step.isEmpty {
            lines.append("Active step: \(String(step.prefix(240)))")
        }
        if !context.stepReagentNames.isEmpty {
            lines.append("Step reagents: \(context.stepReagentNames.prefix(12).joined(separator: ", "))")
        }
        if !context.cachedStoredReagentNames.isEmpty {
            lines.append("Inventory reagents: \(context.cachedStoredReagentNames.prefix(20).joined(separator: ", "))")
        }
        if !context.editableMetadataColumns.isEmpty {
            lines.append("Editable metadata columns: \(context.editableMetadataColumns.prefix(12).joined(separator: ", "))")
        }
        lines.append("Scientist utterance: \"\(transcript)\"")
        lines.append("JSON:")
        return lines.joined(separator: "\n")
    }

    public static func extractJSONObjectString(from rawOutput: String) -> String? {
        let trimmed = rawOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let start = trimmed.firstIndex(of: "{"),
              let end = trimmed.lastIndex(of: "}"),
              start <= end else {
            return nil
        }
        return String(trimmed[start...end])
    }

    public static func decodeJSON(_ rawOutput: String) throws -> BenchSLMToolProposal {
        guard let jsonObject = extractJSONObjectString(from: rawOutput),
              let data = jsonObject.data(using: .utf8) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: [], debugDescription: "No JSON object found in SLM output.")
            )
        }
        let decoded = try JSONDecoder().decode(BenchSLMToolProposal.self, from: data)
        return decoded.sanitized()
    }

    public static func encodeJSON(_ proposal: BenchSLMToolProposal) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(proposal.sanitized()),
              let string = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return string
    }
}

public enum BenchSLMNarrationExtractor {
    private static let unitMap: [String: String] = [
        "nanoliters": "nL", "nanoliter": "nL", "nanolitres": "nL", "nanolitre": "nL", "nl": "nL",
        "microliters": "µL", "microliter": "µL", "microlitres": "µL", "microlitre": "µL", "µl": "µL", "μl": "µL", "ul": "µL",
        "milliliters": "mL", "milliliter": "mL", "millilitres": "mL", "millilitre": "mL", "ml": "mL",
        "liters": "L", "liter": "L", "litres": "L", "litre": "L", "l": "L",
        "nanograms": "ng", "nanogram": "ng", "ng": "ng",
        "micrograms": "µg", "microgram": "µg", "µg": "µg", "μg": "µg", "ug": "µg",
        "milligrams": "mg", "milligram": "mg", "mg": "mg",
        "grams": "g", "gram": "g", "g": "g",
        "units": "U", "unit": "U", "u": "U",
    ]

    public static func looksLikeCompoundNarration(_ rawTranscript: String) -> Bool {
        let trimmed = rawTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let lower = trimmed.lowercased()

        if lower.hasPrefix("note:") || lower.hasPrefix("note ") || lower.hasPrefix("variation:") || lower.hasPrefix("variation ") {
            return false
        }

        let clauseCount = splitClauses(trimmed).count
        if clauseCount >= 2 {
            return true
        }
        if lower.contains(" instead of ") || lower.contains(" rather than ") {
            return true
        }
        return false
    }

    public static func extractFallback(transcript: String, context: BenchSLMContext = BenchSLMContext()) -> BenchSLMToolProposal {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return BenchSLMToolProposal() }

        let clauses = splitClauses(trimmed)
        var reagentActions: [BenchSLMReagentActionCall] = []
        var variations: [BenchSLMVariationCall] = []
        var notes: [BenchSLMNoteCall] = []
        var timers: [BenchSLMTimerCall] = []
        var metadataUpdates: [BenchSLMMetadataCall] = []

        for clause in clauses {
            let lower = clause.lowercased()
            var consumed = false

            if let (reagentCall, variationText) = extractReagentAndVariation(from: clause) {
                reagentActions.append(reagentCall)
                if let variationText {
                    variations.append(BenchSLMVariationCall(text: variationText))
                }
                consumed = true
            }

            if !consumed, let timerCall = extractTimer(from: clause, lower: lower) {
                timers.append(timerCall)
                if let label = timerCall.label, !label.isEmpty {
                    notes.append(BenchSLMNoteCall(text: clause))
                }
                consumed = true
            }

            if !consumed {
                let parsed = BenchCommandParser.parse(clause)
                switch parsed {
                case .setMetadata(let col, let val):
                    metadataUpdates.append(BenchSLMMetadataCall(columnQuery: col, valueQuery: val))
                    consumed = true
                case .addVariation(let text):
                    variations.append(BenchSLMVariationCall(text: text))
                    consumed = true
                case .addNote(let text):
                    notes.append(BenchSLMNoteCall(text: text))
                    consumed = true
                case .deductReagent(let qty, let unit, let query):
                    reagentActions.append(BenchSLMReagentActionCall(reagentQuery: query, quantity: qty, unit: unit, actionType: "reserve"))
                    consumed = true
                case .startTimer:
                    timers.append(BenchSLMTimerCall(action: "start", label: nil))
                    consumed = true
                case .stopTimer:
                    timers.append(BenchSLMTimerCall(action: "stop", label: nil))
                    consumed = true
                case .resetTimer:
                    timers.append(BenchSLMTimerCall(action: "reset", label: nil))
                    consumed = true
                default:
                    break
                }
            }

            if !consumed {
                if lower.contains("instead of") || lower.contains("rather than") || lower.contains("substituted") {
                    variations.append(BenchSLMVariationCall(text: clause))
                } else {
                    notes.append(BenchSLMNoteCall(text: clause))
                }
            }
        }

        return BenchSLMToolProposal(
            reagentActions: reagentActions,
            variations: variations,
            notes: notes,
            timers: timers,
            metadataUpdates: metadataUpdates
        ).sanitized()
    }

    public static func clauses(of text: String) -> [String] {
        splitClauses(text)
    }

    private static func splitClauses(_ text: String) -> [String] {
        var normalized = text
        let connectorPattern = #"\s*(?:;|,|\band\s+(?=(?:start(?:ing)?|set(?:ting)?|us(?:ed|ing)|deduct(?:ed|ing)?|reserv(?:ed|ing)|log(?:ging)?|ph\b|temp(?:erature)?\b|incubat))|\bthen\s+)\s*"#
        if let regex = try? NSRegularExpression(pattern: connectorPattern, options: .caseInsensitive) {
            let range = NSRange(normalized.startIndex..., in: normalized)
            normalized = regex.stringByReplacingMatches(in: normalized, options: [], range: range, withTemplate: "\n")
        }
        return normalized
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,;"))) }
            .filter { !$0.isEmpty }
    }

    private static func extractReagentAndVariation(from clause: String) -> (BenchSLMReagentActionCall, String?)? {
        let pattern = #"^(?:i\s+)?(?:used|use|added|add|deduct|deducted|reserve|reserved|took|take|pipetted)\s+(\d+(?:\.\d+)?)\s*([a-zµμ]+)\s+(?:of\s+)?(.+?)(?:\s+(instead of .+|rather than .+))?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let range = NSRange(clause.startIndex..., in: clause)
        guard let match = regex.firstMatch(in: clause, range: range),
              let qtyRange = Range(match.range(at: 1), in: clause),
              let unitRange = Range(match.range(at: 2), in: clause),
              let reagentRange = Range(match.range(at: 3), in: clause),
              let qty = Double(clause[qtyRange]),
              qty > 0 else {
            return nil
        }
        let rawUnit = String(clause[unitRange]).lowercased()
        guard let canonicalUnit = unitMap[rawUnit] else { return nil }
        let reagentQuery = String(clause[reagentRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reagentQuery.isEmpty else { return nil }

        let variationText: String?
        if match.range(at: 4).location != NSNotFound {
            variationText = clause
        } else {
            variationText = nil
        }

        let call = BenchSLMReagentActionCall(
            reagentQuery: reagentQuery,
            quantity: qty,
            unit: canonicalUnit,
            actionType: "reserve"
        )
        return (call, variationText)
    }

    private static func extractTimer(from clause: String, lower: String) -> BenchSLMTimerCall? {
        if let mention = BenchNarrationGuards.timerMention(in: clause), mention.negated {
            return nil
        }
        let spokenDuration = BenchNarrationGuards.durationSeconds(in: clause)
        if lower.contains("pause timer") || lower.contains("stop timer") || lower.contains("pausing timer") || lower.contains("stopping timer") {
            return BenchSLMTimerCall(action: "stop", label: nil)
        }
        if lower.contains("reset timer") || lower.contains("resetting timer") {
            return BenchSLMTimerCall(action: "reset", label: nil)
        }
        let startPattern = #"^(?:start(?:ing)?|begin(?:ning)?|resum(?:e|ing)|run(?:ning)?)\s+(?:the\s+|a\s+)?(?:step\s+)?(?:timer|incubation\b.*)$"#
        if let regex = try? NSRegularExpression(pattern: startPattern, options: .caseInsensitive),
           regex.firstMatch(in: clause, range: NSRange(clause.startIndex..., in: clause)) != nil {
            let label = clause
                .replacingOccurrences(of: #"^(?:start(?:ing)?|begin(?:ning)?|resum(?:e|ing)|run(?:ning)?)\s+(?:the\s+|a\s+)?(?:step\s+)?(?:timer\s*)?"#, with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return BenchSLMTimerCall(action: "start", label: label.isEmpty ? nil : label, durationSeconds: spokenDuration)
        }
        let timedIncubationPattern = #"(?:start(?:ing)?|begin(?:ning)?|incubat(?:e|ing)\s+(?:for\s+)?|run(?:ning)?)\s+(?:a\s+)?\d+(?:\.\d+)?\s*(?:hours?|hrs?|hr|minutes?|mins?|min|seconds?|secs?|sec)\b(.*)$"#
        if let regex = try? NSRegularExpression(pattern: timedIncubationPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: clause, range: NSRange(clause.startIndex..., in: clause)) {
            var label: String?
            if match.range(at: 1).location != NSNotFound, let tailRange = Range(match.range(at: 1), in: clause) {
                let tail = String(clause[tailRange])
                    .replacingOccurrences(of: #"^(?:timer\s*)?(?:for\s*)?"#, with: "", options: [.regularExpression, .caseInsensitive])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !tail.isEmpty {
                    label = tail
                }
            }
            return BenchSLMTimerCall(action: "start", label: label ?? clause, durationSeconds: spokenDuration)
        }
        return nil
    }
}
