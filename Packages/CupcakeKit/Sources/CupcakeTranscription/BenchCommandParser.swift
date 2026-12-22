import Foundation

public enum BenchCommandParser {
    private static let numberWords: [String: Double] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
        "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15,
        "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19,
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60,
        "seventy": 70, "eighty": 80, "ninety": 90, "hundred": 100, "half": 0.5,
    ]

    private static let unitAliases: [(patterns: [String], canonical: String)] = [
        (["nanoliters", "nanoliter", "nanolitres", "nanolitre", "nl"], "nL"),
        (["microliters", "microliter", "microlitres", "microlitre", "µl", "μl", "ul"], "µL"),
        (["milliliters", "milliliter", "millilitres", "millilitre", "ml"], "mL"),
        (["liters", "liter", "litres", "litre", "l"], "L"),
        (["nanograms", "nanogram", "ng"], "ng"),
        (["micrograms", "microgram", "µg", "μg", "ug"], "µg"),
        (["milligrams", "milligram", "mg"], "mg"),
        (["kilograms", "kilogram", "kg"], "kg"),
        (["grams", "gram", "g"], "g"),
        (["nanomolar", "nm"], "nM"),
        (["micromolar", "µm", "μm", "um"], "µM"),
        (["millimolar", "mm"], "mM"),
        (["molar", "m"], "M"),
        (["units", "unit", "u"], "U"),
    ]

    public static func parse(_ rawTranscript: String) -> BenchCommand {
        let trimmed = rawTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .unknown(transcript: "") }

        let cleaned = stripTrailingPunctuation(trimmed)
        let lower = cleaned.lowercased()

        if let safety = parseSafety(lower) { return safety }
        if let checklist = parseChecklistAndFocus(cleaned, lower: lower) { return checklist }
        if let nav = parseNavigation(lower) { return nav }
        if let timer = parseTimer(lower) { return timer }
        if let media = parseMedia(lower) { return media }
        if let noteOrVar = parseNoteOrVariation(cleaned, lower: lower) { return noteOrVar }
        if let molarity = parseMolarity(cleaned, lower: lower) { return molarity }
        if let deduction = parseReagentDeduction(cleaned, lower: lower) { return deduction }
        if let metadata = parseMetadataEdit(cleaned, lower: lower) { return metadata }

        return .unknown(transcript: trimmed)
    }

    private static func stripTrailingPunctuation(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = result.last, [".", "!", "?", ",", ";"].contains(last) {
            result.removeLast()
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseSafety(_ lower: String) -> BenchCommand? {
        if ["confirm", "yes", "yes confirm", "confirm that", "approve", "proceed", "ok confirm", "okay confirm"].contains(lower) {
            return .confirm
        }
        if ["cancel", "abort", "never mind", "nevermind", "no cancel", "stop that", "dismiss"].contains(lower) {
            return .cancel
        }
        if ["undo", "undo last", "undo that", "revert last", "revert"].contains(lower) {
            return .undoLast
        }
        return nil
    }

    private static func parseChecklistAndFocus(_ original: String, lower: String) -> BenchCommand? {
        if ["focus mode", "toggle focus mode"].contains(lower) {
            return .toggleFocusMode(enabled: nil)
        }
        if ["enter focus mode", "enable focus mode", "start focus mode", "turn on focus mode"].contains(lower) {
            return .toggleFocusMode(enabled: true)
        }
        if ["exit focus mode", "disable focus mode", "leave focus mode", "turn off focus mode", "stop focus mode"].contains(lower) {
            return .toggleFocusMode(enabled: false)
        }
        if ["check off step", "check off this step", "mark step done", "mark this step done", "step done", "complete step", "finish step", "check step"].contains(lower) {
            return .toggleStepComplete(completed: true)
        }
        if ["uncheck step", "uncheck this step", "mark step not done", "mark this step not done", "uncomplete step", "undo step check"].contains(lower) {
            return .toggleStepComplete(completed: false)
        }
        if ["toggle step", "toggle step checklist", "toggle step done"].contains(lower) {
            return .toggleStepComplete(completed: nil)
        }
        if ["mark reagent done", "mark next reagent done", "check off reagent", "check off next reagent", "reagent done", "next reagent done", "check reagent"].contains(lower) {
            return .markReagentDone(reagentQuery: nil)
        }
        let markPattern = #"^(?:mark|check\s+off|check)\s+(?:reagent\s+)?(.+?)\s+(?:done|complete|completed|checked)$"#
        if let regex = try? NSRegularExpression(pattern: markPattern, options: .caseInsensitive) {
            let range = NSRange(original.startIndex..., in: original)
            if let match = regex.firstMatch(in: original, range: range),
               let queryRange = Range(match.range(at: 1), in: original) {
                let query = String(original[queryRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !query.isEmpty, !isStepPhrase(query.lowercased()) {
                    return .markReagentDone(reagentQuery: query)
                }
            }
        }
        for prefix in ["check off reagent ", "check off "] {
            if lower.hasPrefix(prefix) {
                let query = String(original.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !query.isEmpty,
                   !isStepPhrase(query.lowercased()),
                   !["reagent", "next reagent"].contains(query.lowercased()) {
                    return .markReagentDone(reagentQuery: query)
                }
            }
        }
        return nil
    }

    private static func isStepPhrase(_ lower: String) -> Bool {
        if ["step", "this step", "the step", "current step", "next step", "previous step", "last step", "prior step"].contains(lower) {
            return true
        }
        for prefix in ["step ", "the step ", "step number "] where lower.hasPrefix(prefix) {
            let remainder = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !remainder.isEmpty, parseNumberToken(remainder) != nil {
                return true
            }
        }
        return false
    }

    private static func parseNavigation(_ lower: String) -> BenchCommand? {
        if ["next step", "next", "advance", "advance step", "forward", "move to next step"].contains(lower) {
            return .nextStep
        }
        if ["previous step", "previous", "back", "go back", "last step", "prior step"].contains(lower) {
            return .previousStep
        }
        if ["read step", "read this step", "read instructions", "repeat step", "what is this step", "read current step"].contains(lower) {
            return .readStep
        }
        if ["read reagents", "list reagents", "what reagents", "reagents for this step", "read step reagents"].contains(lower) {
            return .readReagents
        }
        let stepPrefixes = ["go to step ", "jump to step ", "skip to step ", "open step ", "step "]
        for prefix in stepPrefixes where lower.hasPrefix(prefix) {
            let remainder = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            if let number = parseNumberToken(remainder), number >= 1 {
                return .goToStep(Int(number))
            }
        }
        return nil
    }

    private static func parseTimer(_ lower: String) -> BenchCommand? {
        if ["start timer", "start the timer", "start step timer", "resume timer", "resume the timer", "continue timer", "begin timer"].contains(lower) {
            return .startTimer
        }
        if ["stop timer", "stop the timer", "stop step timer", "pause timer", "pause the timer", "pause step timer", "hold timer"].contains(lower) {
            return .stopTimer
        }
        if ["reset timer", "reset the timer", "reset step timer", "restart timer", "clear timer"].contains(lower) {
            return .resetTimer
        }
        return nil
    }

    private static func parseMedia(_ lower: String) -> BenchCommand? {
        if ["take photo", "take a photo", "take picture", "take a picture", "capture photo", "snap photo", "camera"].contains(lower) {
            return .takePhoto
        }
        if ["record audio", "record voice", "record voice note", "start audio note", "voice memo"].contains(lower) {
            return .recordAudio
        }
        if ["start ocr stream", "ocr stream", "record display", "stream display", "log display", "start display stream"].contains(lower) {
            return .openOCRStream(kind: nil)
        }
        for prefix in ["start ocr stream ", "record display ", "stream display ", "record ", "stream "] {
            if lower.hasPrefix(prefix) {
                let kind = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if ["balance", "scale", "ph", "ph meter", "temperature", "temp", "incubator", "nanodrop", "od", "od600"].contains(kind) {
                    return .openOCRStream(kind: kind)
                }
            }
        }
        if ["log sensor", "log sensor reading", "save sensor", "save sensor reading", "capture sensor", "record sensor reading"].contains(lower) {
            return .logSensorReading
        }
        if ["connect sensor", "connect sensors", "bluetooth sensor", "bluetooth sensors", "ble sensor", "ble sensors", "open sensors", "open ble sensors"].contains(lower) {
            return .connectSensor(kind: nil)
        }
        for prefix in ["connect ", "pair "] {
            if lower.hasPrefix(prefix) {
                let target = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if ["balance", "scale", "ph", "ph meter", "ph probe", "probe", "thermometer", "temperature probe", "pipette", "sensor"].contains(target) {
                    return .connectSensor(kind: target)
                }
            }
        }
        if ["read display", "scan display", "read instrument", "read screen", "ocr", "scan readout"].contains(lower) {
            return .readDisplay(kind: nil)
        }
        for prefix in ["read ", "scan "] {
            if lower.hasPrefix(prefix) {
                let kind = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if ["balance", "the balance", "scale", "the scale", "ph", "ph meter", "the ph", "temperature", "the temperature", "temp", "incubator", "the incubator", "nanodrop", "od", "od600", "display"].contains(kind) {
                    let cleanedKind = kind.replacingOccurrences(of: "the ", with: "")
                    return .readDisplay(kind: cleanedKind == "display" ? nil : cleanedKind)
                }
            }
        }
        return nil
    }

    private static func parseNoteOrVariation(_ original: String, lower: String) -> BenchCommand? {
        let variationPrefixes = ["variation:", "variation ", "add variation:", "add variation ", "log variation:", "log variation ", "deviation:", "deviation "]
        for prefix in variationPrefixes where lower.hasPrefix(prefix) {
            let content = String(original.dropFirst(prefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: " :-"))
            if !content.isEmpty {
                return .addVariation(text: content)
            }
        }
        let notePrefixes = ["note:", "note ", "add note:", "add note ", "log note:", "log note ", "log:", "annotation:", "annotation "]
        for prefix in notePrefixes where lower.hasPrefix(prefix) {
            let content = String(original.dropFirst(prefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: " :-"))
            if !content.isEmpty {
                return .addNote(text: content)
            }
        }
        return nil
    }

    private static func parseMolarity(_ original: String, lower: String) -> BenchCommand? {
        guard lower.hasPrefix("molarity ") || lower.hasPrefix("calculate molarity ") || lower.hasPrefix("compute molarity ") else {
            return nil
        }
        let body: String
        if lower.hasPrefix("calculate molarity ") {
            body = String(original.dropFirst("calculate molarity ".count))
        } else if lower.hasPrefix("compute molarity ") {
            body = String(original.dropFirst("compute molarity ".count))
        } else {
            body = String(original.dropFirst("molarity ".count))
        }

        let pattern = #"^([a-z0-9.]+)\s+([a-zµμ]+)\s+(?:of\s+)?(.+?)\s+in\s+([a-z0-9.]+)\s+([a-zµμ]+)$"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
            let range = NSRange(body.startIndex..., in: body)
            if let match = regex.firstMatch(in: body, range: range),
               let concRange = Range(match.range(at: 1), in: body),
               let concUnitRange = Range(match.range(at: 2), in: body),
               let reagentRange = Range(match.range(at: 3), in: body),
               let volRange = Range(match.range(at: 4), in: body),
               let volUnitRange = Range(match.range(at: 5), in: body),
               let conc = parseNumberToken(String(body[concRange])),
               let vol = parseNumberToken(String(body[volRange])),
               let concUnit = normalizeUnit(String(body[concUnitRange])),
               let volUnit = normalizeUnit(String(body[volUnitRange])) {
                let reagent = String(body[reagentRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !reagent.isEmpty {
                    return .calculateMolarity(
                        concentration: conc,
                        concentrationUnit: concUnit,
                        volume: vol,
                        volumeUnit: volUnit,
                        reagentQuery: reagent
                    )
                }
            }
        }

        let altPattern = #"^([a-z0-9.]+)\s+([a-zµμ]+)\s+in\s+([a-z0-9.]+)\s+([a-zµμ]+)(?:\s+(?:of\s+)?(.+))?$"#
        if let regex = try? NSRegularExpression(pattern: altPattern, options: .caseInsensitive) {
            let range = NSRange(body.startIndex..., in: body)
            if let match = regex.firstMatch(in: body, range: range),
               let concRange = Range(match.range(at: 1), in: body),
               let concUnitRange = Range(match.range(at: 2), in: body),
               let volRange = Range(match.range(at: 3), in: body),
               let volUnitRange = Range(match.range(at: 4), in: body),
               let conc = parseNumberToken(String(body[concRange])),
               let vol = parseNumberToken(String(body[volRange])),
               let concUnit = normalizeUnit(String(body[concUnitRange])),
               let volUnit = normalizeUnit(String(body[volUnitRange])) {
                let reagent: String
                if match.range(at: 5).location != NSNotFound, let rRange = Range(match.range(at: 5), in: body) {
                    reagent = String(body[rRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    reagent = ""
                }
                return .calculateMolarity(
                    concentration: conc,
                    concentrationUnit: concUnit,
                    volume: vol,
                    volumeUnit: volUnit,
                    reagentQuery: reagent
                )
            }
        }
        return nil
    }

    private static func parseReagentDeduction(_ original: String, lower: String) -> BenchCommand? {
        let pattern = #"^(?:used|use|deduct|deducted|reserve|reserved|took|take|consume|consumed)\s+([a-z0-9.]+)\s+([a-zµμ]+)\s+(?:of\s+)?(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let range = NSRange(original.startIndex..., in: original)
        guard let match = regex.firstMatch(in: original, range: range),
              let qtyRange = Range(match.range(at: 1), in: original),
              let unitRange = Range(match.range(at: 2), in: original),
              let reagentRange = Range(match.range(at: 3), in: original),
              let quantity = parseNumberToken(String(original[qtyRange])),
              quantity > 0,
              let unit = normalizeUnit(String(original[unitRange])) else {
            return nil
        }
        let reagent = String(original[reagentRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reagent.isEmpty else { return nil }
        return .deductReagent(quantity: quantity, unit: unit, reagentQuery: reagent)
    }

    private static func parseMetadataEdit(_ original: String, lower: String) -> BenchCommand? {
        let pattern = #"^(?:set|update|change)\s+(?:metadata\s+)?(.+?)\s+to\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let range = NSRange(original.startIndex..., in: original)
        guard let match = regex.firstMatch(in: original, range: range),
              let colRange = Range(match.range(at: 1), in: original),
              let valRange = Range(match.range(at: 2), in: original) else {
            return nil
        }
        let col = String(original[colRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        let val = String(original[valRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !col.isEmpty, !val.isEmpty else { return nil }
        return .setMetadata(columnQuery: col, valueQuery: val)
    }

    public static func parseNumberToken(_ raw: String) -> Double? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let direct = Double(cleaned) {
            return direct
        }
        if let word = numberWords[cleaned] {
            return word
        }
        let parts = cleaned.split(whereSeparator: { $0 == "-" || $0 == " " }).map(String.init)
        if parts.count == 2, let first = numberWords[parts[0]], let second = numberWords[parts[1]] {
            if second == 100 {
                return first * 100
            }
            return first + second
        }
        return nil
    }

    public static func normalizeUnit(_ raw: String) -> String? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for entry in unitAliases {
            if entry.patterns.contains(cleaned) {
                return entry.canonical
            }
        }
        return nil
    }
}
