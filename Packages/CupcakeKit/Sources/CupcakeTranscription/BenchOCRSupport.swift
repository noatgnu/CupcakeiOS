import Foundation

public struct BenchOCRROI: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var label: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(
        id: UUID = UUID(),
        label: String,
        x: Double,
        y: Double,
        width: Double,
        height: Double
    ) {
        self.id = id
        self.label = label
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public func clamped() -> BenchOCRROI {
        let clampedWidth = min(max(width, 0.08), 1.0)
        let clampedHeight = min(max(height, 0.08), 1.0)
        let clampedX = min(max(x, 0.0), 1.0 - clampedWidth)
        let clampedY = min(max(y, 0.0), 1.0 - clampedHeight)
        return BenchOCRROI(
            id: id,
            label: label,
            x: clampedX,
            y: clampedY,
            width: clampedWidth,
            height: clampedHeight
        )
    }
}

public enum BenchOCRInstrumentPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case general
    case balance
    case phMeter
    case incubator
    case spectrophotometer

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .general: return "Single Display"
        case .balance: return "Balance"
        case .phMeter: return "pH + Temp"
        case .incubator: return "Incubator"
        case .spectrophotometer: return "Spectrophotometer / OD"
        }
    }

    public var defaultROIs: [BenchOCRROI] {
        switch self {
        case .general:
            return [
                BenchOCRROI(label: "Display", x: 0.12, y: 0.28, width: 0.76, height: 0.44),
            ]
        case .balance:
            return [
                BenchOCRROI(label: "Mass", x: 0.10, y: 0.26, width: 0.80, height: 0.48),
            ]
        case .phMeter:
            return [
                BenchOCRROI(label: "pH", x: 0.10, y: 0.18, width: 0.80, height: 0.34),
                BenchOCRROI(label: "Temp", x: 0.10, y: 0.56, width: 0.80, height: 0.28),
            ]
        case .incubator:
            return [
                BenchOCRROI(label: "Temp", x: 0.10, y: 0.20, width: 0.80, height: 0.34),
                BenchOCRROI(label: "CO2", x: 0.10, y: 0.58, width: 0.80, height: 0.26),
            ]
        case .spectrophotometer:
            return [
                BenchOCRROI(label: "OD600", x: 0.08, y: 0.20, width: 0.84, height: 0.32),
                BenchOCRROI(label: "Conc", x: 0.08, y: 0.56, width: 0.84, height: 0.30),
            ]
        }
    }

    public static func fromQuery(_ query: String?) -> BenchOCRInstrumentPreset {
        guard let normalized = query?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !normalized.isEmpty else {
            return .general
        }
        if normalized.contains("balance") || normalized.contains("scale") || normalized.contains("mass") || normalized.contains("weight") {
            return .balance
        }
        if normalized.contains("ph") {
            return .phMeter
        }
        if normalized.contains("temp") || normalized.contains("incubat") || normalized.contains("co2") || normalized.contains("heat") {
            return .incubator
        }
        if normalized.contains("od") || normalized.contains("nano") || normalized.contains("spectro") || normalized.contains("abs") {
            return .spectrophotometer
        }
        return .general
    }
}

public enum BenchOCRRecordingMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case standardVideo
    case timeLapse

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .standardVideo: return "Standard Video"
        case .timeLapse: return "Time-Lapse"
        }
    }

    public var noteValue: String {
        switch self {
        case .standardVideo: return "standard"
        case .timeLapse: return "timelapse"
        }
    }

    public var suggestedIntervals: [Double] {
        switch self {
        case .standardVideo: return [1, 2, 5, 10]
        case .timeLapse: return [10, 30, 60]
        }
    }
}

public enum BenchOCREmitMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case everyInterval
    case onChangeOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .everyInterval: return "Every Interval"
        case .onChangeOnly: return "On Change Only"
        }
    }

    public var noteValue: String {
        switch self {
        case .everyInterval: return "every_interval"
        case .onChangeOnly: return "on_change"
        }
    }
}

public enum BenchOCRCaptureQuality: String, CaseIterable, Identifiable, Codable, Sendable {
    case standard
    case high
    case maximum

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .standard: return "Standard (720p)"
        case .high: return "High (1080p)"
        case .maximum: return "Maximum"
        }
    }
}

public struct BenchOCRReading: Equatable, Codable, Sendable {
    public let roiLabel: String
    public let rawText: String
    public let value: Double?
    public let formattedValue: String
    public let unit: String?
    public let confidence: Float
    public let sharpnessScore: Float
    public let isBlurry: Bool

