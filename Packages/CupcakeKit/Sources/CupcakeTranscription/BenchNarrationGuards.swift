import Foundation

public enum BenchUnitConverter {
    private enum Dimension {
        case volume, mass, count
    }

    private static let scales: [String: (Dimension, Int)] = [
        "nL": (.volume, -9), "µL": (.volume, -6), "mL": (.volume, -3), "L": (.volume, 0),
        "ng": (.mass, -9), "µg": (.mass, -6), "mg": (.mass, -3), "g": (.mass, 0), "kg": (.mass, 3),
        "U": (.count, 0),
    ]

    public static func canonicalUnit(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if scales[trimmed] != nil { return trimmed }
        return BenchCommandParser.normalizeUnit(trimmed)
    }

    public static func convert(_ quantity: Double, from sourceUnit: String, to targetUnit: String) -> Double? {
        let sourceText = sourceUnit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !sourceText.isEmpty && sourceText == targetUnit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            return quantity
        }
        guard let source = canonicalUnit(sourceUnit), let target = canonicalUnit(targetUnit) else { return nil }
        if source == target { return quantity }
        guard let (sourceDimension, sourceExponent) = scales[source],
              let (targetDimension, targetExponent) = scales[target],
              sourceDimension == targetDimension else { return nil }
        let difference = sourceExponent - targetExponent
        let factor = (0..<abs(difference)).reduce(1.0) { value, _ in value * 10 }
        return difference >= 0 ? quantity * factor : quantity / factor
    }
}

public enum BenchNarrationGuards {
    private static let negationPattern = #"\b(?:don't|dont|do not|didn't|didnt|did not|doesn't|does not|not|never|no need to|without|won't|wont|will not|shouldn't|should not|hold off(?: on)?|skip(?:ped|ping)?|avoid)\b"#
    private static let restockPattern = #"\b(?:restock(?:ed|ing)?|replenish(?:ed|ing)?|refill(?:ed|ing)?|top(?:ped)? up|received|new (?:bottle|lot|batch|stock)|add(?:ed)? (?:it |them )?(?:back )?to (?:the )?(?:stock|inventory))\b"#
    private static let timerContextPattern = #"\b(?:timer|countdown|incubat\w*)\b"#
    private static let durationPattern = #"\b(\d+(?:\.\d+)?|[a-z]+(?:-[a-z]+)?)\s*-?\s*(hours?|hrs?|hr|minutes?|mins?|min|seconds?|secs?|sec)\b"#
    private static let actionPatterns: [(action: String, pattern: String)] = [
        ("stop", #"\b(?:stop(?:ping|ped)?|paus(?:e|ing|ed)|halt(?:ing|ed)?)\b"#),
        ("reset", #"\b(?:reset(?:ting)?|restart(?:ing|ed)?)\b"#),
        ("start", #"\b(?:start(?:ing|ed)?|begin(?:ning)?|began|resum(?:e|ing|ed)|run(?:ning)?|incubat(?:e|ing|ed))\b"#),
    ]

    public struct TimerMention: Equatable, Sendable {
        public let action: String
        public let negated: Bool
        public let durationSeconds: Int?
    }

    public static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2019}", with: "'").lowercased()
    }

    public static func isExplicitRestock(_ transcript: String) -> Bool {
        firstMatch(restockPattern, in: normalized(transcript)) != nil
    }

    public static func isNegated(_ clause: String) -> Bool {
        firstMatch(negationPattern, in: normalized(clause)) != nil
    }

    public static func timerMention(in clause: String) -> TimerMention? {
        let lower = normalized(clause)
        let duration = durationSeconds(in: lower)
        guard firstMatch(timerContextPattern, in: lower) != nil || duration != nil else { return nil }
        var best: (action: String, location: Int)?
        for entry in actionPatterns {
            if let range = firstMatch(entry.pattern, in: lower), best == nil || range.location < best!.location {
                best = (entry.action, range.location)
            }
        }
        guard let best else { return nil }
        let negationRange = firstMatch(negationPattern, in: lower)
        let negated = negationRange.map { $0.location < best.location } ?? false
        return TimerMention(action: best.action, negated: negated, durationSeconds: best.action == "start" ? duration : nil)
    }

    public static func durationSeconds(in text: String) -> Int? {
        let lower = normalized(text)
        guard let regex = try? NSRegularExpression(pattern: durationPattern, options: []) else { return nil }
        for match in regex.matches(in: lower, range: NSRange(lower.startIndex..., in: lower)) {
            guard let numberRange = Range(match.range(at: 1), in: lower),
                  let unitRange = Range(match.range(at: 2), in: lower) else { continue }
            let token = String(lower[numberRange])
            let value: Double?
            if token == "a" || token == "an" {
                value = 1
            } else {
                value = BenchCommandParser.parseNumberToken(token)
            }
            guard let value, value > 0 else { continue }
            let unit = lower[unitRange]
            let multiplier: Double
            if unit.hasPrefix("h") {
                multiplier = 3600
            } else if unit.hasPrefix("m") {
                multiplier = 60
            } else {
                multiplier = 1
            }
            return Int((value * multiplier).rounded())
        }
        return nil
    }

    public static func timerMentions(in transcript: String) -> [TimerMention] {
        BenchSLMNarrationExtractor.clauses(of: transcript).compactMap { timerMention(in: $0) }
    }

    public static func apply(to proposal: BenchSLMToolProposal, transcript: String) -> BenchSLMToolProposal {
        let restock = isExplicitRestock(transcript)
        let reagentActions = proposal.reagentActions.map { call in
            call.actionType == "add" && !restock
                ? BenchSLMReagentActionCall(reagentQuery: call.reagentQuery, quantity: call.quantity, unit: call.unit, actionType: "reserve")
                : call
        }
        let mentions = timerMentions(in: transcript)
        let affirmed = Set(mentions.filter { !$0.negated }.map(\.action))
        let negated = Set(mentions.filter(\.negated).map(\.action))
        let spokenStartDuration = mentions.first { $0.action == "start" && !$0.negated && $0.durationSeconds != nil }?.durationSeconds
        let timers = proposal.timers.compactMap { call -> BenchSLMTimerCall? in
            if negated.contains(call.action) && !affirmed.contains(call.action) { return nil }
            guard call.action == "start" else { return call }
            return BenchSLMTimerCall(action: call.action, label: call.label, durationSeconds: call.durationSeconds ?? spokenStartDuration)
        }
        return BenchSLMToolProposal(
            reagentActions: reagentActions,
            variations: proposal.variations,
            notes: proposal.notes,
            timers: timers,
            metadataUpdates: proposal.metadataUpdates
        )
    }

    private static func firstMatch(_ pattern: String, in text: String) -> NSRange? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))?.range
    }
}
