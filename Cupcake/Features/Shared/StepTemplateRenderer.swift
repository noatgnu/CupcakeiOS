import CupcakeModels
import Foundation

enum StepTemplateRenderer {
    static func render(
        stepDescription: String,
        reagents: [(stepReagent: CachedStepReagent, reagent: CachedReagent)],
        scalingFactor: Double = 1.0
    ) -> String {
        guard !stepDescription.isEmpty, !reagents.isEmpty else { return stepDescription }
        var result = stepDescription
        for entry in reagents {
            guard let id = entry.stepReagent.serverID else { continue }
            let baseQuantity = formatQuantity(entry.stepReagent.quantity)
            let scaledValue = entry.stepReagent.scalable
                ? entry.stepReagent.quantity * entry.stepReagent.scalableFactor * scalingFactor
                : entry.stepReagent.quantity
            let scaledQuantity = formatQuantity(scaledValue)
            let reagentName = escapeHTML(entry.reagent.name)
            let reagentUnit = escapeHTML(entry.reagent.unit)

            result = result.replacingOccurrences(
                of: "%\(id).quantity%",
                with: styledSpan(baseQuantity, background: "#cfe2ff", foreground: "#052c65")
            )
            result = result.replacingOccurrences(
                of: "%\(id).scaled_quantity%",
                with: styledSpan(scaledQuantity, background: "#f8d7da", foreground: "#58151c")
            )
            result = result.replacingOccurrences(
                of: "%\(id).name%",
                with: styledSpan(reagentName, background: "#cff4fc", foreground: "#055160")
            )
            result = result.replacingOccurrences(
                of: "%\(id).unit%",
                with: styledSpan(reagentUnit, background: "#fff3cd", foreground: "#664d03")
            )
        }
        return result
    }

    static func renderPlainText(
        stepDescription: String,
        reagents: [(stepReagent: CachedStepReagent, reagent: CachedReagent)],
        scalingFactor: Double = 1.0
    ) -> String {
        var result = stepDescription
        for entry in reagents {
            guard let id = entry.stepReagent.serverID else { continue }
            let baseQuantity = formatQuantity(entry.stepReagent.quantity)
            let scaledValue = entry.stepReagent.scalable
                ? entry.stepReagent.quantity * entry.stepReagent.scalableFactor * scalingFactor
                : entry.stepReagent.quantity
            let scaledQuantity = formatQuantity(scaledValue)
            result = result.replacingOccurrences(of: "%\(id).quantity%", with: baseQuantity)
            result = result.replacingOccurrences(of: "%\(id).scaled_quantity%", with: scaledQuantity)
            result = result.replacingOccurrences(of: "%\(id).name%", with: entry.reagent.name)
            result = result.replacingOccurrences(of: "%\(id).unit%", with: entry.reagent.unit)
        }
        return HTMLText.lightweightPlainText(from: result)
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