    public init(
        roiLabel: String,
        rawText: String,
        value: Double?,
        formattedValue: String,
        unit: String?,
        confidence: Float,
        sharpnessScore: Float = 100.0,
        isBlurry: Bool = false
    ) {
        self.roiLabel = roiLabel
        self.rawText = rawText
        self.value = value
        self.formattedValue = formattedValue
        self.unit = unit
        self.confidence = confidence
        self.sharpnessScore = sharpnessScore
        self.isBlurry = isBlurry
    }

    public var displayString: String {
        if formattedValue.isEmpty {
            return rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let unit, !unit.isEmpty else {
            return formattedValue
        }
        if unit == "OD600" || unit == "OD" {
            return "\(unit) \(formattedValue)"
        }
        return "\(formattedValue) \(unit)"
    }
}

public enum BenchOCRParser {
    private static let unitSpecs: [(pattern: String, canonical: String)] = [
        ("% co2", "% CO2"),
        ("%co2", "% CO2"),
        ("% c02", "% CO2"),
        ("%c02", "% CO2"),
        ("% o2", "% O2"),
        ("%o2", "% O2"),
        ("% 02", "% O2"),
        ("%02", "% O2"),
        ("ng/ul", "ng/µL"),
        ("ng/µl", "ng/µL"),
        ("ng/μl", "ng/µL"),
        ("ug/ml", "µg/mL"),
        ("µg/ml", "µg/mL"),
        ("μg/ml", "µg/mL"),
        ("mg/ml", "mg/mL"),
        ("od600", "OD600"),
        ("mbar", "mbar"),
        ("kpa", "kPa"),
        ("bar", "bar"),
        ("rpm", "rpm"),
        ("ph", "pH"),
        ("mv", "mV"),
        ("ul", "µL"),
        ("µl", "µL"),
        ("μl", "µL"),
        ("ml", "mL"),
        ("nl", "nL"),
        ("ug", "µg"),
        ("µg", "µg"),
        ("μg", "µg"),
        ("mg", "mg"),
        ("ng", "ng"),
        ("kg", "kg"),
        ("°c", "°C"),
        ("ºc", "°C"),
        ("oc", "°C"),
        ("°f", "°F"),
        ("ºf", "°F"),
        ("of", "°F"),
        ("°%", "°"),
        ("º%", "°"),
        ("°", "°"),
        ("º", "°"),
        ("od", "OD"),
        ("%", "%"),
        ("g", "g"),
        ("l", "L"),
        ("c", "°C"),
        ("f", "°F"),
        ("k", "K"),
    ]

    public static func repairNumericToken(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let hasNumericSignal = trimmed.contains { $0.isNumber || $0 == "." || $0 == "," }
        guard hasNumericSignal else { return trimmed }

        var output = ""
        for char in trimmed {
            switch char {
            case "O", "o", "D", "Q":
                output.append("0")
            case "I", "l", "|":
                output.append("1")
            case "S", "s":
                output.append("5")
            case "B":
                output.append("8")
            case ",":
                output.append(".")
            default:
                output.append(char)
            }
        }
        return output
    }

