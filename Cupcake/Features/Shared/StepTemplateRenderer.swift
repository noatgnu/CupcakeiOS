import CupcakeModels
import Foundation

enum StepTemplateRenderer {
    static func render(
        stepDescription: String,
        reagents: [(stepReagent: CachedStepReagent, reagent: CachedReagent)],
        scalingFactor: Double = 1.0
    ) -> String {
        guard !stepDescription.isEmpty else { return stepDescription }
        var result = stepDescription
        for entry in reagents {
            let ids = tokenIdentifiers(for: entry.stepReagent)
            let baseQuantity = formatQuantity(entry.stepReagent.quantity)
            let scaledValue = entry.stepReagent.scalable
                ? entry.stepReagent.quantity * entry.stepReagent.scalableFactor * scalingFactor
                : entry.stepReagent.quantity
            let scaledQuantity = formatQuantity(scaledValue)
            let reagentName = escapeHTML(entry.reagent.name)
            let reagentUnit = escapeHTML(entry.reagent.unit)

            for id in ids {
                result = result.replacingOccurrences(
                    of: "%\(id).quantity%",
                    with: styledSpan(baseQuantity, background: "#cfe2ff", foreground: "#052c65"),
                    options: .caseInsensitive
                )
                result = result.replacingOccurrences(
                    of: "%\(id).scaled_quantity%",
                    with: styledSpan(scaledQuantity, background: "#f8d7da", foreground: "#58151c"),
                    options: .caseInsensitive
                )
                result = result.replacingOccurrences(
                    of: "%\(id).name%",
                    with: styledSpan(reagentName, background: "#cff4fc", foreground: "#055160"),
                    options: .caseInsensitive
                )
                result = result.replacingOccurrences(
                    of: "%\(id).unit%",
                    with: styledSpan(reagentUnit, background: "#fff3cd", foreground: "#664d03"),
                    options: .caseInsensitive
                )
            }
        }
        return replacingUnresolvedTokens(
            in: result,
            with: styledSpan(missingReagentLabel, background: "#e2e3e5", foreground: "#41464b")
        )
    }

    static let missingReagentLabel = "Missing reagent"

    private static let unresolvedTokenPattern = "%(?:[0-9]+|[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\\.(?:scaled_quantity|quantity|name|unit)%"

    static func hasUnresolvedTokens(stepDescription: String, reagents: [(stepReagent: CachedStepReagent, reagent: CachedReagent)]) -> Bool {
        substitutedPlainText(stepDescription: stepDescription, reagents: reagents, scalingFactor: 1.0)
            .range(of: unresolvedTokenPattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func unresolvedTokenServerIDs(stepDescription: String, reagents: [(stepReagent: CachedStepReagent, reagent: CachedReagent)]) -> [Int64] {
        let substituted = substitutedPlainText(stepDescription: stepDescription, reagents: reagents, scalingFactor: 1.0)
        guard let regex = try? NSRegularExpression(pattern: "%([0-9]+)\\.(?:scaled_quantity|quantity|name|unit)%", options: [.caseInsensitive]) else { return [] }
        let range = NSRange(substituted.startIndex..., in: substituted)
        var ids: [Int64] = []
        for match in regex.matches(in: substituted, range: range) {
            guard let idRange = Range(match.range(at: 1), in: substituted), let id = Int64(substituted[idRange]), !ids.contains(id) else { continue }
            ids.append(id)
        }
        return ids
    }

    private static func replacingUnresolvedTokens(in text: String, with replacement: String) -> String {
        text.replacingOccurrences(
            of: unresolvedTokenPattern,
            with: NSRegularExpression.escapedTemplate(for: replacement),
            options: [.regularExpression, .caseInsensitive]
        )
    }

    static func renderPlainText(
        stepDescription: String,
        reagents: [(stepReagent: CachedStepReagent, reagent: CachedReagent)],
        scalingFactor: Double = 1.0
    ) -> String {
        let substituted = substitutedPlainText(stepDescription: stepDescription, reagents: reagents, scalingFactor: scalingFactor)
        return HTMLText.lightweightPlainText(from: replacingUnresolvedTokens(in: substituted, with: "[\(missingReagentLabel.lowercased())]"))
    }

    private static func substitutedPlainText(
        stepDescription: String,
        reagents: [(stepReagent: CachedStepReagent, reagent: CachedReagent)],
        scalingFactor: Double
    ) -> String {
        var result = stepDescription
        for entry in reagents {
            let ids = tokenIdentifiers(for: entry.stepReagent)
            let baseQuantity = formatQuantity(entry.stepReagent.quantity)
            let scaledValue = entry.stepReagent.scalable
                ? entry.stepReagent.quantity * entry.stepReagent.scalableFactor * scalingFactor
                : entry.stepReagent.quantity
            let scaledQuantity = formatQuantity(scaledValue)
            for id in ids {
                result = result.replacingOccurrences(of: "%\(id).quantity%", with: baseQuantity, options: .caseInsensitive)
                result = result.replacingOccurrences(of: "%\(id).scaled_quantity%", with: scaledQuantity, options: .caseInsensitive)
                result = result.replacingOccurrences(of: "%\(id).name%", with: entry.reagent.name, options: .caseInsensitive)
                result = result.replacingOccurrences(of: "%\(id).unit%", with: entry.reagent.unit, options: .caseInsensitive)
            }
        }
        return result
    }

    private static func tokenIdentifiers(for stepReagent: CachedStepReagent) -> [String] {
        var ids: [String] = []
        if let serverID = stepReagent.serverID {
            ids.append(String(serverID))
        }
        ids.append(stepReagent.clientID.uuidString.lowercased())
        return ids
    }

    static func formatQuantity(_ value: Double) -> String {
        if value.rounded() == value {
            return String(Int64(value))
        }
        return String(format: "%.4f", value)
            .replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\.$", with: "", options: .regularExpression)
    }

    private static func styledSpan(_ content: String, background: String, foreground: String) -> String {
        "<span style=\"background-color:\(background);color:\(foreground);font-weight:600;\">&nbsp;\(content)&nbsp;</span>"
    }

    private static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