    public static func normalizeUnit(_ raw: String) -> String? {
        let collapsed = raw
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":")))
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .lowercased()
        guard !collapsed.isEmpty else { return nil }
        for spec in unitSpecs {
            if collapsed == spec.pattern {
                return spec.canonical
            }
        }
        return nil
    }

    private static let homoglyphMap: [Character: Character] = [
        "\u{0440}": "p", "\u{0420}": "P",
        "\u{0441}": "c", "\u{0421}": "C",
        "\u{043D}": "h", "\u{041D}": "H",
        "\u{043E}": "o", "\u{041E}": "O",
        "\u{0430}": "a", "\u{0410}": "A",
        "\u{0435}": "e", "\u{0415}": "E",
        "\u{043A}": "k", "\u{041A}": "K",
        "\u{043C}": "m", "\u{041C}": "M",
        "\u{0442}": "t", "\u{0422}": "T",
        "\u{0397}": "H", "\u{03A1}": "P",
        "\u{039F}": "O", "\u{03BF}": "o",
        "\u{039A}": "K", "\u{039C}": "M",
    ]

    public static func normalizeHomoglyphs(_ text: String) -> String {
        String(text.map { homoglyphMap[$0] ?? $0 })
    }

    public static func parse(
        rawText: String,
        roiLabel: String = "",
        confidence: Float = 1.0,
        sharpnessScore: Float = 100.0,
        isBlurry: Bool = false
    ) -> BenchOCRReading {
        let cleaned = normalizeHomoglyphs(rawText)
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty else {
            return BenchOCRReading(
                roiLabel: roiLabel,
                rawText: "",
                value: nil,
                formattedValue: "",
                unit: nil,
                confidence: confidence,
                sharpnessScore: sharpnessScore,
                isBlurry: isBlurry
            )
        }

        let numberRegex = try! NSRegularExpression(
            pattern: #"[-+]?[0-9OoDQIl|SsB]+(?:[.,][0-9OoDQIl|SsB]+)?"#,
            options: []
        )
        let nsCleaned = cleaned as NSString
        let matches = numberRegex.matches(in: cleaned, range: NSRange(location: 0, length: nsCleaned.length))

        var bestCandidate: (value: Double, formatted: String, range: NSRange, hasDecimal: Bool)?

        for match in matches {
            let token = nsCleaned.substring(with: match.range)
            if isPartOfUnitWord(cleaned: nsCleaned, range: match.range) {
                continue
            }
            let repaired = repairNumericToken(token)
            guard let parsed = Double(repaired) else { continue }
            let hasDecimal = repaired.contains(".")
            if let existing = bestCandidate {
                if hasDecimal && !existing.hasDecimal {
                    bestCandidate = (parsed, repaired, match.range, hasDecimal)
                } else if hasDecimal == existing.hasDecimal && repaired.count > existing.formatted.count {
                    bestCandidate = (parsed, repaired, match.range, hasDecimal)
                }
            } else {
                bestCandidate = (parsed, repaired, match.range, hasDecimal)
            }
        }

        guard let candidate = bestCandidate else {
            return BenchOCRReading(
                roiLabel: roiLabel,
                rawText: cleaned,
                value: nil,
                formattedValue: "",
                unit: nil,
                confidence: confidence,
                sharpnessScore: sharpnessScore,
                isBlurry: isBlurry
            )
        }

        let afterStart = candidate.range.location + candidate.range.length
        let trailing = afterStart < nsCleaned.length ? nsCleaned.substring(from: afterStart) : ""
        let leading = candidate.range.location > 0 ? nsCleaned.substring(to: candidate.range.location) : ""

        let unit = extractTrailingUnit(trailing) ?? extractLeadingUnit(leading)

        return BenchOCRReading(
            roiLabel: roiLabel,
            rawText: cleaned,
            value: candidate.value,
            formattedValue: candidate.formatted,
            unit: unit,
            confidence: confidence,
            sharpnessScore: sharpnessScore,
            isBlurry: isBlurry
        )
    }

    private static func isPartOfUnitWord(cleaned: NSString, range: NSRange) -> Bool {
        let tokenLower = cleaned.substring(with: range).lowercased()
        if tokenLower.hasPrefix("od") || tokenLower.hasPrefix("co") {
            return true
        }
        if range.location > 0 {
            let before = cleaned.substring(with: NSRange(location: max(0, range.location - 2), length: min(2, range.location))).lowercased()
            if before == "od" || before == "co" || before.hasSuffix("o") && cleaned.substring(with: range) == "2" {
                return true
            }
            let prevChar = cleaned.substring(with: NSRange(location: range.location - 1, length: 1))
            if prevChar.rangeOfCharacter(from: .letters) != nil {
                return true
            }
        }
        return false
    }

    private static func extractTrailingUnit(_ trailing: String) -> String? {
        let trimmed = trailing.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        for spec in unitSpecs {
            if lower.hasPrefix(spec.pattern) {
                let endIndex = lower.index(lower.startIndex, offsetBy: spec.pattern.count)
                if endIndex == lower.endIndex {
                    return spec.canonical
                }
                let nextChar = lower[endIndex]
                if !nextChar.isLetter && !nextChar.isNumber {
                    return spec.canonical
                }
            }
        }
        return nil
    }

    private static func extractLeadingUnit(_ leading: String) -> String? {
        let trimmed = leading.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":")))
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        for spec in unitSpecs {
            if lower.hasSuffix(spec.pattern) {
                return spec.canonical
            }
        }
        return nil
    }

    public static func formatCueText(readings: [BenchOCRReading]) -> String {
        let nonEmpty = readings.filter { !$0.displayString.isEmpty }
        guard !nonEmpty.isEmpty else { return "" }
        if nonEmpty.count == 1 {
            return nonEmpty[0].displayString
        }
        return nonEmpty.map { reading in
            let label = reading.roiLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            if label.isEmpty {
                return reading.displayString
            }
            if let unit = reading.unit, unit.lowercased() == label.lowercased() {
                return "\(label): \(reading.formattedValue)"
            }
            if reading.displayString.lowercased().hasPrefix(label.lowercased()) {
                return reading.displayString
            }
            return "\(label): \(reading.displayString)"
        }.joined(separator: " | ")
    }

    public static func spokenSummary(readings: [BenchOCRReading]) -> String {
        let nonEmpty = readings.filter { !$0.displayString.isEmpty }
        guard !nonEmpty.isEmpty else { return "No display reading detected." }
        let parts = nonEmpty.map { reading -> String in
            let spokenUnit: String
            switch reading.unit {
            case "°C": spokenUnit = "degrees Celsius"
            case "°F": spokenUnit = "degrees Fahrenheit"
            case "°": spokenUnit = "degrees"
            case "% CO2": spokenUnit = "percent C O 2"
            case "ng/µL": spokenUnit = "nanograms per microliter"
            case "µg/mL": spokenUnit = "micrograms per milliliter"
            case "µL": spokenUnit = "microliters"
            case "mL": spokenUnit = "milliliters"
            case "mg": spokenUnit = "milligrams"
            case "g": spokenUnit = "grams"
            case "pH": spokenUnit = "p H"
            default: spokenUnit = reading.unit ?? ""
            }
            let valText = reading.formattedValue.isEmpty ? reading.rawText : reading.formattedValue
            let label = reading.roiLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            let prefix = (!label.isEmpty && nonEmpty.count > 1) ? "\(label) " : ""
            if spokenUnit.isEmpty {
                return "\(prefix)\(valText)"
            }
            if reading.unit?.lowercased() == label.lowercased() && nonEmpty.count > 1 {
                return "\(spokenUnit) \(valText)"
            }
            return "\(prefix)\(valText) \(spokenUnit)"
        }
        return "Read " + parts.joined(separator: ", ")
    }
}

public enum BenchOCRConsensusFilter {
    public static func resolve(burst: [[BenchOCRReading]]) -> [BenchOCRReading] {
        guard let first = burst.first else { return [] }
        if burst.count == 1 { return first }
        let roiCount = first.count
        var resolved: [BenchOCRReading] = []
        resolved.reserveCapacity(roiCount)

        for roiIndex in 0..<roiCount {
            let samples = burst.compactMap { frame -> BenchOCRReading? in
                guard roiIndex < frame.count else { return nil }
                return frame[roiIndex]
            }
            let nonEmpty = samples.filter { !$0.displayString.isEmpty }
            guard !nonEmpty.isEmpty else {
                if let fallback = samples.first {
                    resolved.append(fallback)
                }
                continue
            }

            var counts: [String: [BenchOCRReading]] = [:]
            for item in nonEmpty {
                counts[item.displayString, default: []].append(item)
            }
            if let majority = counts.values.max(by: { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count < rhs.count }
                let lConf = lhs.map(\.confidence).max() ?? 0
                let rConf = rhs.map(\.confidence).max() ?? 0
                return lConf < rConf
            }), majority.count >= 2 {
                let best = majority.max(by: { $0.confidence < $1.confidence }) ?? majority[0]
                resolved.append(best)
                continue
            }

            let numericSamples = nonEmpty.filter { $0.value != nil }.sorted { ($0.value ?? 0) < ($1.value ?? 0) }
            if numericSamples.count >= 3 {
                resolved.append(numericSamples[numericSamples.count / 2])
                continue
            }

            let best = nonEmpty.max(by: { $0.confidence < $1.confidence }) ?? nonEmpty[0]
            resolved.append(best)
        }

        return resolved
    }
}

public struct BenchOCRStreamRecorder: Sendable {
    public struct Configuration: Equatable, Sendable {
        public let recordingMode: BenchOCRRecordingMode
        public let emitMode: BenchOCREmitMode
        public let intervalSeconds: Double
        public let startDate: Date
        public let roiLabels: [String]

        public init(
            recordingMode: BenchOCRRecordingMode = .standardVideo,
            emitMode: BenchOCREmitMode = .everyInterval,
            intervalSeconds: Double = 2.0,
            startDate: Date = Date(),
            roiLabels: [String] = []
        ) {
            self.recordingMode = recordingMode
            self.emitMode = emitMode
            self.intervalSeconds = max(0.5, intervalSeconds)
            self.startDate = startDate
            self.roiLabels = roiLabels
        }
    }

    public let configuration: Configuration
    public private(set) var cues: [WebVTTCue] = []

    public init(configuration: Configuration) {
        self.configuration = configuration
    }

    public mutating func appendSample(timestampSeconds: Double, readings: [BenchOCRReading]) {
        let text = BenchOCRParser.formatCueText(readings: readings)
        guard !text.isEmpty else { return }
        let start = max(0, timestampSeconds)
        let end = start + configuration.intervalSeconds

        if configuration.emitMode == .onChangeOnly, let last = cues.last, last.text == text {
            cues[cues.count - 1] = WebVTTCue(start: last.start, end: max(last.end, end), text: last.text)
            return
        }

        if let last = cues.last, last.end > start {
            cues[cues.count - 1] = WebVTTCue(start: last.start, end: max(last.start + 0.05, start), text: last.text)
        }

        cues.append(WebVTTCue(start: start, end: end, text: text))
    }

    public func buildWebVTT() -> String {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let startISO = iso.string(from: configuration.startDate)
        let intervalString = configuration.intervalSeconds.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(configuration.intervalSeconds))
            : String(format: "%.2f", configuration.intervalSeconds)
        let roisJoined = configuration.roiLabels
            .map { $0.replacingOccurrences(of: ",", with: " ").trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: ",")

        var header = "NOTE source=cupcake-ocr mode=\(configuration.recordingMode.noteValue) interval_s=\(intervalString) emit=\(configuration.emitMode.noteValue) start_iso=\(startISO)"
        if !roisJoined.isEmpty {
            header += " rois=\(roisJoined)"
        }

        var lines: [String] = ["WEBVTT", "", header, ""]
        for cue in cues {
            let start = Self.formatTimestamp(cue.start)
            let end = Self.formatTimestamp(max(cue.end, cue.start + 0.05))
            lines.append("\(start) --> \(end)")
            lines.append(cue.text)
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    private static func formatTimestamp(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let totalMillis = Int((clamped * 1000.0).rounded())
        let millis = totalMillis % 1000
        let totalSeconds = totalMillis / 1000
        let secs = totalSeconds % 60
        let mins = (totalSeconds / 60) % 60
        let hours = totalSeconds / 3600
        return String(format: "%02d:%02d:%02d.%03d", hours, mins, secs, millis)
    }

    public static func isOCRVTT(_ vtt: String) -> Bool {
        vtt.contains("NOTE source=cupcake-ocr")
    }

    public static func exportCSV(fromVTT vtt: String, delimiter: String = ",") -> String {
        let parsedCues = WebVTTFormatter.parse(vtt)
        guard !parsedCues.isEmpty else {
            return "start_s\(delimiter)end_s\(delimiter)reading"
        }

        var labeledKeys: [String] = []
        var allLabeled = true
        let parsedRows: [[(key: String, value: String)]] = parsedCues.map { cue in
            let segments = cue.text.components(separatedBy: " | ")
            var row: [(String, String)] = []
            for segment in segments {
                let parts = segment.split(separator: ":", maxSplits: 1)
                if parts.count == 2 {
                    let key = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    let val = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !key.isEmpty {
                        if !labeledKeys.contains(key) {
                            labeledKeys.append(key)
                        }
                        row.append((key, val))
                        continue
                    }
                }
                allLabeled = false
            }
            return row
        }

        var lines: [String] = []
        if allLabeled && !labeledKeys.isEmpty {
            lines.append((["start_s", "end_s"] + labeledKeys.map { escapeCSV($0, delimiter: delimiter) }).joined(separator: delimiter))
            for (index, cue) in parsedCues.enumerated() {
                let map = Dictionary(uniqueKeysWithValues: parsedRows[index])
                let cells = [
                    String(format: "%.3f", cue.start),
                    String(format: "%.3f", cue.end),
                ] + labeledKeys.map { escapeCSV(map[$0] ?? "", delimiter: delimiter) }
                lines.append(cells.joined(separator: delimiter))
            }
        } else {
            lines.append(["start_s", "end_s", "reading"].joined(separator: delimiter))
            for cue in parsedCues {
                let cells = [
                    String(format: "%.3f", cue.start),
                    String(format: "%.3f", cue.end),
                    escapeCSV(cue.text, delimiter: delimiter),
                ]
                lines.append(cells.joined(separator: delimiter))
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func escapeCSV(_ value: String, delimiter: String) -> String {
        if value.contains(delimiter) || value.contains("\"") || value.contains("\n") {
            return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return value
    }
}
